import Foundation

struct CachedStreamEntry: Sendable {
    let stream: ResolvedAudioStream
    let expiresAtMs: Int64
}

struct CachedMatchEntry: Sendable {
    let song: Song
    let expiresAtMs: Int64
}

/// 融合 iOS 原版 Coda / 鸿蒙 / 安卓三端经验的音源解析与切换引擎：
/// 1. 15 分钟完整流缓存（绝不缓存试听片段）+ 10 分钟跨平台同曲匹配缓存；
/// 2. 试听/残缺/占位/低码率/HTML 错误页自动过滤，仅在全源无完整版时才降级返回试听兜底；
/// 3. 并行执行 LX 质量阶梯取链与 3 路并发跨平台搜索，并支持 Apple Music 等外源通过跨平台曲目 ID 驱动 LX 完整解链；
/// 4. 完整实现鸿蒙同款候选评分、版本防误配、就绪度分层、智能推荐排序与切源续播判定。
final class SourceSwitcher: @unchecked Sendable {
    static let cacheTtlMs: Int64 = 15 * 60 * 1000
    static let matchCacheTtlMs: Int64 = 10 * 60 * 1000
    static let maxFallbackSearchConcurrency = 3
    static let maxDirectLxConcurrency = 3
    static let maxCrossPlatformMatches = 2
    static let maxCrossPlatformLxPerPlatform = 2
    static let maxCrossPlatformAudioConcurrency = 3

    let healthTracker = SourceHealthTracker()
    private let lock = NSLock()
    private var urlCache: [String: CachedStreamEntry] = [:]
    private var matchCache: [String: CachedMatchEntry] = [:]
    private var lyricCache: [String: LyricsData] = [:]

    // MARK: - Caches

