import Foundation
import Observation
import AVFoundation
import MediaPlayer
import UIKit

@Observable
final class PlayerProgressState {
    var positionMs: Int64 = 0
    var durationMs: Int64 = 0
    var isBuffering: Bool = false
    var bufferedFraction: Double = 0
    var lyricPositionMs: Int64 = 0
}

@Observable
final class PlayerUIState {
    var queue: [Song] = []
    var currentIndex: Int = -1
    var status: PlaybackStatus = .idle
    var playMode: PlayMode = .sequential
    var playbackSpeed: Float = 1.0
    var desiredQuality: AudioQuality = .lossless
    var sourceMode: SourceSelectionMode = .auto
    var activeSourceLabel: String = ""
    var activeFormatBadge: String = ""
    var activeIsTrial: Bool = false
    var errorMessage: String = ""
    var currentLyrics: LyricsData? = nil
    var lyricLines: [TimedLyricLine] = []
    var sleepTimerRemainingSec: Int = 0
    var commentsHot: [SongComment] = []
    var commentsLatest: [SongComment] = []
    var similarSongs: [Song] = []

    var currentSong: Song? {
        guard currentIndex >= 0 && currentIndex < queue.count else { return nil }
        return queue[currentIndex]
    }

    var isPlaying: Bool { status == .playing }
}

final class PlayerController {
    let ui = PlayerUIState()
    let progress = PlayerProgressState()

    private let prefs: AppPreferences
    private let pluginManager: PluginManager
    private let sourceSwitcher = SourceSwitcher()
    private let statsStore: ListeningStatsStore
    private let onHistory: (Song) -> Void
    private let onLog: (String, String) -> Void
    private let onToast: (String) -> Void

    private var player: AVPlayer?
    private var activeLoader: MuneResourceLoader?
    private var timeObserver: Any?
    private var itemStatusObs: NSKeyValueObservation?
    private var itemEndObserver: NSObjectProtocol?
    private var itemFailObserver: NSObjectProtocol?
    private var itemStallObserver: NSObjectProtocol?
    private var lyricTimer: Timer?
    private var sleepTimer: Timer?
    private var fadeTask: Task<Void, Never>?
    private var lyricClock = LyricClock()

    private var loadGeneration: Int = 0
    private var currentTrackBlacklist = Set<String>()
    private var sameSourceRetried = false
    private var seekInFlight = false
    private var queuedSeekMs: Int64?
    private var lastWatchdogPosMs: Int64 = 0
    private var lastWatchdogAdvanceAt = Date()
    private var itemStartedAt = Date()
    private var currentPlainStream: ResolvedAudioStream?
    private var isManualSourcePick = false
    private var wholeFileFallbackAttempted = false
    private var cdnFailoverAttempted = false
    private var backgroundCacheScheduled = false
    private var nextAudioPreloadScheduled = false
    private var trackedPlayCountSent = false
    private var accumulatedListenMs: Int64 = 0
    private var lastListenTickAt = Date()
    private var bgTaskId: UIBackgroundTaskIdentifier = .invalid
    private var remoteConfigured = false
    private var currentArtwork: MPMediaItemArtwork?

    init(
        prefs: AppPreferences,
        pluginManager: PluginManager,
        statsStore: ListeningStatsStore,
        onHistory: @escaping (Song) -> Void,
        onLog: @escaping (String, String) -> Void,
        onToast: @escaping (String) -> Void
    ) {
        self.prefs = prefs
        self.pluginManager = pluginManager
        self.statsStore = statsStore
        self.onHistory = onHistory
        self.onLog = onLog
        self.onToast = onToast

        restorePersistedState()
        configureAudioSession()
        configureRemoteCommands()
        observeAudioNotifications()
        startLyricClockLoop()
    }

    deinit {
        cleanupPlayerObservers()
        lyricTimer?.invalidate()
        sleepTimer?.invalidate()
    }

    private func restorePersistedState() {
        let st = prefs.loadPlayerState()
        ui.queue = st.queue
        ui.currentIndex = (st.currentIndex >= 0 && st.currentIndex < st.queue.count) ? st.currentIndex : -1
        ui.playMode = st.playMode
        ui.playbackSpeed = max(0.5, min(st.playbackSpeed, 2.0))
        ui.desiredQuality = st.desiredQuality
        ui.sourceMode = st.sourceMode
        progress.positionMs = max(0, st.positionMs)
        progress.durationMs = ui.currentSong?.durationMs ?? 0
    }

    func persistState() {
        let st = PersistedPlayerState(
            queue: ui.queue,
            currentIndex: ui.currentIndex,
            positionMs: progress.positionMs,
            playMode: ui.playMode,
            playbackSpeed: ui.playbackSpeed,
            volume: 1.0,
            desiredQuality: ui.desiredQuality,
            sourceMode: ui.sourceMode
        )
        prefs.savePlayerState(st)
    }

    // MARK: - Playback Controls

    func playQueue(_ songs: [Song], startIndex: Int = 0) {
        guard !songs.isEmpty else { return }
        ui.queue = songs
        let clamped = max(0, min(startIndex, songs.count - 1))
        ui.currentIndex = clamped
        currentTrackBlacklist.removeAll()
        sameSourceRetried = false
        startTrack(songs[clamped], seekToMs: 0, autoPlay: true)
    }

    func playSong(_ song: Song) {
        if let existing = ui.queue.firstIndex(where: { $0.stableKey == song.stableKey }) {
            ui.currentIndex = existing
        } else {
            ui.queue.append(song)
            ui.currentIndex = ui.queue.count - 1
        }
        currentTrackBlacklist.removeAll()
        sameSourceRetried = false
        startTrack(song, seekToMs: 0, autoPlay: true)
    }

    func enqueueNext(_ song: Song) {
        if ui.queue.isEmpty {
            playSong(song)
            return
        }
        ui.queue.removeAll { $0.stableKey == song.stableKey }
        let insertIdx = min(ui.currentIndex + 1, ui.queue.count)
        ui.queue.insert(song, at: insertIdx)
        onToast("已加入下一首播放")
        persistState()
    }

    func moveQueueItem(from source: IndexSet, to destination: Int) {
        let currentKey = ui.currentSong?.stableKey
        ui.queue.move(fromOffsets: source, toOffset: destination)
        if let key = currentKey, let newIdx = ui.queue.firstIndex(where: { $0.stableKey == key }) {
            ui.currentIndex = newIdx
        }
        persistState()
    }

