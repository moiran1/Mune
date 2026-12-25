import Foundation

/// 端侧口味推荐引擎：根据红心歌单、自建歌单、听歌统计构建种子画像，支持跨平台签名去重与屏蔽过滤。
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

    static func buildSeedSongs(
        config: TastePreferenceConfig,
        likedSongs: [Song],
        localPlaylists: [LocalPlaylist],
        platformLikedSongs: [Song] = [],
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
        platformLikedSongs: [Song] = []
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
            return ["华语流行", "独立音乐", "轻音乐"]
        }
        return Array(ranked.shuffled().prefix(maxCount))
    }

    static func filterAndRank(
        candidates: [Song],
        dedupSignatures: Set<String>,
        disliked: [DislikedSongEntry],
        allowedProviders: Set<String>? = nil,
        limit: Int = 36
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

        // Round-Robin 跨平台混排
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
