import Foundation

/// 香色一次请求的运行时参数。JS 里对应 `params.*`，URL 模板里对应 `%@keyWord` 等占位符。
nonisolated struct XiangSeRequestParams: Sendable {
    var keyWord: String = ""
    var pageIndex: Int = 1
    var filter: String = ""
    var filters: [String: String] = [:]
    var result: String = ""
    var pageSize: Int = 20
    var sourceURL: String = ""
    var headers: [String: String] = [:]
    var gbk: Bool = false
    /// 香色 `params.queryInfo`：详情地址、当前页、书名、作者、书号。
    var queryInfo: [String: String] = [:]

    var offset: Int { max(pageIndex - 1, 0) * max(pageSize, 1) }

    /// 脚本环境里的 `params`。`nativeTool` 由调用方再挂上。
    var scriptObject: [String: Any] {
        [
            "keyWord": keyWord,
            "keyword": keyWord,
            "pageIndex": pageIndex,
            "pageSize": pageSize,
            "filter": filter,
            "filters": filters,
            "result": result,
            "offset": offset,
            "queryInfo": queryInfo
        ]
    }
}

/// `requestInfo` 求值后的请求。
nonisolated struct XiangSeResolvedRequest: Sendable {
    var url: String
    var method: String = "GET"
    var body: String? = nil
    var headers: [String: String] = [:]
}

