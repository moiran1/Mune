import Foundation

enum TastePresetMode: String, CaseIterable, Identifiable, Sendable {
    case local
    case platform
    case hybrid

    var id: String { rawValue }

    var label: String {
        switch self {
        case .local: return "仅本地"
        case .platform: return "仅平台"
        case .hybrid: return "本地+平台"
        }
    }
}

/// 端侧口味推荐引擎：根据红心歌单、本地/平台歌单（支持逐歌单参考与去重双开关）、听歌统计构建种子画像。
enum LocalTasteRecommender {
    static func songSignature(_ song: Song) -> String {
        let title = normalizeToken(song.title)
        let artist = normalizeToken(song.artists.first?.name ?? "")
        return "\(title)|\(artist)"
    }

    static func normalizeToken(_ raw: String) -> String {
        raw.lowercased()
            .replacingOccurrences(of: "\\([^)]*\\)|（[^）]*）", with: "", options: .regularExpression)
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .joined()
    }

    static func config(for preset: TastePresetMode, current: TastePreferenceConfig = TastePreferenceConfig()) -> TastePreferenceConfig {
        var next = current
        switch preset {
        case .local:
            next.includeLocalLiked = true
            next.dedupLocalLiked = true
            next.localPlaylistSeedMode = "all"
            next.localPlaylistDedupMode = "all"
            next.includePlatformLiked = false
            next.dedupPlatformLiked = false
            next.platformPlaylistSeedMode = "none"
            next.platformPlaylistDedupMode = "none"
        case .platform:
            next.includeLocalLiked = false
            next.dedupLocalLiked = false
            next.localPlaylistSeedMode = "none"
            next.localPlaylistDedupMode = "none"
            next.includePlatformLiked = true
            next.dedupPlatformLiked = true
            next.platformPlaylistSeedMode = "all"
            next.platformPlaylistDedupMode = "all"
        case .hybrid:
            next.includeLocalLiked = true
            next.dedupLocalLiked = true
            next.localPlaylistSeedMode = "all"
            next.localPlaylistDedupMode = "all"
            next.includePlatformLiked = true
            next.dedupPlatformLiked = true
            next.platformPlaylistSeedMode = "all"
            next.platformPlaylistDedupMode = "all"
        }
        return next
    }

    static func inferPreset(from config: TastePreferenceConfig) -> TastePresetMode? {
        let hasLocal = config.includeLocalLiked || config.localPlaylistSeedMode != "none"
        let hasPlat = config.includePlatformLiked || config.platformPlaylistSeedMode != "none"
        if hasLocal && hasPlat { return .hybrid }
        if hasPlat { return .platform }
        if hasLocal { return .local }
        return nil
    }

    static func isItemSelected(mode: String, selectedIds: [String], itemId: String) -> Bool {
        switch mode {
        case "all": return true
        case "selected": return selectedIds.contains(itemId)
        default: return false
        }
    }

    static func toggleSelection(
        currentMode: String,
        currentIds: [String],
        allIds: [String],
        togglingId: String,
        enabled: Bool
    ) -> (mode: String, ids: [String]) {
        var set = Set<String>()
        if currentMode == "all" {
            set.formUnion(allIds)
        } else if currentMode == "selected" {
            set.formUnion(currentIds)
        }
        if enabled { set.insert(togglingId) } else { set.remove(togglingId) }
        if set.isEmpty { return ("none", []) }
        if !allIds.isEmpty && set.count >= allIds.count && allIds.allSatisfy({ set.contains($0) }) {
            return ("all", [])
        }
        return ("selected", Array(set).sorted())
    }

    static func formatSummary(
        config: TastePreferenceConfig,
        localPlaylistCount: Int,
        platformPlaylistCount: Int,
        recallPlatformCount: Int
    ) -> String {
        var parts: [String] = []
        if config.includeLocalLiked { parts.append("本地红心") }
        if config.includePlatformLiked { parts.append("平台红心") }
        if config.useListeningStats { parts.append("听歌统计") }
        switch config.localPlaylistSeedMode {
        case "all":
            if localPlaylistCount > 0 { parts.append("全部本地歌单") }
        case "selected":
            if !config.selectedLocalSeedPlaylistIds.isEmpty {
                parts.append("\(config.selectedLocalSeedPlaylistIds.count)个本地歌单")
            }
        default: break
        }
        switch config.platformPlaylistSeedMode {
        case "all":
            if platformPlaylistCount > 0 { parts.append("全部平台歌单") }
        case "selected":
            if !config.selectedPlatformSeedPlaylistKeys.isEmpty {
                parts.append("\(config.selectedPlatformSeedPlaylistKeys.count)个平台歌单")
            }
        default: break
        }
        let sourceText = parts.isEmpty ? "默认精选口味" : parts.joined(separator: " · ")
        let recallText: String
        switch config.recallPlatformMode {
        case "selected":
            recallText = config.selectedRecallPlatformIds.isEmpty ? "无召回平台" : "召回 \(config.selectedRecallPlatformIds.count) 平台"
        case "none":
            recallText = "无召回平台"
        default:
            recallText = recallPlatformCount > 0 ? "全部 \(recallPlatformCount) 平台" : "全部平台"
        }
        return "参考：\(sourceText) ｜ \(recallText)"
    }