    func removeQueueItem(at index: Int) {
        guard index >= 0 && index < ui.queue.count else { return }
        let removingCurrent = index == ui.currentIndex
        ui.queue.remove(at: index)
        if ui.queue.isEmpty {
            stop()
            ui.currentIndex = -1
        } else if removingCurrent {
            let nextIdx = min(index, ui.queue.count - 1)
            ui.currentIndex = nextIdx
            startTrack(ui.queue[nextIdx], seekToMs: 0, autoPlay: ui.isPlaying)
        } else if index < ui.currentIndex {
            ui.currentIndex -= 1
        }
        persistState()
    }

    func clearQueue() {
        stop()
        ui.queue = []
        ui.currentIndex = -1
        ui.currentLyrics = nil
        ui.lyricLines = []
        persistState()
    }

    func togglePlayPause() {
        guard let song = ui.currentSong else { return }
        if player == nil || ui.status == .error {
            currentTrackBlacklist.removeAll()
            sameSourceRetried = false
            startTrack(song, seekToMs: progress.positionMs, autoPlay: true)
            return
        }
        if ui.status == .playing {
            flushPartialListen(song)
            player?.pause()
            ui.status = .paused
            syncLyricClock(isPlaying: false, isBuffering: false)
            updateNowPlayingInfo()
            persistState()
        } else {
            activateAudioSession()
            player?.play()
            player?.rate = ui.playbackSpeed
            ui.status = .playing
            lastListenTickAt = Date()
            lastWatchdogAdvanceAt = Date()
            syncLyricClock(isPlaying: true, isBuffering: progress.isBuffering)
            updateNowPlayingInfo()
        }
    }

    func pauseForInterruption() {
        guard ui.status == .playing else { return }
        if let song = ui.currentSong { flushPartialListen(song) }
        player?.pause()
        ui.status = .paused
        syncLyricClock(isPlaying: false, isBuffering: false)
        updateNowPlayingInfo()
    }

    func stop() {
        if let song = ui.currentSong { flushPartialListen(song) }
        loadGeneration += 1
        cleanupPlayerObservers()
        player?.pause()
        player = nil
        activeLoader?.invalidate()
        activeLoader = nil
        ui.status = .idle
        progress.positionMs = 0
        progress.isBuffering = false
        syncLyricClock(isPlaying: false, isBuffering: false)
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    func next(userInitiated: Bool = true) {
        guard !ui.queue.isEmpty else { return }
        if !userInitiated && ui.playMode == .single, let current = ui.currentSong {
            currentTrackBlacklist.removeAll()
            sameSourceRetried = false
            startTrack(current, seekToMs: 0, autoPlay: true)
            return
        }
        let nextIdx: Int
        if ui.playMode == .shuffle && ui.queue.count > 1 {
            var candidate = Int.random(in: 0..<ui.queue.count)
            if candidate == ui.currentIndex { candidate = (candidate + 1) % ui.queue.count }
            nextIdx = candidate
        } else {
            nextIdx = (ui.currentIndex + 1) % ui.queue.count
        }
        ui.currentIndex = nextIdx
        currentTrackBlacklist.removeAll()
        sameSourceRetried = false
        startTrack(ui.queue[nextIdx], seekToMs: 0, autoPlay: true)
    }

    func previous() {
        guard !ui.queue.isEmpty else { return }
        if progress.positionMs > 4_000 {
            seek(toMs: 0)
            return
        }
        let prevIdx = (ui.currentIndex - 1 + ui.queue.count) % ui.queue.count
        ui.currentIndex = prevIdx
        currentTrackBlacklist.removeAll()
        sameSourceRetried = false
        startTrack(ui.queue[prevIdx], seekToMs: 0, autoPlay: true)
    }

    func cyclePlayMode() {
        ui.playMode = ui.playMode.next()
        persistState()
    }

    func setPlaybackSpeed(_ speed: Float) {
        let clamped = max(0.5, min(speed, 2.0))
        ui.playbackSpeed = clamped
        if ui.status == .playing {
            player?.rate = clamped
        }
        syncLyricClock(isPlaying: ui.status == .playing, isBuffering: progress.isBuffering)
        updateNowPlayingInfo()
        persistState()
    }

    func setDesiredQuality(_ quality: AudioQuality) {
        ui.desiredQuality = quality
        persistState()
        if let song = ui.currentSong {
            let pos = progress.positionMs
            startTrack(song, seekToMs: pos, autoPlay: ui.status == .playing)
        }
    }

    func setSourceMode(_ mode: SourceSelectionMode) {
        ui.sourceMode = mode
        persistState()
    }

    func seek(toMs targetMs: Int64) {
        let dur = max(progress.durationMs, ui.currentSong?.durationMs ?? 0)
        let safeMs = dur > 0 ? max(0, min(targetMs, dur)) : max(0, targetMs)
        progress.positionMs = safeMs
        syncLyricClock(isPlaying: ui.status == .playing, isBuffering: true)
        guard let player = player else { return }

        if seekInFlight {
            queuedSeekMs = safeMs
            return
        }
        performSerialSeek(player: player, targetMs: safeMs)
    }

    private func performSerialSeek(player: AVPlayer, targetMs: Int64) {
        seekInFlight = true
        let cmTime = CMTime(value: targetMs, timescale: 1000)
        player.seek(to: cmTime, toleranceBefore: CMTime(seconds: 0.5, preferredTimescale: 600), toleranceAfter: CMTime(seconds: 0.5, preferredTimescale: 600)) { [weak self] _ in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.seekInFlight = false
                if let next = self.queuedSeekMs {
                    self.queuedSeekMs = nil
                    if let curPlayer = self.player {
                        self.performSerialSeek(player: curPlayer, targetMs: next)
                    }
                } else {
                    self.syncLyricClock(isPlaying: self.ui.status == .playing, isBuffering: false)
                    self.updateNowPlayingInfo()
                }
            }
        }
    }

    // MARK: - Source Switching

    func switchToCandidate(_ candidate: AudioCandidate) async -> Bool {
        let res = await switchToCandidateDetailed(candidate)
        return res.ok
    }

    func switchToCandidateDetailed(_ candidate: AudioCandidate) async -> (ok: Bool, errorMessage: String?) {
        let result = await sourceSwitcher.resolveSpecificCandidate(candidate, pluginManager: pluginManager)
        switch result {
        case .failure(let err):
            return (false, err.localizedDescription)
        case .success(let stream):
            let currentSongRef = ui.currentSong
            let preservePos = currentSongRef.map {
                SourceSwitcher.shouldPreservePositionOnSwitch(reference: $0, candidate: candidate.song)
            } ?? false
            let targetPos = preservePos ? progress.positionMs : 0
            await MainActor.run {
                self.loadGeneration += 1
                let gen = self.loadGeneration
                self.isManualSourcePick = true
                self.wholeFileFallbackAttempted = false
                self.cdnFailoverAttempted = false
                self.ui.activeSourceLabel = stream.sourceLabel
                self.ui.activeFormatBadge = stream.format
                self.ui.activeIsTrial = stream.isTrial
                self.ui.status = .loading
                if stream.isTrial {
                    self.onToast("当前选中的音源为试听片段")
                }
                self.prepareAndPlay(stream: stream, song: currentSongRef ?? candidate.song, seekToMs: targetPos, autoPlay: true, generation: gen)
            }
            return (true, nil)
        }
    }

