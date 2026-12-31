import Foundation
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
        webView.evaluateJavaScript("document.documentElement.outerHTML") { [weak self] value, error in
            guard let self else { return }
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
