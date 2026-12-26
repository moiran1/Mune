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

    // MARK: - Resolution Pipeline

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
        var previewFallback: ResolvedAudioStream? = nil

        // 阶段 A：原所属平台官方源（短超时 + 试听/残缺校验）
        if tryOfficial, let plat = pluginManager.platform(for: song.provider), plat.canAudio(),
           !isBlacklisted(plat.displayName, blacklist: blacklistLabels) {
            if let stream = await Self.withOptionalTimeout(6.0, operation: { await plat.getAudioUrl(song, quality: quality) }) {
                let metaCheck = AudioStreamValidator.evaluateMetadata(
                    url: stream.url,
                    isTrialFlag: stream.isTrial,
                    durationMs: stream.durationMs,
                    bitrate: stream.bitrate,
                    sizeBytes: stream.sizeBytes,
                    expectedDurationMs: song.durationMs
                )
                if metaCheck.isTrialOrIncomplete {
                    if previewFallback == nil {
                        var fb = stream
                        fb.isTrial = true
                        previewFallback = fb
                    }
                } else {
                    let probe = await NativeNetProvider.shared.probeAudioStream(
                        url: stream.url,
                        headers: stream.headers,
                        expectedDurationMs: song.durationMs,
                        timeoutSec: 3.0
                    )
                    if !probe.isTrialOrIncomplete {
                        var verified = stream
                        if let badge = probe.detectedFormatBadge {
                            verified.format = badge
                        }
                        putCachedStream(songKey: song.stableKey, quality: quality, stream: verified)
                        return verified
                    } else if probe.reason.contains("过小"), previewFallback == nil {
                        var fb = stream
                        fb.isTrial = true
                        previewFallback = fb
                    }
                }
            }
        }

        // 阶段 B：并行执行「直连 LX 质量阶梯」与「3 路并发跨平台同曲搜索」
        let otherPlatforms = tryOfficial || tryLx
            ? pluginManager.activePlatforms.filter { $0.sourceId != song.provider && ($0.canSearch() || $0.isForeignSongSource()) }
            : []

        async let directLxTask: ResolvedAudioStream? = tryLx
            ? resolveViaLxLadder(
                targetSong: song,
                desiredQuality: quality,
                pluginManager: pluginManager,
                blacklistLabels: blacklistLabels,
                crossPlatform: false
            )
            : nil

        async let matchedMapTask: [String: Song] = searchCrossPlatformMatches(
            song: song,
            platforms: otherPlatforms
        )

        let directLxStream = await directLxTask
        if let hit = directLxStream {
            putCachedStream(songKey: song.stableKey, quality: quality, stream: hit)
            return hit
        }

        let matchedByProvider = await matchedMapTask

        // 按用户优先级顺序尝试其他官方平台完整源
        if tryOfficial {
            for plat in otherPlatforms where plat.canAudio() {
                if isBlacklisted(plat.displayName, blacklist: blacklistLabels) { continue }
                let targetSong: Song
                if plat.isForeignSongSource() {
                    targetSong = song
                } else if let hit = matchedByProvider[plat.sourceId] {
                    targetSong = hit
                } else {
                    continue
                }
                guard let stream = await Self.withOptionalTimeout(5.5, operation: { await plat.getAudioUrl(targetSong, quality: quality) }) else {
                    continue
                }
                let expectedDur = max(song.durationMs, targetSong.durationMs)
                let metaCheck = AudioStreamValidator.evaluateMetadata(
                    url: stream.url,
                    isTrialFlag: stream.isTrial,
                    durationMs: stream.durationMs,
                    bitrate: stream.bitrate,
                    sizeBytes: stream.sizeBytes,
                    expectedDurationMs: expectedDur
                )
                if metaCheck.isTrialOrIncomplete {
                    if previewFallback == nil {
                        var fb = stream
                        fb.isTrial = true
                        previewFallback = fb
                    }
                    continue
                }
                let probe = await NativeNetProvider.shared.probeAudioStream(
                    url: stream.url,
                    headers: stream.headers,
                    expectedDurationMs: expectedDur,
                    timeoutSec: 3.0
                )
                if !probe.isTrialOrIncomplete {
                    var verified = stream
                    if let badge = probe.detectedFormatBadge {
                        verified.format = badge
                    }
                    putCachedStream(songKey: song.stableKey, quality: quality, stream: verified)
                    return verified
                }
            }
        }

        // 阶段 C：跨平台 LX 联动（解决 Apple Music / B站 / 汽水等平台 LX 无直连 ID 的痛点）
        if tryLx && !matchedByProvider.isEmpty {
            let orderedKeys = otherPlatforms.map(\.sourceId).filter { matchedByProvider[$0] != nil }
            for sid in orderedKeys {
                guard let matchedSong = matchedByProvider[sid] else { continue }
                if let hit = await resolveViaLxLadder(
                    targetSong: matchedSong,
                    desiredQuality: quality,
                    pluginManager: pluginManager,
                    blacklistLabels: blacklistLabels,
                    crossPlatform: true,
                    expectedDurationMs: max(song.durationMs, matchedSong.durationMs)
                ) {
                    putCachedStream(songKey: song.stableKey, quality: quality, stream: hit)
                    return hit
                }
            }
        }

        // 阶段 D：仅在所有完整源均不可用时返回试听兜底（不写入 15 分钟缓存）
        if var fb = previewFallback {
            if !fb.sourceLabel.contains("试听") {
                fb.sourceLabel = "\(fb.sourceLabel) · 试听"
            }
            fb.isTrial = true
            return fb
        }
        return nil
    }

    private func resolveViaLxLadder(
        targetSong: Song,
        desiredQuality: AudioQuality,
        pluginManager: PluginManager,
        blacklistLabels: Set<String>,
        crossPlatform: Bool,
        expectedDurationMs: Int64? = nil
    ) async -> ResolvedAudioStream? {
        let lxPlat = PlatformBrandHelper.toLxPlatform(targetSong.provider)
        let chain = AudioStreamValidator.qualityFallbackChainForLx(desiredQuality)
        let runtimes = pluginManager.activeLxRuntimes().filter { $0.supportsPlatform(lxPlat) }
        guard !runtimes.isEmpty else { return nil }

        let expDur = expectedDurationMs ?? targetSong.durationMs
        for lx in runtimes {
            let baseName = lx.metadata.name.isEmpty ? "洛雪音源" : lx.metadata.name
            let sourceLabel = crossPlatform
                ? "\(baseName)（\(PlatformBrandHelper.shortName(for: targetSong.provider))）"
                : baseName
            if isBlacklisted(baseName, blacklist: blacklistLabels) || isBlacklisted(sourceLabel, blacklist: blacklistLabels) {
                continue
            }
            let declared = lx.getPlatforms().first { $0.platform == lxPlat }?.qualities.map { $0.lowercased() } ?? []
            for qToken in chain {
                if !declared.isEmpty && !declared.contains(qToken.lowercased()) {
                    continue
                }
                let urlResult: String? = await Self.withOptionalTimeout(5.5) {
                    try? await lx.getMusicUrl(
                        lxPlatform: lxPlat,
                        quality: qToken,
                        songId: targetSong.id,
                        title: targetSong.title,
                        artist: targetSong.artistText,
                        albumName: targetSong.album?.name ?? "",
                        timeoutSec: 5.5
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
                    expectedDurationMs: expDur
                )
                if metaCheck.isTrialOrIncomplete { continue }
                let headers = ["User-Agent": defaultBrowserUserAgent]
                let probe = await NativeNetProvider.shared.probeAudioStream(
                    url: url,
                    headers: headers,
                    expectedDurationMs: expDur,
                    timeoutSec: 3.0
                )
                if probe.isTrialOrIncomplete { continue }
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
            score -= 65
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
            score -= 65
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
