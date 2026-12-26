import Foundation

struct PluginSourceIndexItem: Identifiable, Hashable, Sendable {
    var id: String
    var name: String
    var version: String
    var url: String
    var description: String
}

struct UnpackedCodaPlugin: Sendable {
    var manifest: PluginManifest
    var scriptSource: String
    var localesJson: String
}

enum PluginManifestValidator {
    private static let pluginIdRegex = try? NSRegularExpression(pattern: "^[A-Za-z0-9._-]{1,64}$")

    static func isValidPluginId(_ id: String) -> Bool {
        let trimmed = id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != ".", !trimmed.contains("..") else { return false }
        guard let regex = pluginIdRegex else { return false }
        let range = NSRange(trimmed.startIndex..., in: trimmed)
        return regex.firstMatch(in: trimmed, range: range) != nil
    }

    static func parseManifest(_ rawJson: String) throws -> PluginManifest {
        guard let data = rawJson.data(using: .utf8),
              let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw HostCryptoError.invalidInput("plugin.json 不是有效的 JSON 对象")
        }
        let id = (obj["id"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty else {
            throw HostCryptoError.invalidInput("plugin.json 缺少 id")
        }
        guard isValidPluginId(id) else {
            throw HostCryptoError.invalidInput("plugin.json 中的 id 非法：\(id)")
        }
        let name = optLocalizedText(obj["name"], fallback: id)
        let version = (obj["version"] as? String ?? "0.1.0").trimmingCharacters(in: .whitespacesAndNewlines)
        let permissions = readStringList(obj["permissions"])
        let hosts = readStringList(obj["hosts"])
        let secrets = readStringList(obj["secrets"])
        let mainFile = (obj["main"] as? String ?? "main.js").trimmingCharacters(in: .whitespacesAndNewlines)

        var sources: [PluginSourceDecl] = []
        if let rawSources = obj["sources"] as? [[String: Any]] {
            for s in rawSources {
                let sid = (s["id"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                guard !sid.isEmpty else { continue }
                let sName = optLocalizedText(s["name"], fallback: sid)
                let sShort = optLocalizedText(s["shortName"], fallback: sName)
                sources.append(PluginSourceDecl(
                    id: sid,
                    name: sName,
                    shortName: sShort,
                    requires: readStringList(s["requires"])
                ))
            }
        }

        return PluginManifest(
            id: id,
            name: name,
            version: version.isEmpty ? "0.1.0" : version,
            description: optLocalizedText(obj["description"], fallback: ""),
            author: obj["author"] as? String ?? "",
            main: mainFile.isEmpty ? "main.js" : mainFile,
            formatVersion: obj["formatVersion"] as? Int ?? 1,
            permissions: permissions,
            hosts: hosts,
            secrets: secrets,
            sources: sources
        )
    }

    static func unpackCodaPlugin(_ zipData: Data) throws -> UnpackedCodaPlugin {
        let entries = try MiniZipReader.readAllEntries(zipData)
        var normalized: [String: Data] = [:]
        for (k, v) in entries {
            let norm = k.replacingOccurrences(of: "\\", with: "/").trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            normalized[norm] = v
        }
        guard let manifestEntry = normalized.first(where: { $0.key == "plugin.json" || $0.key.hasSuffix("/plugin.json") }) else {
            throw HostCryptoError.invalidInput("压缩包中缺少 plugin.json")
        }
        let prefix = String(manifestEntry.key.dropLast("plugin.json".count))
        let manifestJson = String(decoding: manifestEntry.value, as: UTF8.self)
        let manifest = try parseManifest(manifestJson)

        let scriptData = normalized["\(prefix)\(manifest.main)"]
            ?? normalized[manifest.main]
            ?? normalized.first(where: { $0.key.hasSuffix(".js") })?.value
        guard let scriptBytes = scriptData else {
            throw HostCryptoError.invalidInput("压缩包中缺少主脚本：\(manifest.main)")
        }

        var localesDict: [String: Any] = [:]
        for (path, bytes) in normalized {
            if path.hasPrefix("\(prefix)locales/") && path.hasSuffix(".json") {
                let fileName = (path as NSString).lastPathComponent
                let lang = String(fileName.dropLast(".json".count))
                if let obj = try? JSONSerialization.jsonObject(with: bytes) {
                    localesDict[lang] = obj
                }
            }
        }
        let localesJson: String
        if let d = try? JSONSerialization.data(withJSONObject: localesDict),
           let s = String(data: d, encoding: .utf8) {
            localesJson = s
        } else {
            localesJson = "{}"
        }

        return UnpackedCodaPlugin(
            manifest: manifest,
            scriptSource: String(decoding: scriptBytes, as: UTF8.self),
            localesJson: localesJson
        )
    }

    /// 规范化插件源 / 下载链接：支持相对路径补全、GitHub `/blob/` 自动转 `raw` 与未编码中文/空格安全编码。
    static func resolveUrl(_ rawUrl: String, relativeTo baseUrl: String? = nil) -> String {
        var trimmed = rawUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        if trimmed.hasPrefix("//") {
            trimmed = "https:\(trimmed)"
        }
        // GitHub 网页链 /blob/ -> raw.githubusercontent.com
        if let converted = convertGitHubBlobToRaw(trimmed) {
            return converted
        }
        // 已是完整 HTTP(S) URL
        if trimmed.lowercased().hasPrefix("http://") || trimmed.lowercased().hasPrefix("https://") {
            if URL(string: trimmed) != nil { return trimmed }
            return trimmed.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? trimmed
        }
        // 相对路径基于订阅源 URL 解析
        if let base = baseUrl?.trimmingCharacters(in: .whitespacesAndNewlines), !base.isEmpty,
           let baseURLObj = URL(string: base) {
            if let resolved = URL(string: trimmed, relativeTo: baseURLObj)?.absoluteURL {
                return resolved.absoluteString
            }
            if let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
               let resolved = URL(string: encoded, relativeTo: baseURLObj)?.absoluteURL {
                return resolved.absoluteString
            }
        }
        return trimmed
    }

    static func convertGitHubBlobToRaw(_ rawUrl: String) -> String? {
        guard let url = URL(string: rawUrl),
              let host = url.host?.lowercased(),
              host == "github.com" else { return nil }
        let parts = url.path.split(separator: "/").map(String.init)
        guard parts.count >= 5, parts[2] == "blob" else { return nil }
        let owner = parts[0]
        let repo = parts[1]
        let ref = parts[3]
        let filePath = parts[4...].joined(separator: "/")
        return "https://raw.githubusercontent.com/\(owner)/\(repo)/\(ref)/\(filePath)"
    }

    static func lfsMediaUrl(for rawUrl: String) -> String? {
        guard let url = URL(string: rawUrl),
              url.host?.lowercased() == "raw.githubusercontent.com" else { return nil }
        let trimmedPath = url.path.hasPrefix("/") ? String(url.path.dropFirst()) : url.path
        let parts = trimmedPath.split(separator: "/").map(String.init)
        guard parts.count >= 4 else { return nil }
        return "https://media.githubusercontent.com/media/\(parts.joined(separator: "/"))"
    }

    static func jsdelivrMirrorUrl(for rawUrl: String) -> String? {
        guard let url = URL(string: rawUrl),
              url.host?.lowercased() == "raw.githubusercontent.com" else { return nil }
        let trimmedPath = url.path.hasPrefix("/") ? String(url.path.dropFirst()) : url.path
        let parts = trimmedPath.split(separator: "/").map(String.init)
        guard parts.count >= 4 else { return nil }
        let owner = parts[0]
        let repo = parts[1]
        let ref = parts[2]
        let filePath = parts[3...].joined(separator: "/")
        return "https://cdn.jsdelivr.net/gh/\(owner)/\(repo)@\(ref)/\(filePath)"
    }

    /// 兼容标准 PK 头及带前置字节的 ZIP（扫描尾部 EOCD `0x06054b50`，对齐原版 Coda `PluginArchive`）。
    static func looksLikeZipArchive(_ data: Data) -> Bool {
        guard data.count >= 22 else { return false }
        let bytes = [UInt8](data)
        if bytes[0] == 0x50 && bytes[1] == 0x4B {
            let b2 = bytes[2], b3 = bytes[3]
            if (b2 == 0x03 && b3 == 0x04) || (b2 == 0x05 && b3 == 0x06) || (b2 == 0x07 && b3 == 0x08) {
                return true
            }
        }
        let minOffset = max(0, bytes.count - 22 - 65_535)
        var i = bytes.count - 22
        while i >= minOffset {
            if bytes[i] == 0x50 && bytes[i + 1] == 0x4B && bytes[i + 2] == 0x05 && bytes[i + 3] == 0x06 {
                return true
            }
            i -= 1
        }
        return false
    }

    static func parsePluginIndex(_ rawJson: String, baseUrl: String? = nil) -> [PluginSourceIndexItem] {
        guard let data = rawJson.trimmingCharacters(in: .whitespacesAndNewlines).data(using: .utf8),
              let parsed = try? JSONSerialization.jsonObject(with: data) else {
            return []
        }
        let arr: [[String: Any]]
        if let list = parsed as? [[String: Any]] {
            arr = list
        } else if let obj = parsed as? [String: Any] {
            if let list = (obj["plugins"] as? [[String: Any]])
                ?? (obj["items"] as? [[String: Any]])
                ?? (obj["list"] as? [[String: Any]])
                ?? (obj["sources"] as? [[String: Any]])
                ?? (obj["data"] as? [[String: Any]]) {
                arr = list
            } else if let nested = obj["data"] as? [String: Any] {
                arr = (nested["plugins"] as? [[String: Any]]) ?? (nested["items"] as? [[String: Any]]) ?? []
            } else {
                arr = []
            }
        } else {
            return []
        }
        return arr.compactMap { item in
            let rawUrl = (
                (item["url"] as? String)
                    ?? (item["downloadUrl"] as? String)
                    ?? (item["download_url"] as? String)
                    ?? (item["packageUrl"] as? String)
                    ?? (item["package"] as? String)
                    ?? (item["file"] as? String)
                    ?? (item["src"] as? String)
                    ?? ""
            ).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !rawUrl.isEmpty else { return nil }
            let resolved = resolveUrl(rawUrl, relativeTo: baseUrl)
            guard !resolved.isEmpty else { return nil }
            let id = (item["id"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let name = optLocalizedText(item["name"], fallback: id.isEmpty ? resolved : id)
            return PluginSourceIndexItem(
                id: id.isEmpty ? resolved : id,
                name: name,
                version: item["version"] as? String ?? "",
                url: resolved,
                description: optLocalizedText(item["description"], fallback: "")
            )
        }
    }

    static func extractUrlHost(_ url: String) -> String? {
        URL(string: url)?.host?.lowercased()
    }

    static func manifestAllowsHost(_ manifest: PluginManifest, host: String) -> Bool {
        let norm = host.lowercased()
        guard !manifest.hosts.isEmpty else { return false }
        for raw in manifest.hosts {
            let pattern = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if pattern == "*" || pattern == norm { return true }
            if pattern.hasPrefix("*.") {
                let suffix = String(pattern.dropFirst(2))
                if norm == suffix || norm.hasSuffix(".\(suffix)") { return true }
            }
        }
        return false
    }

    private static func readStringList(_ raw: Any?) -> [String] {
        guard let arr = raw as? [Any] else { return [] }
        return arr.compactMap { item in
            let s = (item as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return s.isEmpty ? nil : s
        }
    }

    private static func optLocalizedText(_ raw: Any?, fallback: String) -> String {
        if let s = raw as? String {
            return s.isEmpty ? fallback : s
        }
        if let dict = raw as? [String: Any] {
            for key in ["zh-Hans", "zh-CN", "zh", "en"] {
                if let v = dict[key] as? String, !v.isEmpty { return v }
            }
        }
        return fallback
    }
}
