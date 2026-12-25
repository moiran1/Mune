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
    static func parseManifest(_ rawJson: String) throws -> PluginManifest {
        guard let data = rawJson.data(using: .utf8),
              let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw HostCryptoError.invalidInput("plugin.json 不是有效的 JSON 对象")
        }
        let id = (obj["id"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty else {
            throw HostCryptoError.invalidInput("plugin.json 缺少 id")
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

    static func parsePluginIndex(_ rawJson: String) -> [PluginSourceIndexItem] {
        guard let data = rawJson.trimmingCharacters(in: .whitespacesAndNewlines).data(using: .utf8),
              let parsed = try? JSONSerialization.jsonObject(with: data) else {
            return []
        }
        let arr: [[String: Any]]
        if let list = parsed as? [[String: Any]] {
            arr = list
        } else if let obj = parsed as? [String: Any] {
            arr = (obj["plugins"] as? [[String: Any]]) ?? (obj["items"] as? [[String: Any]]) ?? []
        } else {
            return []
        }
        return arr.compactMap { item in
            let url = ((item["url"] as? String) ?? (item["downloadUrl"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !url.isEmpty else { return nil }
            let id = (item["id"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let name = optLocalizedText(item["name"], fallback: id.isEmpty ? url : id)
            return PluginSourceIndexItem(
                id: id.isEmpty ? url : id,
                name: name,
                version: item["version"] as? String ?? "",
                url: url,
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
