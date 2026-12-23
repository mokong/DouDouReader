import CommonCrypto
import CryptoKit
import Foundation
import JavaScriptCore

/// 香色 `params.nativeTool`。给书源脚本提供 MD5、缓存、Base64 和 AES 解密。
@objc protocol XiangSeNativeToolExport: JSExport {
    func md5Encode(_ text: String) -> String
    func setCache(_ key: String, _ value: String)
    func getCache(_ key: String) -> String
    func deviceId() -> String
    func log(_ value: JSValue?)
    func stringByObject(_ value: JSValue?) -> String
    func base64Decode(_ text: String) -> String
    func Base64DecodeToString(_ text: String, _ key: String, _ algorithm: String, _ iv: String) -> String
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

    func base64Decode(_ text: String) -> String {
        guard let data = Data(base64Encoded: text, options: [.ignoreUnknownCharacters]) else { return "" }
        return String(data: data, encoding: .utf8) ?? ""
    }

    func Base64DecodeToString(_ text: String, _ key: String, _ algorithm: String, _ iv: String) -> String {
        if algorithm.uppercased().contains("AES") {
            return dataByAesDecryptWithBase64StringWithKeyWithIv(text, key, iv)
        }
        return base64Decode(text)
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

    /// AES/CBC/PKCS7。密钥和向量按 UTF-8 取 16/24/32 字节，不足时右侧补 0。
    static func aesCBCDecrypt(base64: String, key: String, iv: String) -> Data? {
        guard let cipher = Data(base64Encoded: base64, options: [.ignoreUnknownCharacters]) else { return nil }
        let keyData = normalized(key, lengths: [kCCKeySizeAES128, kCCKeySizeAES192, kCCKeySizeAES256])
        let ivData = normalized(iv, lengths: [kCCBlockSizeAES128])
        var output = Data(count: cipher.count + kCCBlockSizeAES128)
        let outputCapacity = output.count
        var moved = 0
        let status = output.withUnsafeMutableBytes { outputBytes in
            cipher.withUnsafeBytes { cipherBytes in
                keyData.withUnsafeBytes { keyBytes in
                    ivData.withUnsafeBytes { ivBytes in
                        CCCrypt(
                            CCOperation(kCCDecrypt),
                            CCAlgorithm(kCCAlgorithmAES),
                            CCOptions(kCCOptionPKCS7Padding),
                            keyBytes.baseAddress, keyData.count,
                            ivBytes.baseAddress,
                            cipherBytes.baseAddress, cipher.count,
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
        self.raw = node.allText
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