    func getCachedMatch(sourceId: String, songKey: String) -> Song? {
        sourceSwitcher.getCachedMatch(sourceId: sourceId, songKey: songKey)
    }

    func putCachedMatch(sourceId: String, songKey: String, matched: Song) {
        sourceSwitcher.putCachedMatch(sourceId: sourceId, songKey: songKey, matched: matched)
    }

    func invalidateStreamCache(for song: Song) {
        sourceSwitcher.invalidateStream(songKey: song.stableKey, quality: ui.desiredQuality)
    }

    // MARK: - Sleep Timer

    func startSleepTimer(minutes: Int) {
        sleepTimer?.invalidate()
        guard minutes > 0 else {
            ui.sleepTimerRemainingSec = 0
            return
        }
        ui.sleepTimerRemainingSec = minutes * 60
        sleepTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] t in
            guard let self = self else {
                t.invalidate()
                return
            }
            if self.ui.sleepTimerRemainingSec <= 1 {
                t.invalidate()
                self.sleepTimer = nil
                self.ui.sleepTimerRemainingSec = 0
                if self.ui.status == .playing { self.togglePlayPause() }
                self.onToast("定时睡眠已到达，已暂停播放")
            } else {
                self.ui.sleepTimerRemainingSec -= 1
            }
        }
    }

    // MARK: - Internal Loading & Stability

    private func startTrack(_ song: Song, seekToMs: Int64, autoPlay: Bool) {
        if let prev = ui.currentSong, prev.stableKey != song.stableKey {
            flushPartialListen(prev)
        }
        loadGeneration += 1
        let gen = loadGeneration
        trackedPlayCountSent = false
        accumulatedListenMs = 0
        lastListenTickAt = Date()
        lastWatchdogPosMs = seekToMs
        lastWatchdogAdvanceAt = Date()
        itemStartedAt = Date()
        currentPlainStream = nil
        isManualSourcePick = false
        wholeFileFallbackAttempted = false
        cdnFailoverAttempted = false
        backgroundCacheScheduled = false
        nextAudioPreloadScheduled = false
        currentArtwork = nil

        // 切歌瞬间立即释放旧 AVPlayer 与 timeObserver，彻底阻断旧曲进度回写
        fadeTask?.cancel()
        cleanupPlayerObservers()
        player?.pause()
        player = nil
        activeLoader?.invalidate()
        activeLoader = nil
        seekInFlight = false
        queuedSeekMs = nil

        ui.status = .loading
        ui.errorMessage = ""
        ui.activeSourceLabel = ""
        ui.activeFormatBadge = ""
        ui.activeIsTrial = false
        progress.positionMs = seekToMs
        progress.durationMs = song.durationMs
        progress.bufferedFraction = 0
        progress.isBuffering = true
        syncLyricClock(isPlaying: false, isBuffering: true)
        onHistory(song)
        persistState()
        updateNowPlayingInfo()
        fetchArtworkIfNeeded(for: song)

        // 先读取缓存歌词实现 0 延迟上屏，并立刻并发拉取歌词（绝不等待取链！）
        if let cachedLrc = sourceSwitcher.getCachedLyrics(songKey: song.stableKey) {
            ui.currentLyrics = cachedLrc
            ui.lyricLines = cachedLrc.lines
        } else {
            ui.currentLyrics = nil
            ui.lyricLines = []
        }
        loadLyricsAsync(for: song, generation: gen)

        beginBgTask()
        Task { [weak self] in
            guard let self = self else { return }
            // 1. 先检查离线下载文件
            if let dl = self.prefs.loadDownloads().first(where: { $0.song.stableKey == song.stableKey }),
               FileManager.default.fileExists(atPath: dl.filePath) {
                let localUrl = URL(fileURLWithPath: dl.filePath)
                await MainActor.run {
                    guard self.loadGeneration == gen else { return }
                    self.ui.activeSourceLabel = "本地下载"
                    self.playLocalFile(localUrl, song: song, seekToMs: seekToMs, autoPlay: autoPlay)
                    self.endBgTask()
                }
                self.prefetchNextTrack()
                return
            }

            // 2. 检查 LRU 缓存池
            let cacheKey = AudioCacheManager.shared.cacheKey(for: song.stableKey, quality: self.ui.desiredQuality.apiValue)
            if let cachedUrl = AudioCacheManager.shared.cachedFileUrl(forKey: cacheKey) {
                await MainActor.run {
                    guard self.loadGeneration == gen else { return }
                    self.ui.activeSourceLabel = "缓存命中"
                    self.onLog("info", "[\(song.title)] 命中本地缓存")
                    self.playLocalFile(cachedUrl, song: song, seekToMs: seekToMs, autoPlay: autoPlay)
                    self.endBgTask()
                }
                self.prefetchNextTrack()
                return
            }

            // 3. 在线解析播放链接（统一 QualityRace 并发竞速 + 健康度熔断 + 15 分钟缓存）
            let loggedIn = Set(self.prefs.loadAccounts().map(\.provider))
            guard let stream = await self.sourceSwitcher.resolveAudio(
                song: song,
                quality: self.ui.desiredQuality,
                mode: self.ui.sourceMode,
                pluginManager: self.pluginManager,
                blacklistLabels: self.currentTrackBlacklist,
                loggedInProviders: loggedIn
            ) else {
                await MainActor.run {
                    guard self.loadGeneration == gen else { return }
                    self.cleanupPlayerObservers()
                    self.player?.pause()
                    self.player = nil
                    self.ui.status = .error
                    self.ui.errorMessage = "未找到可用音源，请检查插件或洛雪音源脚本"
                    self.progress.isBuffering = false
                    self.onLog("error", "[\(song.title)] 未解析到可用音频链接")
                    self.endBgTask()
                }
                return
            }

            await MainActor.run {
                guard self.loadGeneration == gen else { return }
                self.ui.activeSourceLabel = stream.sourceLabel
                self.ui.activeFormatBadge = stream.format
                self.ui.activeIsTrial = stream.isTrial
                if stream.isTrial {
                    self.onToast("暂无完整音源，当前为试听片段，可点击右上角换源")
                }
                if stream.durationMs > 0 && song.durationMs > 0 && abs(stream.durationMs - song.durationMs) > 6_000 {
                    self.hotSwapLyricsForDuration(song: song, targetDurationMs: stream.durationMs, generation: gen)
                }
                self.prepareAndPlay(stream: stream, song: song, seekToMs: seekToMs, autoPlay: autoPlay, generation: gen)
                self.endBgTask()
            }
            self.prefetchNextTrack()
        }
    }

    private func prepareAndPlay(stream: ResolvedAudioStream, song: Song, seekToMs: Int64, autoPlay: Bool, generation gen: Int) {
        let cacheKey = AudioCacheManager.shared.cacheKey(for: song.stableKey, quality: ui.desiredQuality.apiValue)

        // 若为加密流（QMC / Qishui），下载并解密到本地缓存后播本地文件
        if let scheme = ContentDecryption.schemeOfUrl(stream.url),
           let key = ContentDecryption.extractAudioKey(stream.url) {
            let cleanUrl = ContentDecryption.stripFragmentUrl(stream.url)
            Task { [weak self] in
                guard let self = self else { return }
                do {
                    let (raw, _) = try await NativeNetProvider.shared.downloadData(url: cleanUrl, headers: stream.headers, timeoutSec: 60)
                    let decrypted = try ContentDecryption.decryptAudio(raw, scheme: scheme, key: key)
                    let localUrl = try AudioCacheManager.shared.saveCachedAudio(decrypted, forKey: cacheKey)
                    await MainActor.run {
                        guard self.loadGeneration == gen else { return }
                        self.playLocalFile(localUrl, song: song, seekToMs: seekToMs, autoPlay: autoPlay)
                    }
                } catch {
                    await MainActor.run {
                        guard self.loadGeneration == gen else { return }
                        self.handlePlaybackFailure(song: song, reason: "解密播放失败：\(error.localizedDescription)")
                    }
                }
            }
            return
        }

        guard let rawUrl = URL(string: stream.url) else {
            handlePlaybackFailure(song: song, reason: "音频链接格式无效")
            return
        }
        let url = NeteaseCDNHost.preferred(for: rawUrl)

        cleanupPlayerObservers()
        activeLoader?.invalidate()
        activeLoader = nil

        // 明文在线流直走原生 AVURLAsset（通过 AVURLAssetHTTPHeaderFieldsKey 注入请求头），秒起播且兼容全部 CDN 与 Range 拖动
        var reqHeaders = stream.headers
        if !reqHeaders.keys.contains(where: { $0.lowercased() == "user-agent" }) {
            reqHeaders["User-Agent"] = defaultBrowserUserAgent
        }
        let asset = AVURLAsset(url: url, options: ["AVURLAssetHTTPHeaderFieldsKey": reqHeaders])
        let item = AVPlayerItem(asset: asset)
        // 预缓冲 12 秒，兼顾秒起播与弱网防卡顿
        item.preferredForwardBufferDuration = 12
        var resolvedStream = stream
        resolvedStream.url = url.absoluteString
        self.currentPlainStream = resolvedStream
        self.backgroundCacheScheduled = false

        attachAndPlayItem(item, song: song, seekToMs: seekToMs, autoPlay: autoPlay)
    }

    private func playLocalFile(_ fileUrl: URL, song: Song, seekToMs: Int64, autoPlay: Bool) {
        cleanupPlayerObservers()
        activeLoader?.invalidate()
        activeLoader = nil
        currentPlainStream = nil
        backgroundCacheScheduled = true
        let item = AVPlayerItem(url: fileUrl)
        attachAndPlayItem(item, song: song, seekToMs: seekToMs, autoPlay: autoPlay)
    }

    private func attachAndPlayItem(_ item: AVPlayerItem, song: Song, seekToMs: Int64, autoPlay: Bool) {
        activateAudioSession()
        let p = AVPlayer(playerItem: item)
        p.automaticallyWaitsToMinimizeStalling = true
        self.player = p
        self.seekInFlight = false
        self.queuedSeekMs = nil
        self.itemStartedAt = Date()
        self.lastWatchdogAdvanceAt = Date()
        self.lastWatchdogPosMs = seekToMs

        itemStatusObs = item.observe(\.status, options: [.new]) { [weak self] observed, _ in
            DispatchQueue.main.async {
                guard let self = self, self.player?.currentItem === observed else { return }
                switch observed.status {
                case .readyToPlay:
                    let durSec = CMTimeGetSeconds(observed.duration)
                    var actualDurMs: Int64 = 0
                    if durSec.isFinite && durSec > 0 {
                        actualDurMs = Int64(durSec * 1000)
                        self.progress.durationMs = actualDurMs
                    }
                    // 标记当前网易云 CDN 可用
                    if let urlAsset = observed.asset as? AVURLAsset {
                        NeteaseCDNHost.markReachable(urlAsset.url)
                    }
                    // 运行时试听片段二次拦截：若服务端隐瞒返回 30s/45s 试听，自动拉黑并切换完整源
                    if !self.isManualSourcePick,
                       self.currentPlainStream?.isTrial != true,
                       AudioStreamValidator.evaluateActualDuration(actualDurationMs: actualDurMs, expectedDurationMs: song.durationMs) {
                        self.onLog("warn", "[\(song.title)] 运行时检测到试听片段（\(actualDurMs / 1000)s/\(song.durationMs / 1000)s），切换完整源")
                        self.onToast("检测到试听片段，正在切换完整音源…")
                        if !self.ui.activeSourceLabel.isEmpty {
                            self.currentTrackBlacklist.insert(self.ui.activeSourceLabel)
                        }
                        self.sourceSwitcher.invalidateStream(songKey: song.stableKey, quality: self.ui.desiredQuality)
                        self.startTrack(song, seekToMs: 0, autoPlay: true)
                        return
                    }
                    self.progress.isBuffering = false
                    if autoPlay && self.ui.status == .loading {
                        self.player?.play()
                        self.player?.rate = self.ui.playbackSpeed
                        self.ui.status = .playing
                        self.lastWatchdogAdvanceAt = Date()
                        self.syncLyricClock(isPlaying: true, isBuffering: false)
                    }
                    self.updateNowPlayingInfo()
                case .failed:
                    let err = observed.error
                    // 1. 网易云 CDN 孪生域名容灾（m7 <-> m7c / m801 <-> m801c）
                    if !self.cdnFailoverAttempted,
                       let err = err,
                       let urlAsset = observed.asset as? AVURLAsset,
                       let twin = NeteaseCDNHost.failover(from: urlAsset.url, after: err),
                       let stream = self.currentPlainStream {
                        self.cdnFailoverAttempted = true
                        var switched = stream
                        switched.url = twin.absoluteString
                        self.onLog("warn", "[\(song.title)] CDN 不可达，尝试孪生域名：\(twin.host ?? "")")
                        self.prepareAndPlay(stream: switched, song: song, seekToMs: seekToMs, autoPlay: autoPlay, generation: self.loadGeneration)
                        return
                    }
                    // 2. 流式解析失败时整文件下载到本地兜底（移植自 iOS 原版 Coda playsAsWholeFile）
                    if !self.wholeFileFallbackAttempted,
                       self.isWholeFileFallbackEligible(err),
                       let stream = self.currentPlainStream {
                        self.wholeFileFallbackAttempted = true
                        let gen = self.loadGeneration
                        self.onLog("warn", "[\(song.title)] 流式解析异常，尝试整文件缓存播放")
                        let cacheKey = AudioCacheManager.shared.cacheKey(for: song.stableKey, quality: self.ui.desiredQuality.apiValue)
                        Task { [weak self] in
                            guard let self = self else { return }
                            do {
                                let (data, http) = try await NativeNetProvider.shared.downloadData(url: stream.url, headers: stream.headers, timeoutSec: 60)
                                if let code = http?.statusCode, !(200...299).contains(code) {
                                    throw HostCryptoError.cryptoFailure("HTTP \(code)")
                                }
                                guard data.count > 32_768 else {
                                    throw HostCryptoError.cryptoFailure("音频文件过小")
                                }
                                let localUrl = try AudioCacheManager.shared.saveCachedAudio(data, forKey: cacheKey)
                                await MainActor.run {
                                    guard self.loadGeneration == gen else { return }
                                    self.playLocalFile(localUrl, song: song, seekToMs: seekToMs, autoPlay: autoPlay)
                                }
                            } catch {
                                await MainActor.run {
                                    guard self.loadGeneration == gen else { return }
                                    self.handlePlaybackFailure(song: song, reason: err?.localizedDescription ?? error.localizedDescription)
                                }
                            }
                        }
                        return
                    }
                    let msg = err?.localizedDescription ?? "音频加载失败"
                    self.handlePlaybackFailure(song: song, reason: msg)
                default:
                    break
                }
            }
        }

        itemEndObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
            self?.next(userInitiated: false)
        }
        itemFailObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemFailedToPlayToEndTime, object: item, queue: .main) { [weak self] note in
            let err = (note.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error)?.localizedDescription ?? "播放中断"
            self?.handlePlaybackFailure(song: song, reason: err)
        }
        itemStallObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemPlaybackStalled, object: item, queue: .main) { [weak self] _ in
            guard let self = self else { return }
            self.progress.isBuffering = true
            let gen = self.loadGeneration
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
                guard let self = self, self.loadGeneration == gen, self.ui.status == .playing else { return }
                self.player?.play()
                self.player?.rate = self.ui.playbackSpeed
            }
        }

        timeObserver = p.addPeriodicTimeObserver(forInterval: CMTime(value: 250, timescale: 1000), queue: .main) { [weak self] time in
            guard let self = self, let curPlayer = self.player, let curItem = curPlayer.currentItem else { return }
            let sec = CMTimeGetSeconds(time)
            if sec.isFinite && sec >= 0 {
                let posMs = Int64(sec * 1000)
                if !self.seekInFlight {
                    self.progress.positionMs = posMs
                }
                let durSec = CMTimeGetSeconds(curItem.duration)
                if durSec.isFinite && durSec > 0 {
                    self.progress.durationMs = Int64(durSec * 1000)
                }
                let buffering = curPlayer.timeControlStatus == .waitingToPlayAtSpecifiedRate
                self.progress.isBuffering = buffering
                if curPlayer.timeControlStatus == .playing && (self.ui.status == .loading || self.ui.status == .playing) {
                    self.ui.status = .playing
                }
                if let range = curItem.loadedTimeRanges.first?.timeRangeValue, self.progress.durationMs > 0 {
                    let loadedSec = CMTimeGetSeconds(CMTimeRangeGetEnd(range))
                    if loadedSec.isFinite {
                        self.progress.bufferedFraction = min(1.0, max(0, loadedSec * 1000.0 / Double(self.progress.durationMs)))
                    }
                }

                // 边播边缓存：起播稳定 >= 2.5s 后后台静默落盘并刷新缓存统计
                if self.prefs.streamCacheEnabled && !self.backgroundCacheScheduled && posMs >= 2_500,
                   let stream = self.currentPlainStream {
                    self.backgroundCacheScheduled = true
                    self.scheduleBackgroundCache(song: song, stream: stream)
                }

                // 真·下一首音频本体后台静默预缓存：稳定播放满 5s 后触发
                if self.prefs.preloadNextAudio && !self.nextAudioPreloadScheduled && posMs >= 5_000 {
                    self.nextAudioPreloadScheduled = true
                    self.scheduleNextTrackAudioPreload()
                }

                // 统计累计播放时长
                let now = Date()
                if self.ui.status == .playing && !buffering {
                    let delta = Int64(now.timeIntervalSince(self.lastListenTickAt) * 1000)
                    if delta > 0 && delta < 3000 {
                        self.accumulatedListenMs += delta
                    }
                    if !self.trackedPlayCountSent && self.accumulatedListenMs >= 10_000 {
                        self.trackedPlayCountSent = true
                        self.statsStore.recordListen(song: song, durationMs: 0, countAsPlay: true)
                    }
                }
                self.lastListenTickAt = now

                // 看门狗：首帧加载宽容 20s，播放期停滞 14s，且先确认确实未在播放
                if abs(posMs - self.lastWatchdogPosMs) >= 100 {
                    self.lastWatchdogPosMs = posMs
                    self.lastWatchdogAdvanceAt = now
                } else if self.ui.status == .playing && !self.seekInFlight && curPlayer.timeControlStatus != .playing {
                    let stalledSec = now.timeIntervalSince(self.lastWatchdogAdvanceAt)
                    let ageSec = now.timeIntervalSince(self.itemStartedAt)
                    let threshold = ageSec < 5 ? 20.0 : (buffering ? 14.0 : 16.0)
                    if stalledSec >= threshold {
                        self.onLog("warn", "[\(song.title)] 看门狗触发（停滞 \(Int(stalledSec))s），尝试恢复播放")
                        self.lastWatchdogAdvanceAt = now
                        self.handlePlaybackFailure(song: song, reason: "播放缓冲超时")
                    }
                }

                self.syncLyricClock(isPlaying: self.ui.status == .playing, isBuffering: buffering)
            }
        }

        if seekToMs > 0 {
            performSerialSeek(player: p, targetMs: seekToMs)
        }
        if autoPlay {
            let fadeSec = prefs.crossfadeDurationSec
            if fadeSec > 0.2 {
                p.volume = 0.0
                p.play()
                p.rate = ui.playbackSpeed
                ui.status = .loading
                fadeTask?.cancel()
                fadeTask = Task { @MainActor [weak self, weak p] in
                    let steps = 16
                    let stepNs = UInt64((fadeSec / Double(steps)) * 1_000_000_000)
                    for i in 1...steps {
                        try? await Task.sleep(nanoseconds: stepNs)
                        guard !Task.isCancelled, let p = p, self?.player === p else { return }
                        p.volume = Float(i) / Float(steps)
                    }
                    p?.volume = 1.0
                }
            } else {
                p.volume = 1.0
                p.play()
                p.rate = ui.playbackSpeed
                ui.status = .loading
            }
        } else {
            ui.status = .paused
        }
        PiPLyricController.shared.syncState(
            title: song.title,
            artist: song.artistText,
            lines: ui.lyricLines,
            positionMs: progress.lyricPositionMs,
            durationMs: max(progress.durationMs, song.durationMs),
            isPlaying: ui.isPlaying,
            showTranslation: prefs.showLyricTranslation
        )
        updateNowPlayingInfo()
    }

    private func scheduleBackgroundCache(song: Song, stream: ResolvedAudioStream) {
        let key = AudioCacheManager.shared.cacheKey(for: song.stableKey, quality: ui.desiredQuality.apiValue)
        guard AudioCacheManager.shared.cachedFileUrl(forKey: key) == nil else { return }
        guard AudioCacheManager.shared.beginPrefetch(key: key) else { return }
        let cleanUrl = ContentDecryption.stripFragmentUrl(stream.url)
        Task.detached(priority: .utility) { [weak self] in
            defer { AudioCacheManager.shared.endPrefetch(key: key) }
            do {
                let (data, http) = try await NativeNetProvider.shared.downloadData(url: cleanUrl, headers: stream.headers, timeoutSec: 90)
                if let code = http?.statusCode, !(200...299).contains(code) { return }
                guard data.count > 32_768 && data.count <= 120 * 1024 * 1024 else { return }
                _ = try AudioCacheManager.shared.saveCachedAudio(data, forKey: key)
                self?.onLog("info", "[\(song.title)] 已静默缓存（\(TimeFormatHelper.formatBytes(Int64(data.count)))）")
            } catch {
                self?.onLog("warn", "[\(song.title)] 静默缓存跳过：\(error.localizedDescription)")
            }
        }
    }

    private func handlePlaybackFailure(song: Song, reason: String) {
        onLog("warn", "[\(song.title)] 播放异常（音源：\(ui.activeSourceLabel)）：\(reason)")
        if progress.positionMs >= 3000 && !sameSourceRetried {
            sameSourceRetried = true
            startTrack(song, seekToMs: progress.positionMs, autoPlay: true)
            return
        }
        if !ui.activeSourceLabel.isEmpty {
            currentTrackBlacklist.insert(ui.activeSourceLabel)
            sourceSwitcher.invalidateStream(songKey: song.stableKey, quality: ui.desiredQuality)
        }
        if currentTrackBlacklist.count <= 4 {
            onToast("当前音源不可用，正在自动切换备用源…")
            startTrack(song, seekToMs: progress.positionMs, autoPlay: true)
        } else {
            cleanupPlayerObservers()
            player?.pause()
            player = nil
            ui.status = .error
            ui.errorMessage = reason
            progress.isBuffering = false
        }
    }

    private func loadLyricsAsync(for song: Song, generation gen: Int) {
        // 先并发尝试拉取社区精校 AMLL TTML 逐字歌词，若命中且含逐字时间轴则自动升级
        Task { [weak self] in
            guard let self = self else { return }
            if let amll = await AMLLLyricsClient.fetchLyrics(for: song), !amll.lines.isEmpty {
                let hasWords = amll.lines.contains { !$0.words.isEmpty }
                await MainActor.run {
                    guard self.loadGeneration == gen else { return }
                    let currentHasWords = self.ui.lyricLines.contains { !$0.words.isEmpty }
                    if self.ui.lyricLines.isEmpty || (hasWords && !currentHasWords) {
                        self.sourceSwitcher.putCachedLyrics(songKey: song.stableKey, lyrics: amll)
                        self.ui.currentLyrics = amll
                        self.ui.lyricLines = amll.lines
                    }
                }
            }
        }

        Task { [weak self] in
            guard let self = self else { return }
            if let plat = self.pluginManager.platform(for: song.provider),
               let lrc = await plat.getLyrics(song), !lrc.lines.isEmpty {
                await MainActor.run {
                    guard self.loadGeneration == gen else { return }
                    let currentHasTTMLWords = (self.ui.currentLyrics?.ttml.isEmpty == false) && self.ui.lyricLines.contains { !$0.words.isEmpty }
                    if !currentHasTTMLWords {
                        self.sourceSwitcher.putCachedLyrics(songKey: song.stableKey, lyrics: lrc)
                        self.ui.currentLyrics = lrc
                        self.ui.lyricLines = lrc.lines
                    }
                }
                return
            }
            // 并发向其余支持搜索的平台竞速拉取歌词（谁先命中用谁）
            let candidates = self.pluginManager.activePlatforms.filter { $0.sourceId != song.provider && $0.canSearch() }
            guard !candidates.isEmpty else { return }
            let query = "\(song.title) \(song.artists.first?.name ?? "")"
            let found: LyricsData? = await withTaskGroup(of: LyricsData?.self) { group in
                for plat in candidates {
                    group.addTask {
                        let hits = await plat.searchSongs(query, limit: 5)
                        let ranked = hits
                            .map { ($0, SourceSwitcher.scoreCandidateMatch(reference: song, candidate: $0)) }
                            .filter { $0.1 >= 85 }
                            .max { $0.1 < $1.1 }?.0
                        guard let best = ranked,
                              let lrc = await plat.getLyrics(best),
                              !lrc.lines.isEmpty else {
                            return nil
                        }
                        return lrc
                    }
                }
                for await result in group {
                    if let hit = result {
                        group.cancelAll()
                        return hit
                    }
                }
                return nil
            }
            if let lrc = found {
                self.sourceSwitcher.putCachedLyrics(songKey: song.stableKey, lyrics: lrc)
                await MainActor.run {
                    guard self.loadGeneration == gen else { return }
                    self.ui.currentLyrics = lrc
                    self.ui.lyricLines = lrc.lines
                }
            }
        }
    }

    /// 实际解析出的跨平台音频与原歌曲时长差异 > 6s 时，静默重拉匹配该时长的歌词并热替换。
    private func hotSwapLyricsForDuration(song: Song, targetDurationMs: Int64, generation gen: Int) {
        let refSong: Song = {
            var s = song
            s.durationMs = targetDurationMs
            return s
        }()
        let candidates = pluginManager.activePlatforms.filter { $0.canSearch() }
        guard !candidates.isEmpty else { return }
        let query = "\(song.title) \(song.artists.first?.name ?? "")"
        Task { [weak self] in
            guard let self = self else { return }
            let found: LyricsData? = await withTaskGroup(of: LyricsData?.self) { group in
                for plat in candidates {
                    group.addTask {
                        let hits = await plat.searchSongs(query, limit: 5)
                        guard let best = hits
                            .map({ ($0, SourceSwitcher.scoreCandidateMatch(reference: refSong, candidate: $0)) })
                            .filter({ $0.1 >= 95 && ($0.0.durationMs > 0 && abs($0.0.durationMs - targetDurationMs) <= 4_000) })
                            .max(by: { $0.1 < $1.1 })?.0,
                              let lrc = await plat.getLyrics(best),
                              !lrc.lines.isEmpty else {
                            return nil
                        }
                        return lrc
                    }
                }
                for await result in group {
                    if let hit = result {
                        group.cancelAll()
                        return hit
                    }
                }
                return nil
            }
            if let lrc = found {
                await MainActor.run {
                    guard self.loadGeneration == gen else { return }
                    self.sourceSwitcher.putCachedLyrics(songKey: song.stableKey, lyrics: lrc)
                    self.ui.currentLyrics = lrc
                    self.ui.lyricLines = lrc.lines
                }
            }
        }
    }

    func loadExtrasForCurrent() {
        guard let song = ui.currentSong else { return }
        Task { [weak self] in
            guard let self = self, let plat = self.pluginManager.platform(for: song.provider) else { return }
            async let commentsTask = plat.getComments(song)
            async let similarTask = plat.getSimilarSongs(song)
            let (hot, latest) = await commentsTask
            let sim = await similarTask
            await MainActor.run {
                if self.ui.currentSong?.stableKey == song.stableKey {
                    self.ui.commentsHot = hot
                    self.ui.commentsLatest = latest
                    self.ui.similarSongs = sim
                }
            }
        }
    }

    /// 跨平台切换评论来源（先复用 10 分钟同曲匹配缓存，未命中则短超时搜索）。
    func loadComments(for song: Song, onProvider providerId: String) async -> ([SongComment], [SongComment]) {
        guard let plat = pluginManager.platform(for: providerId),
              plat.hasMember("coda.comments@1", "getComments") else {
            return ([], [])
        }
        let target: Song
        if song.provider == providerId {
            target = song
        } else if let cached = sourceSwitcher.getCachedMatch(sourceId: providerId, songKey: song.stableKey) {
            target = cached
        } else if plat.canSearch() {
            let query = "\(song.title) \(song.artists.first?.name ?? "")".trimmingCharacters(in: .whitespaces)
            let hits = await plat.searchSongs(query, limit: 5)
            guard let best = hits.max(by: { SourceSwitcher.scoreCandidateMatch(reference: song, candidate: $0) < SourceSwitcher.scoreCandidateMatch(reference: song, candidate: $1) }),
                  SourceSwitcher.scoreCandidateMatch(reference: song, candidate: best) >= 75 else {
                return ([], [])
            }
            sourceSwitcher.putCachedMatch(sourceId: providerId, songKey: song.stableKey, matched: best)
            target = best
        } else {
            return ([], [])
        }
        return await plat.getComments(target)
    }

    func availableCommentProviders() -> [ScriptPlatform] {
        pluginManager.activePlatforms.filter { $0.hasMember("coda.comments@1", "getComments") }
    }

    private func prefetchNextTrack() {
        guard ui.queue.count > 1, ui.playMode != .single else { return }
        let nextIdx = (ui.currentIndex + 1) % ui.queue.count
        let nextSong = ui.queue[nextIdx]
        let loggedIn = Set(prefs.loadAccounts().map(\.provider))
        Task { [weak self] in
            guard let self = self else { return }
            // 并行预热下一首 URL、歌词与封面图
            async let urlTask: ResolvedAudioStream? = self.sourceSwitcher.resolveAudio(
                song: nextSong,
                quality: self.ui.desiredQuality,
                mode: self.ui.sourceMode,
                pluginManager: self.pluginManager,
                loggedInProviders: loggedIn
            )
            async let coverTask: Void = {
                if let rawCover = nextSong.coverUrl, !rawCover.isEmpty {
                    _ = await MuneImageCache.shared.image(for: rawCover, targetPixelSize: 500)
                }
            }()
            if self.sourceSwitcher.getCachedLyrics(songKey: nextSong.stableKey) == nil,
               let plat = self.pluginManager.platform(for: nextSong.provider),
               let lrc = await plat.getLyrics(nextSong), !lrc.lines.isEmpty {
                self.sourceSwitcher.putCachedLyrics(songKey: nextSong.stableKey, lyrics: lrc)
            }
            _ = await urlTask
            await coverTask
        }
    }

    private func scheduleNextTrackAudioPreload() {
        guard ui.queue.count > 1, ui.playMode != .single else { return }
        let nextIdx = (ui.currentIndex + 1) % ui.queue.count
        let nextSong = ui.queue[nextIdx]
        if prefs.loadDownloads().contains(where: { $0.song.stableKey == nextSong.stableKey && FileManager.default.fileExists(atPath: $0.filePath) }) {
            return
        }
        let quality = ui.desiredQuality
        let mode = ui.sourceMode
        let cacheKey = AudioCacheManager.shared.cacheKey(for: nextSong.stableKey, quality: quality.apiValue)
        guard AudioCacheManager.shared.cachedFileUrl(forKey: cacheKey) == nil else { return }
        let loggedIn = Set(prefs.loadAccounts().map(\.provider))
        let gen = loadGeneration

        Task.detached(priority: .utility) { [weak self] in
            guard let self = self else { return }
            guard let stream = await self.sourceSwitcher.resolveAudio(
                song: nextSong,
                quality: quality,
                mode: mode,
                pluginManager: self.pluginManager,
                loggedInProviders: loggedIn
            ), !stream.isTrial else { return }
            guard self.loadGeneration == gen else { return }
            guard AudioCacheManager.shared.cachedFileUrl(forKey: cacheKey) == nil else { return }
            guard AudioCacheManager.shared.beginPrefetch(key: cacheKey) else { return }
            defer { AudioCacheManager.shared.endPrefetch(key: cacheKey) }

            do {
                if let scheme = ContentDecryption.schemeOfUrl(stream.url),
                   let decKey = ContentDecryption.extractAudioKey(stream.url) {
                    let cleanUrl = ContentDecryption.stripFragmentUrl(stream.url)
                    let (raw, http) = try await NativeNetProvider.shared.downloadData(url: cleanUrl, headers: stream.headers, timeoutSec: 60)
                    if let code = http?.statusCode, !(200...299).contains(code) { return }
                    guard raw.count > 32_768 && raw.count <= 60 * 1024 * 1024 else { return }
                    let decrypted = try ContentDecryption.decryptAudio(raw, scheme: scheme, key: decKey)
                    _ = try AudioCacheManager.shared.saveCachedAudio(decrypted, forKey: cacheKey)
                } else {
                    let cleanUrl = ContentDecryption.stripFragmentUrl(stream.url)
                    let (data, http) = try await NativeNetProvider.shared.downloadData(url: cleanUrl, headers: stream.headers, timeoutSec: 60)
                    if let code = http?.statusCode, !(200...299).contains(code) { return }
                    guard data.count > 32_768 && data.count <= 60 * 1024 * 1024 else { return }
                    _ = try AudioCacheManager.shared.saveCachedAudio(data, forKey: cacheKey)
                }
                self.onLog("info", "[\(nextSong.title)] 已完成下一首后台预加载")
            } catch {
                self.onLog("warn", "[\(nextSong.title)] 下一首预加载跳过：\(error.localizedDescription)")
            }
        }
    }

    private func flushPartialListen(_ song: Song) {
        if accumulatedListenMs >= 2000 {
            statsStore.recordListen(song: song, durationMs: accumulatedListenMs, countAsPlay: false)
        }
        accumulatedListenMs = 0
    }

    // MARK: - Lyric 33ms Interpolation Timer

    private func startLyricClockLoop() {
        lyricTimer = Timer.scheduledTimer(withTimeInterval: 0.033, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            guard self.ui.status == .playing || self.progress.isBuffering else { return }
            let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
            let off = self.prefs.lyricOffsetMs(for: self.ui.currentSong?.stableKey)
            let interp = self.lyricClock.interpolatedPositionMs(nowMs: nowMs, offsetMs: off)
            if abs(self.progress.lyricPositionMs - interp) >= 16 {
                self.progress.lyricPositionMs = interp
            }
        }
    }

    private func syncLyricClock(isPlaying: Bool, isBuffering: Bool) {
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        lyricClock.sync(
            positionMs: progress.positionMs,
            isPlaying: isPlaying,
            isBuffering: isBuffering,
            speed: ui.playbackSpeed,
            nowMs: nowMs
        )
        progress.lyricPositionMs = lyricClock.interpolatedPositionMs(nowMs: nowMs, offsetMs: prefs.lyricOffsetMs(for: ui.currentSong?.stableKey))
    }

    // MARK: - AudioSession & Remote Controls

    private func configureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [])
    }

    private func activateAudioSession() {
        try? AVAudioSession.sharedInstance().setActive(true)
    }

    private func observeAudioNotifications() {
        NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
            if type == .began {
                self?.pauseForInterruption()
            } else if let optRaw = note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt,
                      AVAudioSession.InterruptionOptions(rawValue: optRaw).contains(.shouldResume) {
                self?.togglePlayPause()
            }
        }
        NotificationCenter.default.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] note in
            guard let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
                  AVAudioSession.RouteChangeReason(rawValue: raw) == .oldDeviceUnavailable else { return }
            self?.pauseForInterruption()
        }
    }

    private func configureRemoteCommands() {
        guard !remoteConfigured else { return }
        remoteConfigured = true
        let cc = MPRemoteCommandCenter.shared()
        cc.playCommand.addTarget { [weak self] _ in
            guard let self = self else { return .commandFailed }
            if self.ui.status != .playing { self.togglePlayPause() }
            return .success
        }
        cc.pauseCommand.addTarget { [weak self] _ in
            guard let self = self else { return .commandFailed }
            if self.ui.status == .playing { self.togglePlayPause() }
            return .success
        }
        cc.togglePlayPauseCommand.addTarget { [weak self] _ in
            self?.togglePlayPause()
            return .success
        }
        cc.nextTrackCommand.addTarget { [weak self] _ in
            self?.next(userInitiated: true)
            return .success
        }
        cc.previousTrackCommand.addTarget { [weak self] _ in
            self?.previous()
            return .success
        }
        cc.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let self = self, let e = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            self.seek(toMs: Int64(e.positionTime * 1000))
            return .success
        }
    }

    private func updateNowPlayingInfo() {
        guard let song = ui.currentSong else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: song.title,
            MPMediaItemPropertyArtist: song.artistText,
            MPMediaItemPropertyAlbumTitle: song.album?.name ?? "",
            MPNowPlayingInfoPropertyElapsedPlaybackTime: Double(progress.positionMs) / 1000.0,
            MPMediaItemPropertyPlaybackDuration: Double(max(progress.durationMs, song.durationMs)) / 1000.0,
            MPNowPlayingInfoPropertyPlaybackRate: ui.status == .playing ? Double(ui.playbackSpeed) : 0.0
        ]
        if let art = currentArtwork {
            info[MPMediaItemPropertyArtwork] = art
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func fetchArtworkIfNeeded(for song: Song) {
        guard let coverStr = song.coverUrl, !coverStr.isEmpty else { return }
        let key = song.stableKey
        Task { [weak self] in
            guard let image = await MuneImageCache.shared.image(for: coverStr, targetPixelSize: 600) else { return }
            let artwork = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
            await MainActor.run {
                guard self?.ui.currentSong?.stableKey == key else { return }
                self?.currentArtwork = artwork
                self?.updateNowPlayingInfo()
            }
        }
    }

    private func isWholeFileFallbackEligible(_ error: Error?) -> Bool {
        guard let err = error as NSError? else { return false }
        if err.domain == NSURLErrorDomain { return false }
        // AVFoundation 媒体解析 / 格式容器错误适合整文件下载后播放
        return err.domain == AVFoundationErrorDomain || err.domain == "CoreMediaErrorDomain"
    }

    private func cleanupPlayerObservers() {
        itemStatusObs?.invalidate()
        itemStatusObs = nil
        if let obs = timeObserver, let p = player {
            p.removeTimeObserver(obs)
        }
        timeObserver = nil
        if let end = itemEndObserver { NotificationCenter.default.removeObserver(end) }
        if let fail = itemFailObserver { NotificationCenter.default.removeObserver(fail) }
        if let stall = itemStallObserver { NotificationCenter.default.removeObserver(stall) }
        itemEndObserver = nil
        itemFailObserver = nil
        itemStallObserver = nil
    }

    private func beginBgTask() {
        endBgTask()
        bgTaskId = UIApplication.shared.beginBackgroundTask(withName: "MuneAudioResolve") { [weak self] in
            self?.endBgTask()
        }
    }

    private func endBgTask() {
        if bgTaskId != .invalid {
            UIApplication.shared.endBackgroundTask(bgTaskId)
            bgTaskId = .invalid
        }
    }
}