    static func buildSeedSongs(
        config: TastePreferenceConfig,
        likedSongs: [Song],
        localPlaylists: [LocalPlaylist],
        platformLikedSongs: [Song] = [],
        platformPlaylists: [String: [Song]] = [:],
        topStatSongs: [PlayStatEntry] = []
    ) -> [Song] {
        var seeds: [Song] = []
        if config.includeLocalLiked {
            seeds.append(contentsOf: likedSongs)
        }
        if config.includePlatformLiked {
            seeds.append(contentsOf: platformLikedSongs)
        }
        switch config.localPlaylistSeedMode {
        case "all":
            for pl in localPlaylists { seeds.append(contentsOf: pl.songs) }
        case "selected":
            let selected = Set(config.selectedLocalSeedPlaylistIds)
            for pl in localPlaylists where selected.contains(pl.id) {
                seeds.append(contentsOf: pl.songs)
            }
        default: break
        }
        switch config.platformPlaylistSeedMode {
        case "all":
            for (_, list) in platformPlaylists { seeds.append(contentsOf: list) }
        case "selected":
            let selected = Set(config.selectedPlatformSeedPlaylistKeys)
            for (key, list) in platformPlaylists where selected.contains(key) {
                seeds.append(contentsOf: list)
            }
        default: break
        }
        if config.useListeningStats {
            for stat in topStatSongs.prefix(20) where stat.playCount > 0 {
                let parts = stat.key.split(separator: ":", maxSplits: 1)
                let id = parts.count == 2 ? String(parts[1]) : stat.key
                let artists = stat.artist.split(separator: "/").map { ArtistCredit(name: $0.trimmingCharacters(in: .whitespaces)) }
                seeds.append(Song(id: id, provider: stat.provider, title: stat.title, artists: artists, coverUrl: stat.coverUrl))
            }
        }
        return seeds
    }

    static func buildDedupSignatures(
        config: TastePreferenceConfig,
        likedSongs: [Song],
        localPlaylists: [LocalPlaylist],
        platformLikedSongs: [Song] = [],
        platformPlaylists: [String: [Song]] = [:]
    ) -> Set<String> {
        var sigs = Set<String>()
        if config.dedupLocalLiked {
            likedSongs.forEach { sigs.insert(songSignature($0)) }
        }
        if config.dedupPlatformLiked {
            platformLikedSongs.forEach { sigs.insert(songSignature($0)) }
        }
        switch config.localPlaylistDedupMode {
        case "all":
            localPlaylists.flatMap(\.songs).forEach { sigs.insert(songSignature($0)) }
        case "selected":
            let selected = Set(config.selectedLocalDedupPlaylistIds)
            localPlaylists.filter { selected.contains($0.id) }.flatMap(\.songs).forEach { sigs.insert(songSignature($0)) }
        default: break
        }
        switch config.platformPlaylistDedupMode {
        case "all":
            platformPlaylists.values.flatMap { $0 }.forEach { sigs.insert(songSignature($0)) }
        case "selected":
            let selected = Set(config.selectedPlatformDedupPlaylistKeys)
            for (key, list) in platformPlaylists where selected.contains(key) {
                list.forEach { sigs.insert(songSignature($0)) }
            }
        default: break
        }
        return sigs
    }

    static func extractSearchKeywords(from seeds: [Song], maxCount: Int = 5) -> [String] {
        var artistCounts: [String: Int] = [:]
        for song in seeds {
            for a in song.artists {
                let name = a.name.trimmingCharacters(in: .whitespacesAndNewlines)
                if name.count >= 2 {
                    artistCounts[name, default: 0] += 1
                }
            }
        }
        let ranked = artistCounts.sorted { $0.value > $1.value }.map(\.key)
        if ranked.isEmpty {
            return ["华语流行", "独立音乐", "轻音乐", "民谣"]
        }
        return Array(ranked.shuffled().prefix(maxCount))
    }

    static func filterAndRank(
        candidates: [Song],
        dedupSignatures: Set<String>,
        disliked: [DislikedSongEntry],
        allowedProviders: Set<String>? = nil,
        limit: Int = 40
    ) -> [Song] {
        let dislikedKeys = Set(disliked.map(\.key))
        let dislikedSigs = Set(disliked.map(\.signature))
        var seen = Set<String>()
        var buckets: [String: [Song]] = [:]

        for song in candidates {
            if let allowed = allowedProviders, !allowed.isEmpty, !allowed.contains(song.provider) {
                continue
            }
            if dislikedKeys.contains(song.stableKey) { continue }
            let sig = songSignature(song)
            if dislikedSigs.contains(sig) { continue }
            if dedupSignatures.contains(sig) { continue }
            guard seen.insert(sig).inserted else { continue }
            buckets[song.provider, default: []].append(song)
        }

        let keys = buckets.keys.sorted()
        var out: [Song] = []
        var round = 0
        while out.count < limit {
            var added = false
            for k in keys {
                if let list = buckets[k], round < list.count {
                    out.append(list[round])
                    added = true
                    if out.count >= limit { break }
                }
            }
            if !added { break }
            round += 1
        }
        return out
    }
}
