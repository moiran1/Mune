import Foundation

enum ContentDecryption {
    static let qmcFragmentName = "coda-ekey"
    static let qishuiFragmentName = "coda-spade"

    private static let encryptedExtensions: Set<String> = [
        "mflac", "mflac0", "mflac1", "mgg", "mgg0", "mgg1", "mggl", "mmp4"
    ]

    struct SupportedSchemes: Codable, Equatable, Sendable {
        let audio: [String]
        let lyrics: [String]

        init(audio: [String] = ["qmc", "qishui"], lyrics: [String] = ["qrc", "krc", "lrcx"]) {
            self.audio = audio
            self.lyrics = lyrics
        }
    }

    static func supportedSchemes() -> SupportedSchemes { SupportedSchemes() }

    static func stripFragmentUrl(_ url: String) -> String {
        guard let idx = url.firstIndex(of: "#") else { return url }
        return String(url[..<idx])
    }

    static func carryingKey(scheme: String, key: String, url: String) -> String {
        let clean = stripFragmentUrl(url)
        let name = scheme == "qishui" ? qishuiFragmentName : qmcFragmentName
        let encoded = key.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? key
        return "\(clean)#\(name)=\(encoded)"
    }

    static func extractFragmentValue(name: String, url: String) -> String? {
        guard let idx = url.firstIndex(of: "#") else { return nil }
        let raw = String(url[url.index(after: idx)...])
        let prefix = "\(name)="
        guard raw.hasPrefix(prefix) else { return nil }
        let value = String(raw.dropFirst(prefix.count))
        return value.replacingOccurrences(of: "+", with: " ").removingPercentEncoding ?? value
    }

    static func schemeOfUrl(_ url: String) -> String? {
        if extractFragmentValue(name: qmcFragmentName, url: url) != nil { return "qmc" }
        if extractFragmentValue(name: qishuiFragmentName, url: url) != nil { return "qishui" }
        return nil
    }

    static func extractAudioKey(_ url: String) -> String? {
        extractFragmentValue(name: qmcFragmentName, url: url) ??
            extractFragmentValue(name: qishuiFragmentName, url: url)
    }

    static func isEncryptedUrl(_ url: String) -> Bool {
        schemeOfUrl(url) != nil
    }

    static func looksEncryptedUrl(_ url: String) -> Bool {
        let noFrag = stripFragmentUrl(url)
        let pathPart = noFrag.split(separator: "?", maxSplits: 1).first.map(String.init) ?? noFrag
        let ext = (pathPart as NSString).pathExtension.lowercased()
        return encryptedExtensions.contains(ext)
    }

    static func decryptAudio(_ data: Data, scheme: String, key: String) throws -> Data {
        switch scheme {
        case "qmc": return try QMCDecryptor.decrypt(data, ekey: key)
        case "qishui": return try QishuiDecryptor.decrypt(data, playAuth: key)
        default: throw HostCryptoError.invalidInput("不支持的音频加密方案：\(scheme)")
        }
    }

    static func decryptLyrics(scheme: String, payload: String) throws -> String {
        switch scheme {
        case "qrc":
            guard let res = LyricDecryption.decryptQrc(payload) else {
                throw HostCryptoError.invalidInput("QRC 歌词解密失败")
            }
            return res
        case "krc":
            guard let res = LyricDecryption.decryptKrc(payload) else {
                throw HostCryptoError.invalidInput("KRC 歌词解密失败")
            }
            return res
        case "lrcx":
            return LyricDecryption.parseLrcx(payload).lrc
        default:
            throw HostCryptoError.invalidInput("不支持的歌词加密方案：\(scheme)")
        }
    }
}