/// 执行香色 `requestInfo`：URL 模板、`@js:`，以及导出器写出的 `{url, POST, httpParams, httpHeaders}` 对象。
nonisolated enum XiangSeRequest {
    static func resolve(_ requestInfo: String, params: XiangSeRequestParams) -> XiangSeResolvedRequest? {
        let trimmed = requestInfo.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if let object = jsonObject(trimmed) {
            return resolved(from: object, params: params)
        }

        if let script = jsScript(trimmed) {
            guard let value = RuleJSEvaluator.evaluateRequest(script: script, params: params) else { return nil }
            if let text = value as? String {
                let url = substitute(text, params: params, encodeQuery: true)
                return url.isEmpty ? nil : XiangSeResolvedRequest(url: url, headers: params.headers)
            }
            return resolved(from: value, params: params)
        }

        let url = substitute(trimmed, params: params, encodeQuery: true)
        guard !url.isEmpty else { return nil }
        return XiangSeResolvedRequest(url: url, headers: params.headers)
    }

    /// URL / JS 字符串里的香色占位符。`encodeQuery` 为 true 时对关键词和筛选项做百分号编码。
    static func substitute(_ raw: String, params: XiangSeRequestParams, encodeQuery: Bool) -> String {
        var text = raw
        let page = String(max(params.pageIndex, 1))
        let offset = String(params.offset)
        let keyword = encodeQuery ? encode(params.keyWord, gbk: params.gbk) : params.keyWord
        let filter = encodeQuery ? encode(params.filter, gbk: params.gbk) : params.filter
        let replacements: [(String, String)] = [
            ("%{@keyWord}", keyword), ("%{@keyword}", keyword),
            ("%{@pageIndex}", page), ("%{@page}", page),
            ("%{@filter}", filter), ("%{@result}", params.result),
            ("%{@offset}", offset),
            ("%keyWord", keyword), ("%pageIndex", page),
            ("{{keyWord}}", keyword), ("{{keyword}}", keyword), ("{{key}}", keyword),
            ("{{pageIndex}}", page), ("{{page}}", page),
            ("{{filter}}", filter), ("{{result}}", params.result),
            ("{{offset}}", offset),
            ("%@keyWord", keyword), ("%@keyword", keyword), ("%@key", keyword),
            ("%@pageIndex", page), ("%@page", page),
            ("%@filter", filter), ("%@result", params.result), ("%@offset", offset)
        ]
        for (token, value) in replacements {
            text = text.replacingOccurrences(of: token, with: value)
        }
        for (key, value) in params.filters {
            let encoded = encodeQuery ? encode(value, gbk: params.gbk) : value
            text = text.replacingOccurrences(of: "{{\(key)}}", with: encoded)
            text = text.replacingOccurrences(of: "%@\(key)", with: encoded)
        }
        // 详情/目录/正文模板里最常见的是单独的 `%@`，表示上一步结果或书号。
        let bare = params.result.isEmpty ? params.keyWord : params.result
        if !bare.isEmpty {
            text = text.replacingOccurrences(of: "%@", with: bare)
        }
        return text
    }

    private static func resolved(from value: Any, params: XiangSeRequestParams) -> XiangSeResolvedRequest? {
        guard let dict = value as? [String: Any] else {
            if let text = value as? String, !text.isEmpty {
                return XiangSeResolvedRequest(url: substitute(text, params: params, encodeQuery: true), headers: params.headers)
            }
            return nil
        }
        let rawURL = string(dict["url"]) ?? string(dict["requestUrl"]) ?? ""
        let url = substitute(rawURL, params: params, encodeQuery: true)
        guard !url.isEmpty else { return nil }

        var method = "GET"
        if bool(dict["POST"]) || bool(dict["post"]) { method = "POST" }
        if let named = string(dict["httpMethod"]) ?? string(dict["method"]) {
            method = named.uppercased()
        }

        var headers = params.headers
        if let extra = dictionary(dict["httpHeaders"]) ?? dictionary(dict["headers"]) {
            for (key, value) in extra {
                headers[key] = string(value) ?? "\(value)"
            }
        }

        var body: String?
        if let paramsValue = dict["httpParams"] ?? dict["body"] ?? dict["httpBody"] {
            if let text = paramsValue as? String {
                body = substitute(text, params: params, encodeQuery: false)
            } else if let form = dictionary(paramsValue) {
                body = formBody(form, params: params)
                if method == "GET" { method = "POST" }
            }
        }
        if method == "POST", body == nil { body = "" }
        return XiangSeResolvedRequest(url: url, method: method, body: body, headers: headers)
    }

    private static func formBody(_ form: [String: Any], params: XiangSeRequestParams) -> String {
        form.keys.sorted().compactMap { key in
            let raw = string(form[key]) ?? ""
            let value = substitute(raw, params: params, encodeQuery: false)
            let encodedKey = encode(key, gbk: false)
            let encodedValue = encode(value, gbk: params.gbk)
            return "\(encodedKey)=\(encodedValue)"
        }.joined(separator: "&")
    }

    private static func jsScript(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("@js:") {
            return String(trimmed.dropFirst(4))
        }
        if trimmed.contains("@js:") , let range = trimmed.range(of: "@js:") {
            return String(trimmed[range.upperBound...])
        }
        return nil
    }

    private static func jsonObject(_ raw: String) -> Any? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("{") || trimmed.hasPrefix("[") else { return nil }
        guard let data = trimmed.data(using: .utf8) else { return nil }
        return try? JSONSerialization.jsonObject(with: data)
    }

    private static func dictionary(_ value: Any?) -> [String: Any]? {
        if let dict = value as? [String: Any] { return dict }
        if let dict = value as? [AnyHashable: Any] {
            var mapped: [String: Any] = [:]
            for (key, item) in dict {
                mapped["\(key)"] = item
            }
            return mapped
        }
        return nil
    }

    private static func bool(_ value: Any?) -> Bool {
        if let flag = value as? Bool { return flag }
        if let number = value as? NSNumber { return number.boolValue }
        if let text = value as? String {
            let lowered = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return lowered == "true" || lowered == "1" || lowered == "yes"
        }
        return false
    }

    private static func string(_ value: Any?) -> String? {
        switch value {
        case let text as String: return text
        case let number as NSNumber: return number.stringValue
        case let flag as Bool: return flag ? "true" : "false"
        default: return nil
        }
    }

    private static func encode(_ value: String, gbk: Bool) -> String {
        guard gbk else {
            return value.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? value
        }
        let raw = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue))
        guard let data = value.data(using: String.Encoding(rawValue: raw)) else {
            return value.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? value
        }
        return data.map { byte in
            if (byte >= 0x30 && byte <= 0x39) ||
                (byte >= 0x41 && byte <= 0x5A) ||
                (byte >= 0x61 && byte <= 0x7A) ||
                byte == 0x2D || byte == 0x5F || byte == 0x2E || byte == 0x7E {
                return String(UnicodeScalar(byte))
            }
            return String(format: "%%%02X", byte)
        }.joined()
    }
}