    func getCachedStream(songKey: String, quality: AudioQuality, nowMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000)) -> ResolvedAudioStream? {
        let key = "\(songKey)|\(quality.apiValue)"
        lock.lock()
        defer { lock.unlock() }
        guard let entry = urlCache[key] else { return nil }
        if nowMs >= entry.expiresAtMs || entry.stream.isTrial {
            urlCache.removeValue(forKey: key)
            return nil
        }
        return entry.stream
    }

    func putCachedStream(songKey: String, quality: AudioQuality, stream: ResolvedAudioStream, nowMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000)) {
        // 绝不缓存试听片段，防止后续一直重复播放 30s 试听
        guard !stream.isTrial, !stream.url.isEmpty else { return }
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

    func getCachedMatch(sourceId: String, songKey: String, nowMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000)) -> Song? {
        let key = "\(sourceId)|\(songKey)"
        lock.lock()
        defer { lock.unlock() }
        guard let entry = matchCache[key] else { return nil }
        if nowMs >= entry.expiresAtMs {
            matchCache.removeValue(forKey: key)
            return nil
        }
        return entry.song
    }

    func putCachedMatch(sourceId: String, songKey: String, matched: Song, nowMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000)) {
        let key = "\(sourceId)|\(songKey)"
        lock.lock()
        matchCache[key] = CachedMatchEntry(song: matched, expiresAtMs: nowMs + Self.matchCacheTtlMs)
        if matchCache.count > 240 {
            let expired = matchCache.filter { $0.value.expiresAtMs <= nowMs }.map(\.key)
            for k in expired { matchCache.removeValue(forKey: k) }
        }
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

    // MARK: - Unified QualityRace Resolution Pipeline

    func resolveAudio(
        song: Song,
        quality: AudioQuality,
        mode: SourceSelectionMode,
        pluginManager: PluginManager,
        blacklistLabels: Set<String> = [],
        loggedInProviders: Set<String> = []
    ) async -> ResolvedAudioStream? {
        if blacklistLabels.isEmpty, let cached = getCachedStream(songKey: song.stableKey, quality: quality) {
            return cached
        }

        let tryOfficial = mode == .auto || mode == .official
        let tryLx = mode == .auto || mode == .lx
        let previewBox = PreviewFallbackBox()

        let ownPlatform: ScriptPlatform? = tryOfficial ? pluginManager.platform(for: song.provider).flatMap { plat in
            plat.canAudio() && !isBlacklisted(plat.displayName, blacklist: blacklistLabels) ? plat : nil
        } : nil

        let ownSourceKey = "official:\(song.provider)"
        let ownCanRaceStaggered: Bool = {
            guard let plat = ownPlatform else { return false }
            if song.vip { return false }
            if healthTracker.isInCooldown(sourceKey: ownSourceKey) { return false }
            if healthTracker.hasRecentTrackFailure(songKey: song.stableKey, sourceKey: ownSourceKey) { return false }
            if plat.canLogin() && !loggedInProviders.contains(song.provider) { return false }
            return true
        }()

        // 阶段 A：若原平台已登录（或免登录）、非 VIP 且未冷却，先给 800ms 独占窗口；
        // 超时或返回试听/失败则立刻进入全源并发竞速，绝不死等。
        // 阶段 A：创建唯一原平台在飞 Task；若已登录（或免登录）、非 VIP 且未冷却，先给 1.5s 独占窗口；
        // 超时后不取消也不重复发起，阶段 B 直接复用同一个 ownTask 参与直连竞速。
        var ownTask: Task<ResolvedAudioStream?, Never>? = nil
        if let plat = ownPlatform,
           !healthTracker.hasRecentTrackFailure(songKey: song.stableKey, sourceKey: ownSourceKey) {
            ownTask = Task<ResolvedAudioStream?, Never> { [weak self] in
                guard let self = self else { return nil }
                return await self.attemptOfficialPlatform(
                    plat: plat,
                    targetSong: song,
                    originalSong: song,
                    quality: quality,
                    sourceKey: ownSourceKey,
                    previewBox: previewBox,
                    allowSkipProbeIfComplete: true
                )
            }
            if ownCanRaceStaggered, let inFlightOwn = ownTask {
                let fastOwn: ResolvedAudioStream? = await withTaskGroup(of: ResolvedAudioStream?.self) { group in
                    group.addTask { await inFlightOwn.value }
                    group.addTask {
                        try? await Task.sleep(nanoseconds: 1_500_000_000)
                        return nil
                    }
                    let first = await group.next() ?? nil
                    group.cancelAll()
                    return first
                }
                if let fastHit = fastOwn {
                    putCachedStream(songKey: song.stableKey, quality: quality, stream: fastHit)
                    return fastHit
                }
            }
        }

        // 阶段 B：直连竞速（复用原平台 ownTask + 直连 LX 并发首胜，最大并发 3）
        let directWinner: ResolvedAudioStream? = await withTaskGroup(of: ResolvedAudioStream?.self) { group in
            if let inFlightOwn = ownTask {
                group.addTask { await inFlightOwn.value }
            }
            if tryLx {
                let lxPlat = PlatformBrandHelper.toLxPlatform(song.provider)
                let directRuntimes = self.rankedLxRuntimes(
                    pluginManager.activeLxRuntimes().filter { $0.supportsPlatform(lxPlat) }
                )
                if !directRuntimes.isEmpty {
                    group.addTask { [weak self] in
                        guard let self = self else { return nil }
                        let directOps: [@Sendable () async -> ResolvedAudioStream?] = directRuntimes.map { lx in
                            { [weak self] in
                                guard let self = self else { return nil }
                                return await self.resolveSingleLxRuntime(
                                    lx: lx,
                                    targetSong: song,
                                    originalSongKey: song.stableKey,
                                    desiredQuality: quality,
                                    pluginManager: pluginManager,
                                    blacklistLabels: blacklistLabels,
                                    crossPlatform: false,
                                    expectedDurationMs: song.durationMs
                                )
                            }
                        }
                        return await self.runLimitedFirstWin(limit: Self.maxDirectLxConcurrency, operations: directOps)
                    }
                }
            }

            for await result in group {
                if let hit = result {
                    ownTask?.cancel()
                    group.cancelAll()
                    return hit
                }
            }
            return nil
        }

        if let winner = directWinner {
            putCachedStream(songKey: song.stableKey, quality: quality, stream: winner)
            return winner
        }

        // 阶段 C：仅在直连官方与直连 LX 均失败后，才执行跨平台回退（前 2 个命中平台 × 前 2 个健康 LX，总并发 <= 3）
        let otherPlatformsRaw = (tryOfficial || tryLx)
            ? pluginManager.activePlatforms.filter { $0.sourceId != song.provider && ($0.canSearch() || $0.isForeignSongSource()) }
            : []
        let rankedOtherKeys = healthTracker.rankSources(otherPlatformsRaw.map { "official:\($0.sourceId)" })
        let otherPlatformOrderMap = Dictionary(uniqueKeysWithValues: rankedOtherKeys.enumerated().map { ($1, $0) })
        let otherPlatforms = otherPlatformsRaw.sorted {
            (otherPlatformOrderMap["official:\($0.sourceId)"] ?? Int.max) < (otherPlatformOrderMap["official:\($1.sourceId)"] ?? Int.max)
        }

        if !otherPlatforms.isEmpty,
           let crossWinner = await raceCrossPlatformSources(
               song: song,
               platforms: otherPlatforms,
               quality: quality,
               tryOfficial: tryOfficial,
               tryLx: tryLx,
               pluginManager: pluginManager,
               blacklistLabels: blacklistLabels,
               previewBox: previewBox
           ) {
            putCachedStream(songKey: song.stableKey, quality: quality, stream: crossWinner)
            return crossWinner
        }

        // 阶段 D：仅在所有完整源均不可用时返回试听兜底（绝不写入 15 分钟缓存）
        if var fb = previewBox.get() {
            if !fb.sourceLabel.contains("试听") {
                fb.sourceLabel = "\(fb.sourceLabel) · 试听"
            }
            fb.isTrial = true
            return fb
        }
        return nil
    }

    private func attemptOfficialPlatform(
        plat: ScriptPlatform,
        targetSong: Song,
        originalSong: Song,
        quality: AudioQuality,
        sourceKey: String,
        previewBox: PreviewFallbackBox,
        allowSkipProbeIfComplete: Bool
    ) async -> ResolvedAudioStream? {
        let startMs = Int64(Date().timeIntervalSince1970 * 1000)
        guard let stream = await Self.withOptionalTimeout(5.0, operation: { await plat.getAudioUrl(targetSong, quality: quality) }) else {
            if !Task.isCancelled {
                healthTracker.recordFailure(sourceKey: sourceKey)
                healthTracker.recordTrackFailure(songKey: originalSong.stableKey, sourceKey: sourceKey)
            }
            return nil
        }
        let expectedDur = max(originalSong.durationMs, targetSong.durationMs)
        let metaCheck = AudioStreamValidator.evaluateMetadata(
            url: stream.url,
            isTrialFlag: stream.isTrial,
            durationMs: stream.durationMs,
            bitrate: stream.bitrate,
            sizeBytes: stream.sizeBytes,
            expectedDurationMs: expectedDur
        )
        if metaCheck.isTrialOrIncomplete {
            var fb = stream
            fb.isTrial = true
            previewBox.setIfEmpty(fb)
            healthTracker.recordTrackFailure(songKey: originalSong.stableKey, sourceKey: sourceKey)
            return nil
        }

        // 轻量探测优化：官方源元数据已明确完整（durationMs > 0 且非试听）时跳过阻塞的 3s Range 探测，
        // 交由 AVPlayer readyToPlay 二次时长校验 + 失败自动切源兜底，显著降低推荐页点歌首帧延迟。
        if allowSkipProbeIfComplete && stream.durationMs > 0 && !stream.isTrial {
            let latency = Int64(Date().timeIntervalSince1970 * 1000) - startMs
            healthTracker.recordSuccess(sourceKey: sourceKey, latencyMs: latency)
            return stream
        }

        let probe = await NativeNetProvider.shared.probeAudioStream(
            url: stream.url,
            headers: stream.headers,
            expectedDurationMs: expectedDur,
            timeoutSec: 2.0
        )
        if probe.isTrialOrIncomplete {
            if probe.reason.contains("过小") {
                var fb = stream
                fb.isTrial = true
                previewBox.setIfEmpty(fb)
            }
            healthTracker.recordFailure(sourceKey: sourceKey)
            healthTracker.recordTrackFailure(songKey: originalSong.stableKey, sourceKey: sourceKey)
            return nil
        }
        var verified = stream
        if let badge = probe.detectedFormatBadge {
            verified.format = badge
        }
        let latency = Int64(Date().timeIntervalSince1970 * 1000) - startMs
        healthTracker.recordSuccess(sourceKey: sourceKey, latencyMs: latency)
        return verified
    }

    private func runLimitedFirstWin(
        limit: Int,
        operations: [@Sendable () async -> ResolvedAudioStream?]
    ) async -> ResolvedAudioStream? {
        guard !operations.isEmpty else { return nil }
        let cap = max(1, min(limit, operations.count))
        return await withTaskGroup(of: ResolvedAudioStream?.self) { group in
            var nextIndex = 0
            while nextIndex < cap {
                let op = operations[nextIndex]
                nextIndex += 1
                group.addTask { await op() }
            }
            while let result = await group.next() {
                if let hit = result {
                    group.cancelAll()
                    return hit
                }
                if nextIndex < operations.count && !Task.isCancelled {
                    let op = operations[nextIndex]
                    nextIndex += 1
                    group.addTask { await op() }
                }
            }
            return nil
        }
    }

    private func raceCrossPlatformSources(
        song: Song,
        platforms: [ScriptPlatform],
        quality: AudioQuality,
        tryOfficial: Bool,
        tryLx: Bool,
        pluginManager: PluginManager,
        blacklistLabels: Set<String>,
        previewBox: PreviewFallbackBox
    ) async -> ResolvedAudioStream? {
        var foreignDirect: [ScriptPlatform] = []
        if tryOfficial {
            foreignDirect = platforms.filter {
                $0.isForeignSongSource() && $0.canAudio() && !isBlacklisted($0.displayName, blacklist: blacklistLabels)
            }
        }
        let matchedByProvider = await searchCrossPlatformMatches(song: song, platforms: platforms)
        guard !Task.isCancelled else { return nil }

        var tasks: [@Sendable () async -> ResolvedAudioStream?] = []

        for plat in foreignDirect {
            let sKey = "official:\(plat.sourceId)"
            if healthTracker.hasRecentTrackFailure(songKey: song.stableKey, sourceKey: sKey) { continue }
            tasks.append { [weak self] in
                guard let self = self else { return nil }
                return await self.attemptOfficialPlatform(
                    plat: plat,
                    targetSong: song,
                    originalSong: song,
                    quality: quality,
                    sourceKey: sKey,
                    previewBox: previewBox,
                    allowSkipProbeIfComplete: false
                )
            }
        }

        let matchedPlatforms = Array(
            platforms
                .filter { !$0.isForeignSongSource() && matchedByProvider[$0.sourceId] != nil }
                .prefix(Self.maxCrossPlatformMatches)
        )
        let topLx = tryLx ? self.rankedLxRuntimes(pluginManager.activeLxRuntimes()) : []

        for plat in matchedPlatforms {
            guard let matched = matchedByProvider[plat.sourceId] else { continue }
            if tryOfficial && plat.canAudio() && !isBlacklisted(plat.displayName, blacklist: blacklistLabels) {
                let sKey = "official:\(plat.sourceId)"
                if !healthTracker.hasRecentTrackFailure(songKey: song.stableKey, sourceKey: sKey) {
                    tasks.append { [weak self] in
                        guard let self = self else { return nil }
                        return await self.attemptOfficialPlatform(
                            plat: plat,
                            targetSong: matched,
                            originalSong: song,
                            quality: quality,
                            sourceKey: sKey,
                            previewBox: previewBox,
                            allowSkipProbeIfComplete: true
                        )
                    }
                }
            }
            if tryLx && !topLx.isEmpty {
                let lxPlat = PlatformBrandHelper.toLxPlatform(matched.provider)
                let supporting = Array(topLx.filter { $0.supportsPlatform(lxPlat) }.prefix(Self.maxCrossPlatformLxPerPlatform))
                for lx in supporting {
                    tasks.append { [weak self] in
                        guard let self = self else { return nil }
                        return await self.resolveSingleLxRuntime(
                            lx: lx,
                            targetSong: matched,
                            originalSongKey: song.stableKey,
                            desiredQuality: quality,
                            pluginManager: pluginManager,
                            blacklistLabels: blacklistLabels,
                            crossPlatform: true,
                            expectedDurationMs: max(song.durationMs, matched.durationMs)
                        )
                    }
                }
            }
        }

        return await runLimitedFirstWin(limit: Self.maxCrossPlatformAudioConcurrency, operations: tasks)
    }

    private func rankedLxRuntimes(_ runtimes: [LxRuntime]) -> [LxRuntime] {
        guard runtimes.count > 1 else { return runtimes }
        let orderedKeys = healthTracker.rankSources(runtimes.map { "lx:\($0.id)" })
        let orderMap = Dictionary(uniqueKeysWithValues: orderedKeys.enumerated().map { ($1, $0) })
        return runtimes.sorted {
            (orderMap["lx:\($0.id)"] ?? Int.max) < (orderMap["lx:\($1.id)"] ?? Int.max)
        }
    }

    private func resolveSingleLxRuntime(
        lx: LxRuntime,
        targetSong: Song,
        originalSongKey: String,
        desiredQuality: AudioQuality,
        pluginManager: PluginManager,
        blacklistLabels: Set<String>,
        crossPlatform: Bool,
        expectedDurationMs: Int64
    ) async -> ResolvedAudioStream? {
        let lxPlat = PlatformBrandHelper.toLxPlatform(targetSong.provider)
        let baseName = lx.metadata.name.isEmpty ? "洛雪音源" : lx.metadata.name
        let sourceLabel = crossPlatform
            ? "\(baseName)（\(PlatformBrandHelper.shortName(for: targetSong.provider))）"
            : baseName
        if isBlacklisted(baseName, blacklist: blacklistLabels) || isBlacklisted(sourceLabel, blacklist: blacklistLabels) {
            return nil
        }
        let sKey = "lx:\(lx.id)"
        let trackSKey = "lx:\(lx.id):\(lxPlat)"
        if healthTracker.hasRecentTrackFailure(songKey: originalSongKey, sourceKey: trackSKey) {
            return nil
        }
        let declared = lx.getPlatforms().first { $0.platform == lxPlat }?.qualities.map { $0.lowercased() } ?? []
        let chain = AudioStreamValidator.qualityFallbackChainForLx(desiredQuality)
        let startMs = Int64(Date().timeIntervalSince1970 * 1000)

        for qToken in chain {
            if Task.isCancelled { return nil }
            if !declared.isEmpty && !declared.contains(qToken.lowercased()) {
                continue
            }
            let urlResult: String? = await Self.withOptionalTimeout(4.5) {
                try? await lx.getMusicUrl(
                    lxPlatform: lxPlat,
                    quality: qToken,
                    songId: targetSong.id,
                    title: targetSong.title,
                    artist: targetSong.artistText,
                    albumName: targetSong.album?.name ?? "",
                    timeoutSec: 4.5
                )
            }
            guard let url = urlResult, !url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                continue
            }
            let metaCheck = AudioStreamValidator.evaluateMetadata(
                url: url,
                isTrialFlag: false,
                durationMs: 0,
                bitrate: 0,
                sizeBytes: 0,
                expectedDurationMs: expectedDurationMs
            )
            if metaCheck.isTrialOrIncomplete { continue }
            let headers = ["User-Agent": defaultBrowserUserAgent]
            let probe = await NativeNetProvider.shared.probeAudioStream(
                url: url,
                headers: headers,
                expectedDurationMs: expectedDurationMs,
                timeoutSec: 2.0
            )
            if probe.isTrialOrIncomplete { continue }
            let latency = Int64(Date().timeIntervalSince1970 * 1000) - startMs
            healthTracker.recordSuccess(sourceKey: sKey, latencyMs: latency)
            pluginManager.markLxResolveResult(lx.id, ok: true, detail: "\(lxPlat) · \(qToken)")
            return ResolvedAudioStream(
                url: url,
                headers: headers,
                sourceLabel: sourceLabel,
                quality: qToken,
                isLx: true,
                format: probe.detectedFormatBadge ?? ""
            )
        }
        if !Task.isCancelled {
            healthTracker.recordFailure(sourceKey: sKey)
            healthTracker.recordTrackFailure(songKey: originalSongKey, sourceKey: trackSKey)
            pluginManager.markLxResolveResult(lx.id, ok: false, detail: "未返回有效完整地址")
        }
        return nil
    }

    private func searchCrossPlatformMatches(song: Song, platforms: [ScriptPlatform]) async -> [String: Song] {
        let searchTargets = platforms.filter { $0.canSearch() && !$0.isForeignSongSource() }
        guard !searchTargets.isEmpty else { return [:] }
        var matched: [String: Song] = [:]
        var toSearch: [ScriptPlatform] = []
        for plat in searchTargets {
            if let cached = getCachedMatch(sourceId: plat.sourceId, songKey: song.stableKey) {
                matched[plat.sourceId] = cached
            } else {
                toSearch.append(plat)
            }
        }
        guard !toSearch.isEmpty else { return matched }
        let query = "\(song.title) \(song.artists.first?.name ?? "")".trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return matched }

        // 限制并发度为 3，短超时 5s 防止慢源拖垮首帧
        let batchSize = Self.maxFallbackSearchConcurrency
        var idx = 0
        while idx < toSearch.count {
            let end = min(toSearch.count, idx + batchSize)
            let slice = Array(toSearch[idx..<end])
            idx = end
            await withTaskGroup(of: (String, Song?).self) { group in
                for plat in slice {
                    group.addTask {
                        let hits: [Song] = (await Self.withOptionalTimeout(5.0) {
                            await plat.searchSongs(query, limit: 6)
                        }) ?? []
                        let best = hits
                            .map { ($0, Self.scoreCandidateMatch(reference: song, candidate: $0)) }
                            .filter { $0.1 >= 85 }
                            .max { $0.1 < $1.1 }?.0
                        return (plat.sourceId, best)
                    }
                }
                for await (sid, hit) in group {
                    if let hit = hit {
                        matched[sid] = hit
                        putCachedMatch(sourceId: sid, songKey: song.stableKey, matched: hit)
                    }
                }
            }
        }
        return matched
    }

    // MARK: - Candidate Search & Atomic Switch

    func resolveSpecificCandidate(
        _ candidate: AudioCandidate,
        pluginManager: PluginManager
    ) async -> Result<ResolvedAudioStream, Error> {
        switch candidate.kind {
        case .lxSource:
            guard let lx = pluginManager.activeLxRuntimes().first(where: { $0.id == candidate.sourceId }) else {
                return .failure(HostCryptoError.cryptoFailure("自定义音源未就绪"))
            }
            let targetSong = candidate.backingSong ?? candidate.song
            let lxPlat = PlatformBrandHelper.toLxPlatform(targetSong.provider)
            let declared = lx.getPlatforms().first { $0.platform == lxPlat }?.qualities.map { $0.lowercased() } ?? []
            let chain = AudioStreamValidator.qualityFallbackChainForLx(candidate.quality)
            var lastError = "未返回有效地址"
            for qToken in chain {
                if !declared.isEmpty && !declared.contains(qToken.lowercased()) { continue }
                do {
                    let url = try await lx.getMusicUrl(
                        lxPlatform: lxPlat,
                        quality: qToken,
                        songId: targetSong.id,
                        title: targetSong.title,
                        artist: targetSong.artistText,
                        albumName: targetSong.album?.name ?? "",
                        timeoutSec: 10
                    )
                    let headers = ["User-Agent": defaultBrowserUserAgent]
                    let probe = await NativeNetProvider.shared.probeAudioStream(
                        url: url,
                        headers: headers,
                        expectedDurationMs: max(candidate.durationMs, targetSong.durationMs),
                        timeoutSec: 3.5
                    )
                    if probe.isTrialOrIncomplete {
                        lastError = probe.reason
                        continue
                    }
                    pluginManager.markLxResolveResult(lx.id, ok: true, detail: "\(lxPlat) · \(qToken)")
                    let stream = ResolvedAudioStream(
                        url: url,
                        headers: headers,
                        sourceLabel: candidate.sourceLabel,
                        quality: qToken,
                        isLx: true,
                        format: probe.detectedFormatBadge ?? ""
                    )
                    return .success(stream)
                } catch {
                    lastError = error.localizedDescription
                }
            }
            pluginManager.markLxResolveResult(lx.id, ok: false, detail: lastError)
            return .failure(HostCryptoError.cryptoFailure(lastError))

        case .platformSong, .foreignPlatform:
            guard let plat = pluginManager.platform(for: candidate.sourceId), plat.canAudio() else {
                return .failure(HostCryptoError.cryptoFailure("该平台未启用或不支持取链"))
            }
            guard let stream = await plat.getAudioUrl(candidate.song, quality: candidate.quality) else {
                return .failure(HostCryptoError.cryptoFailure("未返回播放地址（可能需要登录或无版权）"))
            }
            let metaCheck = AudioStreamValidator.evaluateMetadata(
                url: stream.url,
                isTrialFlag: stream.isTrial,
                durationMs: stream.durationMs,
                bitrate: stream.bitrate,
                sizeBytes: stream.sizeBytes,
                expectedDurationMs: max(candidate.durationMs, candidate.song.durationMs)
            )
            var out = stream
            if metaCheck.isTrialOrIncomplete {
                out.isTrial = true
                out.sourceLabel = "\(stream.sourceLabel) · 试听"
            }
            return .success(out)
        }
    }

    /// 供弹窗构建 LX 候选（支持直连原平台与跨平台 backingSong 联动）。
    static func buildLxCandidates(
        reference: Song,
        lxRuntimes: [LxRuntime],
        desiredQuality: AudioQuality,
        activeSourceLabel: String,
        backingSong: Song? = nil
    ) -> [AudioCandidate] {
        let target = backingSong ?? reference
        let lxPlat = PlatformBrandHelper.toLxPlatform(target.provider)
        let chain = AudioStreamValidator.qualityFallbackChainForLx(desiredQuality)
        var out: [AudioCandidate] = []
        for lx in lxRuntimes {
            let decl = lx.getPlatforms().first { $0.platform == lxPlat }
            guard let decl = decl else { continue }
            let lowerQs = decl.qualities.map { $0.lowercased() }
            let bestToken = chain.first { lowerQs.isEmpty || lowerQs.contains($0.lowercased()) } ?? ""
            guard !bestToken.isEmpty else { continue }
            let labelName = lx.metadata.name.isEmpty ? "洛雪音源" : lx.metadata.name
            let displayLabel = backingSong != nil
                ? "\(labelName)（\(PlatformBrandHelper.shortName(for: target.provider))）"
                : labelName
            let active = activeSourceLabel.contains(labelName)
            out.append(AudioCandidate(
                id: "lx:\(lx.id):\(target.provider):\(target.id)",
                kind: .lxSource,
                sourceId: lx.id,
                sourceLabel: displayLabel,
                isLx: true,
                song: reference,
                quality: desiredQuality,
                matchScore: backingSong != nil ? 132 : 138,
                badgeText: "LX 音源",
                qualityHint: shortLxQualityToken(bestToken),
                durationMs: reference.durationMs,
                isCurrentPlaying: active,
                readinessTier: lx.isReady ? (active ? 3 : 2) : 0,
                backingSong: backingSong
            ))
        }
        return out
    }

    // MARK: - HarmonyOS-Parity Pure Helpers

    /// 计算候选音源就绪度层级：3=当前播放，2=已就绪（已登录/免登录/外源/LX就绪），1=未登录，0=异常/失败
    static func computeCandidateReadinessTier(
        kind: AudioCandidateKind,
        isCurrentPlaying: Bool,
        isFailed: Bool,
        isActive: Bool,
        hasAuth: Bool,
        loggedIn: Bool
    ) -> Int {
        if isFailed { return 0 }
        if isCurrentPlaying { return 3 }
        if kind == .foreignPlatform || kind == .lxSource {
            return isActive ? 2 : 0
        }
        if !isActive { return 0 }
        if !hasAuth || loggedIn { return 2 }
        return 1
    }

    static func shortQualityTag(_ quality: AudioQuality) -> String {
        switch quality {
        case .jymaster: return "母带"
        case .hires: return "Hi-Res"
        case .lossless: return "FLAC"
        case .exhigh: return "320k"
        case .higher: return "192k"
        case .standard: return "128k"
        }
    }

    static func shortLxQualityToken(_ token: String) -> String {
        let lower = token.lowercased()
        if lower == "hires" || lower == "flac24bit" { return "Hi-Res" }
        if lower == "flac" { return "FLAC" }
        return token
    }

    static func stripTitleSuffix(_ title: String) -> String {
        let norm = title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        let stripped = norm
            .replacingOccurrences(of: "\\([^)]*\\)|（[^）]*）|\\[[^\\]]*\\]", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return stripped.isEmpty ? norm : stripped
    }

    static func shouldPreservePositionOnSwitch(reference: Song, candidate: Song) -> Bool {
        let refStem = stripTitleSuffix(reference.title)
        let candStem = stripTitleSuffix(candidate.title)
        guard !refStem.isEmpty, !candStem.isEmpty, refStem == candStem else { return false }
        if reference.durationMs <= 0 || candidate.durationMs <= 0 { return true }
        return abs(reference.durationMs - candidate.durationMs) <= 15_000
    }

    /// 兼容旧调用与测试的简版匹配分（内部委派给增强版评分逻辑）。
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
        if AudioStreamValidator.isVersionMismatch(originalTitle: original.title, candidateTitle: candidate.title) {
            score -= 25
        }
        return score
    }

    /// 对齐鸿蒙版 `scoreCandidateMatch`（满分约 210，带 DJ/伴奏/翻唱/Live 版本防误配惩罚）。
    static func scoreCandidateMatch(reference: Song, candidate: Song) -> Int {
        var score = 0
        let refTitle = reference.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let candTitle = candidate.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let refStem = stripTitleSuffix(reference.title)
        let candStem = stripTitleSuffix(candidate.title)

        if !refTitle.isEmpty && refTitle == candTitle {
            score += 100
        } else if (!refStem.isEmpty && refStem == candStem)
            || (!refTitle.isEmpty && candTitle.contains(refTitle))
            || (!candTitle.isEmpty && refTitle.contains(candTitle)) {
            score += 55
        } else {
            score += 10
        }

        var exactArtist = false
        var partialArtist = false
        for r in reference.artists {
            let rn = r.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if rn.isEmpty { continue }
            for c in candidate.artists {
                let cn = c.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                if cn.isEmpty { continue }
                if rn == cn { exactArtist = true; break }
                if rn.contains(cn) || cn.contains(rn) { partialArtist = true }
            }
            if exactArtist { break }
        }
        if exactArtist { score += 60 }
        else if partialArtist { score += 30 }

        let refAlb = (reference.album?.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let candAlb = (candidate.album?.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !refAlb.isEmpty && !candAlb.isEmpty && refAlb == candAlb {
            score += 15
        }

        if reference.durationMs > 0 && candidate.durationMs > 0 {
            let diff = abs(reference.durationMs - candidate.durationMs)
            if diff <= 3_000 { score += 25 }
            else if diff <= 8_000 { score += 12 }
            else if diff > 30_000 { score -= 15 }
        }

        if AudioStreamValidator.isVersionMismatch(originalTitle: reference.title, candidateTitle: candidate.title) {
            score -= 25
        }

        if candidate.id == reference.id && candidate.provider == reference.provider {
            score += 10
        }
        return score
    }

    static func buildSmartRecommendations(
        byPlatform: [String: [AudioCandidate]],
        directCandidates: [AudioCandidate],
        platformOrder: [String],
        maxPerPlatform: Int = 4,
        tierResolver: ((AudioCandidate) -> Int)? = nil
    ) -> [AudioCandidate] {
        var seen = Set<String>()
        var combined: [AudioCandidate] = []
        var orderMap: [String: Int] = [:]
        for (idx, pid) in platformOrder.enumerated() { orderMap[pid] = idx }
        let fallbackRank = platformOrder.count + 1000

        for c in directCandidates {
            if seen.insert(c.id).inserted { combined.append(c) }
        }
        for items in byPlatform.values {
            for c in items.prefix(maxPerPlatform) {
                if seen.insert(c.id).inserted { combined.append(c) }
            }
        }

        combined.sort { a, b in
            let ta = tierResolver?(a) ?? a.readinessTier
            let tb = tierResolver?(b) ?? b.readinessTier
            if ta != tb { return ta > tb }
            if a.matchScore != b.matchScore { return a.matchScore > b.matchScore }
            let ra = orderMap[a.sourceId] ?? fallbackRank
            let rb = orderMap[b.sourceId] ?? fallbackRank
            return ra < rb
        }
        return combined
    }

    // MARK: - Helpers

    private func isBlacklisted(_ label: String, blacklist: Set<String>) -> Bool {
        blacklist.contains(label)
    }

    static func withOptionalTimeout<T: Sendable>(
        _ seconds: TimeInterval,
        operation: @escaping @Sendable () async -> T?
    ) async -> T? {
        await withTaskGroup(of: T?.self) { group in
            group.addTask {
                await operation()
            }
            group.addTask {
                try? await Task.sleep(nanoseconds: UInt64(max(0.2, seconds) * 1_000_000_000))
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }
}

private final class PreviewFallbackBox: @unchecked Sendable {
    private let lock = NSLock()
    private var value: ResolvedAudioStream?

    func setIfEmpty(_ stream: ResolvedAudioStream) {
        lock.lock()
        if value == nil { value = stream }
        lock.unlock()
    }

    func get() -> ResolvedAudioStream? {
        lock.lock()
        defer { lock.unlock() }
        return value
    }
}
