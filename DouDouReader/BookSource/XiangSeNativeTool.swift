import CommonCrypto
import CryptoKit
import Foundation
import JavaScriptCore

/// 香色 `params.nativeTool`。给书源脚本提供 MD5、缓存、Base64 和 AES 解密。
@objc protocol XiangSeNativeToolExport: JSExport {
    func md5Encode(_ text: String) -> String
    func sha1Encode(_ text: String) -> String
    func sha256Encode(_ text: String) -> String
    func setCache(_ key: String, _ value: String)
    func getCache(_ key: String) -> String
    func deviceId() -> String
    func log(_ value: JSValue?)
    func stringByObject(_ value: JSValue?) -> String
    func base64Encode(_ text: String) -> String
    func base64Decode(_ text: String) -> String
    func urlEncode(_ text: String) -> String
    func urlDecode(_ text: String) -> String
    func Base64DecodeToString(_ text: String, _ key: String, _ algorithm: String, _ iv: String) -> String
    func dataByAesEncryptWithStringWithKeyWithIv(_ text: String, _ key: String, _ iv: String) -> String
    func dataByAesDecryptWithBase64StringWithKeyWithIv(_ text: String, _ key: String, _ iv: String) -> String
    func cookiesByUrl(_ url: String) -> [String]
    func XPathParserWithSource(_ html: String) -> XiangSeXPathParser
}

@objc protocol XiangSeXPathParserExport: JSExport {
    func queryWithXPath(_ xpath: String) -> [XiangSeXPathNode]
}

@objc protocol XiangSeXPathNodeExport: JSExport {
    var content: String { get }
    var tagName: String { get }
    var raw: String { get }
    var attributes: [String: String] { get }
}

