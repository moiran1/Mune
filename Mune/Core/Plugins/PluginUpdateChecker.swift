import Foundation

struct PluginUpdateInfo: Identifiable, Hashable, Sendable {
    var id: String { pluginId }
    let pluginId: String
    let pluginName: String
    let currentVersion: String
    let latestVersion: String
    let downloadUrl: String
    let sourceUrl: String
    let description: String
}

/// 插件语义化版本解析与多源更新检测器（对齐鸿蒙版 PluginUpdateChecker.ets）。
enum PluginUpdateChecker {
    static func parseSemanticVersion(_ raw: String) -> [Int]? {
        var cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("v") || cleaned.hasPrefix("V") {
            cleaned.removeFirst()
        }
        if let dashIdx = cleaned.firstIndex(of: "-") {
            cleaned = String(cleaned[..<dashIdx])
        }
        if let plusIdx = cleaned.firstIndex(of: "+") {
            cleaned = String(cleaned[..<plusIdx])
        }
        guard !cleaned.isEmpty else { return nil }
        let parts = cleaned.split(separator: ".").map(String.init)
        guard !parts.isEmpty else { return nil }
        var nums: [Int] = []
        for p in parts {
            guard let n = Int(p), n >= 0 else { return nil }
            nums.append(n)
        }
        return nums
    }

    static func compareSemanticVersions(_ a: [Int], _ b: [Int]) -> Int {
        let maxLen = max(a.count, b.count)
        for i in 0..<maxLen {
            let av = i < a.count ? a[i] : 0
            let bv = i < b.count ? b[i] : 0
            if av != bv { return av < bv ? -1 : 1 }
        }
        return 0
    }

    static func isNewerVersion(current: String, candidate: String) -> Bool {
        guard let cur = parseSemanticVersion(current),
              let cand = parseSemanticVersion(candidate) else {
            return false
        }
        return compareSemanticVersions(cand, cur) > 0
    }

    static func computePluginUpdates(
        installed: [InstalledPluginRecord],
        catalogBySource: [String: [PluginSourceIndexItem]]
    ) -> [PluginUpdateInfo] {
        var updates: [PluginUpdateInfo] = []
        for rec in installed {
            let pid = rec.manifest.id
            let curVer = rec.manifest.version
            var best: PluginUpdateInfo?
            for (sourceUrl, entries) in catalogBySource {
                for entry in entries where entry.id == pid && !entry.url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    guard isNewerVersion(current: curVer, candidate: entry.version) else { continue }
                    if let prev = best {
                        if isNewerVersion(current: prev.latestVersion, candidate: entry.version) {
                            best = PluginUpdateInfo(
                                pluginId: pid,
                                pluginName: rec.manifest.name,
                                currentVersion: curVer,
                                latestVersion: entry.version,
                                downloadUrl: entry.url,
                                sourceUrl: sourceUrl,
                                description: entry.description
                            )
                        }
                    } else {
                        best = PluginUpdateInfo(
                            pluginId: pid,
                            pluginName: rec.manifest.name,
                            currentVersion: curVer,
                            latestVersion: entry.version,
                            downloadUrl: entry.url,
                            sourceUrl: sourceUrl,
                            description: entry.description
                        )
                    }
                }
            }
            if let hit = best {
                updates.append(hit)
            }
        }
        return updates
    }
}
