import Foundation

struct CachedStreamEntry: Sendable {
    let stream: ResolvedAudioStream
    let expiresAtMs: Int64
}

/// 音源解析与切换器：15 分钟取链缓存 + 官方插件/洛雪音源优先级回退 + 候选源搜索。
final class SourceSwitcher: @unchecked Sendable {
    static let cacheTtlMs: Int64 = 15 * 60 * 1000

    private let lock = NSLock()
    private var urlCache: [String: CachedStreamEntry] = [:]
    private var lyricCache: [String: LyricsData] = [:]

    func getCachedStream(songKey: String, quality: AudioQuality, nowMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000)) -> ResolvedAudioStream? {
        let key = "\(songKey)|\(quality.apiValue)"
        lock.lock()
        defer { lock.unlock() }
        guard let entry = urlCache[key] else { return nil }
        if nowMs >= entry.expiresAtMs {
            urlCache.removeValue(forKey: key)
            return nil
        }
        return entry.stream
    }

    func putCachedStream(songKey: String, quality: AudioQuality, stream: ResolvedAudioStream, nowMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000)) {
        let key = "\(songKey)|\(quality.apiValue)"
        lock.lock()
        urlCache[key] = CachedStreamEntry(stream: stream, expiresAtMs: nowMs + Self.cacheTtlMs)
        if urlCache.count > 120 {
            let expired = urlCache.filter { $0.value.expiresAtMs <= nowMs }.map(\.key)
            for k in expired { urlCache.removeValue(forKey: k) }
        }
        lock.unlock()
    }

    func invalidateStream(songKey: String, quality: AudioQuality) {
        let key = "\(songKey)|\(quality.apiValue)"
        lock.lock()
        urlCache.removeValue(forKey: key)
        lock.unlock()
    }

    func getCachedLyrics(songKey: String) -> LyricsData? {
        lock.lock()
        defer { lock.unlock() }
        return lyricCache[songKey]
    }

    func putCachedLyrics(songKey: String, lyrics: LyricsData) {
        lock.lock()
        lyricCache[songKey] = lyrics
        if lyricCache.count > 80 {
            lyricCache.removeValue(forKey: lyricCache.keys.first!)
        }
        lock.unlock()
    }

    func resolveAudio(
        song: Song,
        quality: AudioQuality,
        mode: SourceSelectionMode,
        pluginManager: PluginManager,
        blacklistLabels: Set<String> = []
    ) async -> ResolvedAudioStream? {
        if blacklistLabels.isEmpty, let cached = getCachedStream(songKey: song.stableKey, quality: quality) {
            return cached
        }

        let tryOfficial = mode == .auto || mode == .official
        let tryLx = mode == .auto || mode == .lx

        // 1. 先尝试原平台官方插件
        if tryOfficial, let plat = pluginManager.platform(for: song.provider), !blacklistLabels.contains(plat.displayName) {
            if let stream = await plat.getAudioUrl(song, quality: quality) {
                putCachedStream(songKey: song.stableKey, quality: quality, stream: stream)
                return stream
            }
        }

        // 2. 尝试洛雪自定义音源（按平台映射）
        if tryLx {
            let lxPlat = PlatformBrandHelper.toLxPlatform(song.provider)
            let lxQuality = mapQualityToLx(quality)
            for lx in pluginManager.activeLxRuntimes() where lx.supportsPlatform(lxPlat) {
                let label = lx.metadata.name.isEmpty ? "洛雪音源" : lx.metadata.name
                if blacklistLabels.contains(label) { continue }
                do {
                    let url = try await lx.getMusicUrl(
                        lxPlatform: lxPlat,
                        quality: lxQuality,
                        songId: song.id,
                        title: song.title,
                        artist: song.artistText,
                        albumName: song.album?.name ?? ""
                    )
                    let stream = ResolvedAudioStream(url: url, headers: [:], sourceLabel: label, quality: quality.apiValue, isLx: true)
                    pluginManager.markLxResolveResult(lx.id, ok: true, detail: "最近取链成功")
                    putCachedStream(songKey: song.stableKey, quality: quality, stream: stream)
                    return stream
                } catch {
                    pluginManager.markLxResolveResult(lx.id, ok: false, detail: error.localizedDescription)
                }
            }
        }

        // 3. 跨平台同名搜索回退
        if tryOfficial {
            let query = "\(song.title) \(song.artists.first?.name ?? "")".trimmingCharacters(in: .whitespaces)
            for plat in pluginManager.activePlatforms where plat.sourceId != song.provider && plat.canSearch() {
                if blacklistLabels.contains(plat.displayName) { continue }
                let matches = await plat.searchSongs(query, limit: 5)
                guard let best = matches.first(where: { isSongMatch(original: song, candidate: $0) }) else { continue }
                if let stream = await plat.getAudioUrl(best, quality: quality) {
                    putCachedStream(songKey: song.stableKey, quality: quality, stream: stream)
                    return stream
                }
            }
        }
        return nil
    }

    func findCandidates(song: Song, quality: AudioQuality, pluginManager: PluginManager) async -> [AudioCandidate] {
        var candidates: [AudioCandidate] = []
        let lxPlat = PlatformBrandHelper.toLxPlatform(song.provider)
        for lx in pluginManager.activeLxRuntimes() where lx.supportsPlatform(lxPlat) {
            let label = lx.metadata.name.isEmpty ? "洛雪音源" : lx.metadata.name
            candidates.append(AudioCandidate(
                id: "lx:\(lx.id):\(song.id)",
                sourceId: lx.id,
                sourceLabel: "\(label) · 洛雪",
                isLx: true,
                song: song,
                quality: quality,
                matchScore: 100
            ))
        }
        if let plat = pluginManager.platform(for: song.provider) {
            candidates.append(AudioCandidate(
                id: "pl:\(plat.sourceId):\(song.id)",
                sourceId: plat.sourceId,
                sourceLabel: "\(PlatformBrandHelper.displayName(for: plat.sourceId)) · 原曲",
                isLx: false,
                song: song,
                quality: quality,
                matchScore: 95
            ))
        }
        let query = "\(song.title) \(song.artists.first?.name ?? "")".trimmingCharacters(in: .whitespaces)
        await withTaskGroup(of: [AudioCandidate].self) { group in
            for plat in pluginManager.activePlatforms where plat.sourceId != song.provider && plat.canSearch() {
                group.addTask {
                    let hits = await plat.searchSongs(query, limit: 4)
                    return hits.filter { Self.scoreMatch(original: song, candidate: $0) >= 60 }.map { hit in
                        AudioCandidate(
                            id: "pl:\(plat.sourceId):\(hit.id)",
                            sourceId: plat.sourceId,
                            sourceLabel: PlatformBrandHelper.displayName(for: plat.sourceId),
                            isLx: false,
                            song: hit,
                            quality: quality,
                            matchScore: Self.scoreMatch(original: song, candidate: hit)
                        )
                    }
                }
            }
            for await batch in group {
                candidates.append(contentsOf: batch)
            }
        }
        return candidates.sorted { $0.matchScore > $1.matchScore }
    }

    func resolveSpecificCandidate(_ candidate: AudioCandidate, pluginManager: PluginManager) async -> ResolvedAudioStream? {
        if candidate.isLx {
            guard let lx = pluginManager.activeLxRuntimes().first(where: { $0.id == candidate.sourceId }) else { return nil }
            let lxPlat = PlatformBrandHelper.toLxPlatform(candidate.song.provider)
            guard let url = try? await lx.getMusicUrl(
                lxPlatform: lxPlat,
                quality: mapQualityToLx(candidate.quality),
                songId: candidate.song.id,
                title: candidate.song.title,
                artist: candidate.song.artistText,
                albumName: candidate.song.album?.name ?? ""
            ) else { return nil }
            return ResolvedAudioStream(url: url, headers: [:], sourceLabel: candidate.sourceLabel, quality: candidate.quality.apiValue, isLx: true)
        } else {
            guard let plat = pluginManager.platform(for: candidate.sourceId) else { return nil }
            return await plat.getAudioUrl(candidate.song, quality: candidate.quality)
        }
    }

    private func mapQualityToLx(_ q: AudioQuality) -> String {
        switch q {
        case .standard, .higher: return "128k"
        case .exhigh: return "320k"
        case .lossless: return "flac"
        case .hires, .jymaster: return "flac24bit"
        }
    }

    private func isSongMatch(original: Song, candidate: Song) -> Bool {
        Self.scoreMatch(original: original, candidate: candidate) >= 70
    }

    static func scoreMatch(original: Song, candidate: Song) -> Int {
        let t1 = LocalTasteRecommender.normalizeToken(original.title)
        let t2 = LocalTasteRecommender.normalizeToken(candidate.title)
        guard !t1.isEmpty, !t2.isEmpty else { return 0 }
        var score = 0
        if t1 == t2 { score += 60 }
        else if t1.contains(t2) || t2.contains(t1) { score += 40 }
        else { return 0 }

        let a1 = LocalTasteRecommender.normalizeToken(original.artists.first?.name ?? "")
        let a2 = LocalTasteRecommender.normalizeToken(candidate.artists.first?.name ?? "")
        if !a1.isEmpty && !a2.isEmpty {
            if a1 == a2 { score += 30 }
            else if a1.contains(a2) || a2.contains(a1) { score += 20 }
        }
        if original.durationMs > 0 && candidate.durationMs > 0 {
            let diff = abs(original.durationMs - candidate.durationMs)
            if diff <= 3000 { score += 10 }
            else if diff > 15_000 { score -= 25 }
        }
        return score
    }
}
