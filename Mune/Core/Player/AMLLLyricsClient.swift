import Foundation

/// AMLL TTML DB（CC0-1.0）逐字歌词库客户端：按平台 ID 直拉社区人工校对的逐字 TTML 歌词。
enum AMLLLyricsClient {
    static let fileBases: [String] = [
        "https://amlldb.bikonoo.com/",
        "https://cdn.jsdelivr.net/gh/amll-dev/amll-ttml-db@main/",
        "https://raw.githubusercontent.com/amll-dev/amll-ttml-db/main/"
    ]

    static func folder(for provider: String) -> String? {
        switch provider.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "netease", "wy", "ncm":
            return "ncm-lyrics"
        case "qq", "tx":
            return "qq-lyrics"
        case "apple", "am", "applemusic":
            return "am-lyrics"
        case "spotify":
            return "spotify-lyrics"
        default:
            return nil
        }
    }

    static func fetchLyrics(for song: Song, timeoutSec: TimeInterval = 4.5) async -> LyricsData? {
        guard let dir = folder(for: song.provider), !song.id.isEmpty else { return nil }
        let safeId = song.id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !safeId.isEmpty else { return nil }

        for base in fileBases {
            guard let url = URL(string: "\(base)\(dir)/\(safeId).ttml") else { continue }
            var req = URLRequest(url: url, cachePolicy: .returnCacheDataElseLoad, timeoutInterval: timeoutSec)
            req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
            guard let (data, resp) = try? await URLSession.shared.data(for: req),
                  let http = resp as? HTTPURLResponse,
                  (200...299).contains(http.statusCode),
                  let text = String(data: data, encoding: .utf8),
                  text.contains("<tt") || text.contains("<p ") else {
                continue
            }
            let parsed = TTMLParser.parse(text)
            if !parsed.isEmpty {
                return LyricsData(ttml: text, lines: parsed)
            }
        }
        return nil
    }
}
