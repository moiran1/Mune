import Foundation

enum ShareLinkTarget: Equatable, Sendable {
    case song(provider: String, id: String)
    case playlist(provider: String, id: String)
    case album(provider: String, id: String)
    case artist(provider: String, id: String)
}

enum ShareLinkParser {
    static func parse(_ rawInput: String) -> ShareLinkTarget? {
        let text = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }

        // 网易云音乐
        if text.contains("163.com") || text.contains("163cn.tv") {
            if let id = extractParam(text, pattern: "playlist\\?[^\\s]*id=(\\d+)") ?? extractParam(text, pattern: "playlist/(\\d+)") {
                return .playlist(provider: "netease", id: id)
            }
            if let id = extractParam(text, pattern: "album\\?[^\\s]*id=(\\d+)") ?? extractParam(text, pattern: "album/(\\d+)") {
                return .album(provider: "netease", id: id)
            }
            if let id = extractParam(text, pattern: "artist\\?[^\\s]*id=(\\d+)") ?? extractParam(text, pattern: "artist/(\\d+)") {
                return .artist(provider: "netease", id: id)
            }
            if let id = extractParam(text, pattern: "song\\?[^\\s]*id=(\\d+)") ?? extractParam(text, pattern: "song/(\\d+)") {
                return .song(provider: "netease", id: id)
            }
        }

        // QQ 音乐
        if text.contains("y.qq.com") || text.contains("music.qq.com") {
            if let id = extractParam(text, pattern: "playlist/(\\d+)") ?? extractParam(text, pattern: "id=(\\d+)") {
                if text.contains("playlist") || text.contains("playsquare") {
                    return .playlist(provider: "qq", id: id)
                }
            }
            if let id = extractParam(text, pattern: "songDetail/([A-Za-z0-9]+)") ?? extractParam(text, pattern: "songmid=([A-Za-z0-9]+)") {
                return .song(provider: "qq", id: id)
            }
            if let id = extractParam(text, pattern: "albumDetail/([A-Za-z0-9]+)") {
                return .album(provider: "qq", id: id)
            }
            if let id = extractParam(text, pattern: "singer/([A-Za-z0-9]+)") {
                return .artist(provider: "qq", id: id)
            }
        }

        // 酷狗
        if text.contains("kugou.com") {
            if let id = extractParam(text, pattern: "special/single/(\\d+)") ?? extractParam(text, pattern: "collection_([A-Za-z0-9_]+)") {
                return .playlist(provider: "kugou", id: id)
            }
        }

        // 酷我
        if text.contains("kuwo.cn") {
            if let id = extractParam(text, pattern: "playlist_detail/(\\d+)") {
                return .playlist(provider: "kuwo", id: id)
            }
            if let id = extractParam(text, pattern: "play_detail/(\\d+)") {
                return .song(provider: "kuwo", id: id)
            }
        }

        return nil
    }

    private static func extractParam(_ text: String, pattern: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              match.numberOfRanges >= 2,
              let range = Range(match.range(at: 1), in: text) else {
            return nil
        }
        return String(text[range])
    }
}