@objc nonisolated final class XiangSeNativeTool: NSObject, XiangSeNativeToolExport, @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var cache: [String: String] = [:]

    func md5Encode(_ text: String) -> String {
        let digest = Insecure.MD5.hash(data: Data(text.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    func sha1Encode(_ text: String) -> String {
        let digest = Insecure.SHA1.hash(data: Data(text.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    func sha256Encode(_ text: String) -> String {
        let digest = SHA256.hash(data: Data(text.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    func setCache(_ key: String, _ value: String) {
        Self.lock.lock()
        Self.cache[key] = value
        Self.lock.unlock()
    }

    func getCache(_ key: String) -> String {
        Self.lock.lock()
        let value = Self.cache[key] ?? ""
        Self.lock.unlock()
        return value
    }

    func deviceId() -> String {
        let key = "doudou.xiangse.deviceId"
        if let saved = UserDefaults.standard.string(forKey: key), !saved.isEmpty {
            return saved
        }
        let created = UUID().uuidString
        UserDefaults.standard.set(created, forKey: key)
        return created
    }

    func log(_ value: JSValue?) {
        _ = value
    }

    func stringByObject(_ value: JSValue?) -> String {
        guard let value, !value.isUndefined, !value.isNull else { return "" }
        if value.isString { return value.toString() ?? "" }
        if let text = value.toObject() as? String { return text }
        if let data = value.toObject() as? Data { return String(data: data, encoding: .utf8) ?? "" }
        return value.toString() ?? ""
    }

    func base64Encode(_ text: String) -> String {
        Data(text.utf8).base64EncodedString()
    }

    func base64Decode(_ text: String) -> String {
        guard let data = Data(base64Encoded: text, options: [.ignoreUnknownCharacters]) else { return "" }
        return String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) ?? ""
    }

    func urlEncode(_ text: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        return text.addingPercentEncoding(withAllowedCharacters: allowed) ?? text
    }

    func urlDecode(_ text: String) -> String {
        text.replacingOccurrences(of: "+", with: " ").removingPercentEncoding ?? text
    }

    func Base64DecodeToString(_ text: String, _ key: String, _ algorithm: String, _ iv: String) -> String {
        let upper = algorithm.uppercased()
        if upper.contains("AES") {
            let useECB = upper.contains("ECB") || iv.isEmpty
            guard let plain = Self.aesCBCDecrypt(base64: text, key: key, iv: iv, useECB: useECB) else { return "" }
            return String(data: plain, encoding: .utf8) ?? ""
        }
        return base64Decode(text)
    }

    func dataByAesEncryptWithStringWithKeyWithIv(_ text: String, _ key: String, _ iv: String) -> String {
        guard let cipher = Self.aesCrypt(
            operation: CCOperation(kCCEncrypt),
            input: Data(text.utf8),
            key: key,
            iv: iv,
            useECB: false
        ) else { return "" }
        return cipher.base64EncodedString()
    }

    func dataByAesDecryptWithBase64StringWithKeyWithIv(_ text: String, _ key: String, _ iv: String) -> String {
        guard let plain = Self.aesCBCDecrypt(base64: text, key: key, iv: iv) else { return "" }
        return String(data: plain, encoding: .utf8) ?? ""
    }

    func cookiesByUrl(_ url: String) -> [String] {
        guard let target = URL(string: url) else { return [] }
        let cookies = HTTPCookieStorage.shared.cookies(for: target) ?? []
        return cookies.map { "\($0.name)=\($0.value)" }
    }

    func XPathParserWithSource(_ html: String) -> XiangSeXPathParser {
        XiangSeXPathParser(html: html)
    }

    /// AES 加解密（默认 CBC/PKCS7；当 `useECB` 为 true 或 `iv` 为空时使用 ECB/PKCS7）。
    static func aesCBCDecrypt(base64: String, key: String, iv: String, useECB: Bool = false) -> Data? {
        guard let cipher = Data(base64Encoded: base64, options: [.ignoreUnknownCharacters]) else { return nil }
        return aesCrypt(operation: CCOperation(kCCDecrypt), input: cipher, key: key, iv: iv, useECB: useECB || iv.isEmpty)
    }

    private static func aesCrypt(
        operation: CCOperation,
        input: Data,
        key: String,
        iv: String,
        useECB: Bool
    ) -> Data? {
        let keyData = normalized(key, lengths: [kCCKeySizeAES128, kCCKeySizeAES192, kCCKeySizeAES256])
        let ivData = normalized(iv, lengths: [kCCBlockSizeAES128])
        let options = useECB
            ? CCOptions(kCCOptionECBMode | kCCOptionPKCS7Padding)
            : CCOptions(kCCOptionPKCS7Padding)
        var output = Data(count: input.count + kCCBlockSizeAES128)
        let outputCapacity = output.count
        var moved = 0
        let status = output.withUnsafeMutableBytes { outputBytes in
            input.withUnsafeBytes { inputBytes in
                keyData.withUnsafeBytes { keyBytes in
                    ivData.withUnsafeBytes { ivBytes in
                        CCCrypt(
                            operation,
                            CCAlgorithm(kCCAlgorithmAES),
                            options,
                            keyBytes.baseAddress, keyData.count,
                            useECB ? nil : ivBytes.baseAddress,
                            inputBytes.baseAddress, input.count,
                            outputBytes.baseAddress, outputCapacity,
                            &moved
                        )
                    }
                }
            }
        }
        guard status == kCCSuccess else { return nil }
        output.count = moved
        return output
    }

    private static func normalized(_ text: String, lengths: [Int]) -> Data {
        var data = Data(text.utf8)
        let target = lengths.first { data.count <= $0 } ?? lengths.last ?? data.count
        if data.count < target {
            data.append(Data(count: target - data.count))
        } else if data.count > target {
            data = data.prefix(target)
        }
        return data
    }
}

@objc nonisolated final class XiangSeXPathParser: NSObject, XiangSeXPathParserExport, @unchecked Sendable {
    private let root: HTMLNode

    init(html: String) {
        self.root = HTMLMiniParser.parse(html)
        super.init()
    }

    func queryWithXPath(_ xpath: String) -> [XiangSeXPathNode] {
        HTMLMiniParser.queryNodes(root: root, rule: xpath).map { XiangSeXPathNode(node: $0) }
    }
}

@objc nonisolated final class XiangSeXPathNode: NSObject, XiangSeXPathNodeExport, @unchecked Sendable {
    let content: String
    let tagName: String
    let raw: String
    let attributes: [String: String]

    init(node: HTMLNode) {
        self.content = node.allText
        self.tagName = node.tag
        self.raw = node.outerHTML
        self.attributes = node.attributes
        super.init()
    }
}

nonisolated extension RuleJSEvaluator {
    /// 把香色原生工具挂到脚本环境。`params.nativeTool` 与全局 `nativeTool` 指向同一份实现。
    static func installNativeTool(into context: JSContext, params: [String: Any] = [:]) {
        let tool = XiangSeNativeTool()
        context.setObject(tool, forKeyedSubscript: "nativeTool" as NSString)
        var merged = params
        merged["nativeTool"] = tool
        context.setObject(merged, forKeyedSubscript: "params" as NSString)
    }
}
