import Foundation

struct PlatformBrandInfo: Sendable {
    let id: String
    let displayName: String
    let shortName: String
    let hexColor: UInt32
}

enum PlatformBrandHelper {
    private static let map: [String: PlatformBrandInfo] = [
        "netease": PlatformBrandInfo(id: "netease", displayName: "网易云音乐", shortName: "网易云", hexColor: 0xE60026),
        "wy": PlatformBrandInfo(id: "wy", displayName: "网易云音乐", shortName: "网易云", hexColor: 0xE60026),
        "qq": PlatformBrandInfo(id: "qq", displayName: "QQ 音乐", shortName: "QQ音乐", hexColor: 0x31C27C),
        "tx": PlatformBrandInfo(id: "tx", displayName: "QQ 音乐", shortName: "QQ音乐", hexColor: 0x31C27C),
        "kugou": PlatformBrandInfo(id: "kugou", displayName: "酷狗音乐", shortName: "酷狗", hexColor: 0x2CA2F9),
        "kg": PlatformBrandInfo(id: "kg", displayName: "酷狗音乐", shortName: "酷狗", hexColor: 0x2CA2F9),
        "kuwo": PlatformBrandInfo(id: "kuwo", displayName: "酷我音乐", shortName: "酷我", hexColor: 0xFFAA00),
        "kw": PlatformBrandInfo(id: "kw", displayName: "酷我音乐", shortName: "酷我", hexColor: 0xFFAA00),
        "migu": PlatformBrandInfo(id: "migu", displayName: "咪咕音乐", shortName: "咪咕", hexColor: 0xE4007F),
        "mg": PlatformBrandInfo(id: "mg", displayName: "咪咕音乐", shortName: "咪咕", hexColor: 0xE4007F),
        "qishui": PlatformBrandInfo(id: "qishui", displayName: "汽水音乐", shortName: "汽水", hexColor: 0x00D8C9),
        "soda": PlatformBrandInfo(id: "soda", displayName: "汽水音乐", shortName: "汽水", hexColor: 0x00D8C9),
        "bilibili": PlatformBrandInfo(id: "bilibili", displayName: "哔哩哔哩", shortName: "B站", hexColor: 0xFB7299),
        "bodian": PlatformBrandInfo(id: "bodian", displayName: "波点音乐", shortName: "波点", hexColor: 0x5B6CFF),
        "apple": PlatformBrandInfo(id: "apple", displayName: "Apple Music", shortName: "AM", hexColor: 0xFA243C)
    ]

    static func info(for provider: String) -> PlatformBrandInfo {
        let lower = provider.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let hit = map[lower] { return hit }
        for (k, v) in map where lower.contains(k) {
            return v
        }
        let label = provider.isEmpty ? "未知音源" : provider
        return PlatformBrandInfo(id: lower, displayName: label, shortName: label, hexColor: 0x7A8599)
    }

    static func displayName(for provider: String) -> String {
        info(for: provider).displayName
    }

    static func shortName(for provider: String) -> String {
        info(for: provider).shortName
    }

    /// 映射至洛雪标准平台代号（wy/tx/kg/kw/mg）
    static func toLxPlatform(_ provider: String) -> String {
        switch provider.lowercased() {
        case let s where s.contains("netease") || s == "wy": return "wy"
        case let s where s.contains("qq") || s == "tx": return "tx"
        case let s where s.contains("kugou") || s == "kg": return "kg"
        case let s where s.contains("kuwo") || s == "kw" || s.contains("bodian"): return "kw"
        case let s where s.contains("migu") || s == "mg": return "mg"
        default: return provider.lowercased()
        }
    }
}
