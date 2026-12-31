import Foundation
import SwiftUI
import WebKit

/// 普通请求拿到验证页时，用系统 WebView 再取一次渲染后的 HTML。
nonisolated enum SourceWebFetcher {
    static func looksLikeChallenge(_ data: Data) -> Bool {
        let sample = String(data: data.prefix(6000), encoding: .utf8)?.lowercased()
            ?? String(data: data.prefix(6000), encoding: .isoLatin1)?.lowercased()
            ?? ""
        let markers = [
            "cf-browser-verification",
            "challenge-platform",
            "_cf_chl",
            "just a moment",
            "attention required",
            "cf-challenge"
        ]
        return markers.contains { sample.contains($0) }
    }

    static func html(for url: URL, headers: [String: String]) async throws -> String {
        let loader = await MainActor.run { SourceWebLoader() }
        return try await loader.load(url: url, headers: headers)
    }
}

@MainActor
private final class SourceWebLoader: NSObject, WKNavigationDelegate {
    private var continuation: CheckedContinuation<String, Error>?
    private var webView: WKWebView?
    private var timeoutTask: Task<Void, Never>?
    private var retryTask: Task<Void, Never>?
    private var didRetryChallenge = false

    func load(url: URL, headers: [String: String]) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation

            let config = WKWebViewConfiguration()
            config.websiteDataStore = .default()
            let view = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 844), configuration: config)
            view.navigationDelegate = self
            webView = view

            var request = URLRequest(url: url)
            request.timeoutInterval = 15
            for (key, value) in headers {
                request.setValue(value, forHTTPHeaderField: key)
            }
            view.load(request)

            timeoutTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 15_000_000_000)
                self?.finish(.failure(SourceError.detailedUnreachable("网页验证超时")))
            }
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        readHTML(from: webView, allowChallengeRetry: true)
    }

    private func readHTML(from webView: WKWebView, allowChallengeRetry: Bool) {
        webView.evaluateJavaScript("document.documentElement.outerHTML") { [weak self, weak webView] value, error in
            guard let self, let webView else { return }
            if let error {
                self.finish(.failure(error))
                return
            }
            let html = (value as? String) ?? ""
            if html.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                self.finish(.failure(SourceError.badResponse))
                return
            }
            if allowChallengeRetry, !self.didRetryChallenge, SourceWebFetcher.looksLikeChallenge(Data(html.utf8)) {
                self.didRetryChallenge = true
                self.retryTask?.cancel()
                self.retryTask = Task { @MainActor [weak self, weak webView] in
                    try? await Task.sleep(nanoseconds: 2_200_000_000)
                    guard let self, !Task.isCancelled, self.continuation != nil, let webView else { return }
                    self.readHTML(from: webView, allowChallengeRetry: false)
                }
                return
            }
            self.syncCookiesAndFinish(from: webView, html: html)
        }
    }

    private func syncCookiesAndFinish(from webView: WKWebView, html: String) {
        let host = webView.url?.host?.lowercased()
        webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { [weak self] cookies in
            if let host {
                for cookie in cookies {
                    let domain = cookie.domain.trimmingCharacters(in: CharacterSet(charactersIn: ".")).lowercased()
                    if host == domain || host.hasSuffix("." + domain) {
                        HTTPCookieStorage.shared.setCookie(cookie)
                    }
                }
            }
            Task { @MainActor [weak self] in
                self?.finish(.success(html))
            }
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        finish(.failure(error))
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        finish(.failure(error))
    }

    private func finish(_ result: Result<String, Error>) {
        timeoutTask?.cancel()
        timeoutTask = nil
        retryTask?.cancel()
        retryTask = nil
        webView?.navigationDelegate = nil
        webView = nil
        guard let continuation else { return }
        self.continuation = nil
        continuation.resume(with: result)
    }
}

/// 交互式「网页登录 / 验证」弹窗：用户在内嵌 `WKWebView` 完成登录或人机验证后，
/// 点击顶部「完成并保存 Cookie」将站点 Cookie 同步写入 `HTTPCookieStorage.shared`。
struct SourceWebLoginSheet: View {
    var url: URL
    var title: String = "网页登录 / 验证"
    var onSaved: (() -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @State private var currentHost: String?
    @State private var saving = false

    var body: some View {
        NavigationStack {
            SourceLoginWebView(url: url, currentHost: $currentHost)
                .navigationTitle(title)
                #if os(iOS) || os(visionOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("关闭") { dismiss() }
                            .disabled(saving)
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("完成并保存 Cookie") {
                            saveCookiesAndDismiss()
                        }
                        .disabled(saving)
                    }
                }
        }
        #if os(macOS)
        .frame(minWidth: 520, minHeight: 620)
        #endif
    }

    private func saveCookiesAndDismiss() {
        saving = true
        let hosts = Set([url.host?.lowercased(), currentHost?.lowercased()].compactMap { $0 }.filter { !$0.isEmpty })
        WKWebsiteDataStore.default().httpCookieStore.getAllCookies { cookies in
            for cookie in cookies {
                let domain = cookie.domain.trimmingCharacters(in: CharacterSet(charactersIn: ".")).lowercased()
                guard !domain.isEmpty else { continue }
                let matches = hosts.isEmpty || hosts.contains { host in
                    host == domain || host.hasSuffix("." + domain) || domain.hasSuffix("." + host)
                }
                if matches {
                    HTTPCookieStorage.shared.setCookie(cookie)
                }
            }
            Task { @MainActor in
                saving = false
                onSaved?()
                dismiss()
            }
        }
    }
}

#if os(iOS) || os(visionOS)
private struct SourceLoginWebView: UIViewRepresentable {
    var url: URL
    @Binding var currentHost: String?

    func makeCoordinator() -> Coordinator { Coordinator(currentHost: $currentHost) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.load(URLRequest(url: url))
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        @Binding var currentHost: String?
        init(currentHost: Binding<String?>) { _currentHost = currentHost }
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            currentHost = webView.url?.host
        }
    }
}
#elseif os(macOS)
private struct SourceLoginWebView: NSViewRepresentable {
    var url: URL
    @Binding var currentHost: String?

    func makeCoordinator() -> Coordinator { Coordinator(currentHost: $currentHost) }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.load(URLRequest(url: url))
        return webView
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        @Binding var currentHost: String?
        init(currentHost: Binding<String?>) { _currentHost = currentHost }
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            currentHost = webView.url?.host
        }
    }
}
#endif
