import Foundation
import SwiftUI

@Observable
final class AppRuntime {
    static let shared = AppRuntime()

    let prefs: AppPreferences
    let statsStore: ListeningStatsStore
    private(set) var pluginManager: PluginManager!
    private(set) var player: PlayerController!

    // 全局响应式 UI 状态
    var themeId: AppThemeId
    var followSystemScheme: Bool
    var animationsEnabled: Bool
    var navLayoutMode: NavLayoutMode
    var navTabOrder: [NavTabId]
    var activeTab: NavTabId = .home
    var detailStack: [DetailRouteTarget] = []
    var showNowPlaying: Bool = false

    // 弹窗状态
    var toastMessage: String? = nil
    var webSessionRequest: WebSessionRequest? = nil
    var loginTargetProvider: String? = nil
    var showTasteSettings: Bool = false
    var showDislikedSheet: Bool = false
    var playlistPickerSong: Song? = nil
    var actionSheetSong: Song? = nil
    var cacheSizeBytes: Int64 = 0
    var cacheTrackCount: Int = 0

    // 业务集合
    var accounts: [AccountRecord] = []
    var likedSongs: [Song] = []
    var localPlaylists: [LocalPlaylist] = []
    var playHistory: [PlayHistoryEntry] = []
    var downloads: [DownloadedTrackRecord] = []
    var dislikedSongs: [DislikedSongEntry] = []
    var tasteConfig: TastePreferenceConfig = TastePreferenceConfig()
    var tasteRevision: Int = 0
    var searchHistory: [String] = []
    var priorityOrder: [String] = []
    var logs: [DiagnosticLogEntry] = []

    // 播放设置镜像
    var streamCacheEnabled: Bool
    var preloadNextAudio: Bool
    var cacheLimitMb: Int
    var lyricOffsetMs: Int64
    var showLyricTranslation: Bool
    var showLyricRomanization: Bool
    var vinylMode: Bool
    var crossfadeDurationSec: Double

    private var bootStarted = false
    private var toastTask: Task<Void, Never>?

    init() {
        let p = AppPreferences()
        self.prefs = p
        self.statsStore = ListeningStatsStore(prefs: p)
        self.themeId = p.themeId
        self.followSystemScheme = p.followSystemScheme
        self.animationsEnabled = p.animationsEnabled
        self.navLayoutMode = p.navLayoutMode
        self.navTabOrder = p.navTabOrder
        self.streamCacheEnabled = p.streamCacheEnabled
        self.preloadNextAudio = p.preloadNextAudio
        self.cacheLimitMb = p.cacheLimitMb
        self.lyricOffsetMs = p.lyricOffsetMs
        self.showLyricTranslation = p.showLyricTranslation
        self.showLyricRomanization = p.showLyricRomanization
        self.vinylMode = p.vinylMode
        self.crossfadeDurationSec = p.crossfadeDurationSec

        self.accounts = p.loadAccounts()
        self.likedSongs = p.loadLikedSongs()
        self.localPlaylists = p.loadLocalPlaylists()
        self.playHistory = p.loadHistory()
        self.downloads = p.loadDownloads()
        self.dislikedSongs = p.loadDisliked()
        self.tasteConfig = p.loadTasteConfig()
        self.searchHistory = p.searchHistory
        self.priorityOrder = p.priorityOrder
        self.logs = p.loadLogs()

        AudioCacheManager.shared.setLimitMb(p.cacheLimitMb)
        AudioCacheManager.shared.onCacheChanged = { [weak self] in
            self?.refreshCacheStats()
        }
        self.cacheSizeBytes = AudioCacheManager.shared.totalCacheBytes()
        self.cacheTrackCount = AudioCacheManager.shared.cachedFileCount()

        self.pluginManager = PluginManager(
            prefs: p,
            onLog: { [weak self] scope, level, msg in
                self?.appendLog(scope: scope, level: level, message: msg)
            },
            onToast: { [weak self] msg in
                self?.showToast(msg)
            },
            onOpenWebSession: { [weak self] req in
                DispatchQueue.main.async {
                    self?.webSessionRequest = req
                }
            }
        )

        self.player = PlayerController(
            prefs: p,
            pluginManager: self.pluginManager,
            statsStore: self.statsStore,
            onHistory: { [weak self] song in
                self?.recordHistory(song)
            },
            onLog: { [weak self] level, msg in
                self?.appendLog(scope: "player", level: level, message: msg)
            },
            onToast: { [weak self] msg in
                self?.showToast(msg)
            }
        )

        JSCSandboxHost.shared.onDiagnosticLog = { [weak self] level, msg in
            self?.appendLog(scope: "jsc", level: level, message: msg)
        }
    }

    func bootstrapIfNeeded() {
        guard !bootStarted else { return }
        bootStarted = true
        refreshCacheStats()
        Task {
            await pluginManager.restoreAllAsync(accounts: accounts)
            if prefs.autoCheckPluginUpdates {
                let updates = await pluginManager.checkForUpdates()
                if !updates.isEmpty {
                    showToast("发现 \(updates.count) 个插件有新版本，可在「设置 → 插件」更新")
                }
            }
        }
    }

    func refreshCacheStats() {
        cacheSizeBytes = AudioCacheManager.shared.totalCacheBytes()
        cacheTrackCount = AudioCacheManager.shared.cachedFileCount()
    }

    // MARK: - Navigation & Sheet

    func pushDetail(_ target: DetailRouteTarget) {
        if detailStack.last?.id == target.id { return }
        detailStack.append(target)
    }

    func popDetail() {
        guard !detailStack.isEmpty else { return }
        detailStack.removeLast()
    }

    func popAllDetails() {
        detailStack.removeAll()
    }

    func showToast(_ message: String) {
        DispatchQueue.main.async {
            self.toastMessage = message
            self.toastTask?.cancel()
            self.toastTask = Task {
                try? await Task.sleep(nanoseconds: 2_300_000_000)
                guard !Task.isCancelled else { return }
                await MainActor.run { self.toastMessage = nil }
            }
        }
    }

    // MARK: - Likes, Playlists, History, Dislike

    func isLiked(_ song: Song) -> Bool {
        likedSongs.contains { $0.stableKey == song.stableKey }
    }

    func toggleLike(_ song: Song) {
        if let idx = likedSongs.firstIndex(where: { $0.stableKey == song.stableKey }) {
            likedSongs.remove(at: idx)
            showToast("已取消喜欢")
        } else {
            likedSongs.insert(song, at: 0)
            showToast("已添加到「我喜欢」")
        }
        prefs.saveLikedSongs(likedSongs)
    }

    func createLocalPlaylist(title: String, description: String = "本地歌单 · 无需登录") {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let pl = LocalPlaylist(
            id: "local_\(Int64(Date().timeIntervalSince1970 * 1000))",
            title: trimmed,
            description: description,
            songs: [],
            createdAt: Int64(Date().timeIntervalSince1970 * 1000)
        )
        localPlaylists.insert(pl, at: 0)
        prefs.saveLocalPlaylists(localPlaylists)
        showToast("已创建歌单「\(trimmed)」")
    }

    func deleteLocalPlaylist(id: String) {
        localPlaylists.removeAll { $0.id == id }
        prefs.saveLocalPlaylists(localPlaylists)
    }

    func addSong(_ song: Song, toPlaylistId playlistId: String) {
        guard let idx = localPlaylists.firstIndex(where: { $0.id == playlistId }) else { return }
        guard !localPlaylists[idx].songs.contains(where: { $0.stableKey == song.stableKey }) else {
            showToast("歌单中已存在该歌曲")
            return
        }
        localPlaylists[idx].songs.append(song)
        prefs.saveLocalPlaylists(localPlaylists)
        showToast("已添加到「\(localPlaylists[idx].title)」")
    }

    func removeSong(stableKey: String, fromPlaylistId playlistId: String) {
        guard let idx = localPlaylists.firstIndex(where: { $0.id == playlistId }) else { return }
        localPlaylists[idx].songs.removeAll { $0.stableKey == stableKey }
        prefs.saveLocalPlaylists(localPlaylists)
    }

    func recordHistory(_ song: Song) {
        playHistory.removeAll { $0.song.stableKey == song.stableKey }
        playHistory.insert(PlayHistoryEntry(song: song, playedAt: Int64(Date().timeIntervalSince1970 * 1000)), at: 0)
        if playHistory.count > 300 { playHistory = Array(playHistory.prefix(300)) }
        prefs.saveHistory(playHistory)
    }

    func dislikeSong(_ song: Song) {
        let sig = LocalTasteRecommender.songSignature(song)
        if dislikedSongs.contains(where: { $0.key == song.stableKey || $0.signature == sig }) {
            return
        }
        dislikedSongs.insert(DislikedSongEntry(
            key: song.stableKey,
            signature: sig,
            title: song.title,
            artists: song.artists.map(\.name),
            provider: song.provider,
            coverUrl: song.coverUrl,
            dislikedAt: Int64(Date().timeIntervalSince1970 * 1000)
        ), at: 0)
        prefs.saveDisliked(dislikedSongs)
        showToast("已标记「不感兴趣」，推荐中将不再出现")
    }

    func restoreDisliked(key: String) {
        dislikedSongs.removeAll { $0.key == key }
        prefs.saveDisliked(dislikedSongs)
    }

    func saveTasteConfig(_ config: TastePreferenceConfig) {
        tasteConfig = config
        prefs.saveTasteConfig(config)
        tasteRevision += 1
    }

    func addSearchHistory(_ keyword: String) {
        let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        searchHistory.removeAll { $0 == trimmed }
        searchHistory.insert(trimmed, at: 0)
        if searchHistory.count > 20 { searchHistory = Array(searchHistory.prefix(20)) }
        prefs.searchHistory = searchHistory
    }

    func clearSearchHistory() {
        searchHistory = []
        prefs.searchHistory = []
    }

    // MARK: - Downloads

    func downloadSong(_ song: Song) {
        Task {
            let quality = player.ui.desiredQuality
            let sw = SourceSwitcher()
            guard let stream = await sw.resolveAudio(song: song, quality: quality, mode: player.ui.sourceMode, pluginManager: pluginManager) else {
                showToast("下载失败：未找到可用音源")
                return
            }
            showToast("正在下载「\(song.title)」…")
            do {
                let rawUrl = ContentDecryption.stripFragmentUrl(stream.url)
                let (rawData, _) = try await NativeNetProvider.shared.downloadData(url: rawUrl, headers: stream.headers, timeoutSec: 90)
                let finalData: Data
                if let scheme = ContentDecryption.schemeOfUrl(stream.url),
                   let key = ContentDecryption.extractAudioKey(stream.url) {
                    finalData = try ContentDecryption.decryptAudio(rawData, scheme: scheme, key: key)
                } else {
                    finalData = rawData
                }
                let record = try AudioCacheManager.shared.saveDownload(song: song, data: finalData, quality: quality.apiValue)
                await MainActor.run {
                    self.downloads.removeAll { $0.song.stableKey == song.stableKey }
                    self.downloads.insert(record, at: 0)
                    self.prefs.saveDownloads(self.downloads)
                    self.showToast("已下载到「文件 → Mune → Downloads」")
                }
            } catch {
                showToast("下载失败：\(error.localizedDescription)")
            }
        }
    }

    func deleteDownload(_ record: DownloadedTrackRecord) {
        try? FileManager.default.removeItem(atPath: record.filePath)
        downloads.removeAll { $0.song.stableKey == record.song.stableKey }
        prefs.saveDownloads(downloads)
    }

    // MARK: - Settings Mutations

    func updateTheme(_ id: AppThemeId) {
        themeId = id
        prefs.themeId = id
    }

    func updateFollowSystem(_ enabled: Bool) {
        followSystemScheme = enabled
        prefs.followSystemScheme = enabled
    }

    func updateAnimations(_ enabled: Bool) {
        animationsEnabled = enabled
        prefs.animationsEnabled = enabled
    }

    func updateNavLayout(_ mode: NavLayoutMode) {
        navLayoutMode = mode
        prefs.navLayoutMode = mode
    }

    func moveNavTab(from source: IndexSet, to destination: Int) {
        navTabOrder.move(fromOffsets: source, toOffset: destination)
        prefs.navTabOrder = navTabOrder
    }

    func updatePriorityOrder(_ order: [String]) {
        priorityOrder = order
        prefs.priorityOrder = order
        pluginManager.applyPriorityOrder()
    }

    func updateStreamCache(_ enabled: Bool) {
        streamCacheEnabled = enabled
        prefs.streamCacheEnabled = enabled
    }

    func updateCacheLimit(_ mb: Int) {
        cacheLimitMb = mb
        prefs.cacheLimitMb = mb
        AudioCacheManager.shared.setLimitMb(mb)
    }

    func activeLyricOffsetMs() -> Int64 {
        prefs.lyricOffsetMs(for: player.ui.currentSong?.stableKey)
    }

    func adjustLyricOffset(deltaMs: Int64) {
        let key = player.ui.currentSong?.stableKey
        let next = max(-10_000, min(10_000, prefs.lyricOffsetMs(for: key) + deltaMs))
        prefs.setLyricOffsetMs(next, for: key)
        lyricOffsetMs = next
    }

    func resetLyricOffset() {
        let key = player.ui.currentSong?.stableKey
        prefs.setLyricOffsetMs(0, for: key)
        lyricOffsetMs = 0
    }

    func toggleLyricTranslation() {
        showLyricTranslation.toggle()
        prefs.showLyricTranslation = showLyricTranslation
    }

    func toggleLyricRomanization() {
        showLyricRomanization.toggle()
        prefs.showLyricRomanization = showLyricRomanization
    }

    func toggleVinylMode() {
        vinylMode.toggle()
        prefs.vinylMode = vinylMode
    }

    func updateCrossfadeDuration(_ sec: Double) {
        let clamped = max(0, min(8.0, sec))
        crossfadeDurationSec = clamped
        prefs.crossfadeDurationSec = clamped
    }

    // MARK: - Accounts

    func saveAccount(_ record: AccountRecord) {
        accounts.removeAll { $0.provider == record.provider }
        accounts.append(record)
        prefs.saveAccounts(accounts)
        if let plat = pluginManager.platform(for: record.provider),
           let data = record.credentialsJson.data(using: .utf8),
           let creds = try? JSONSerialization.jsonObject(with: data) as? [String: String],
           !creds.isEmpty {
            Task { await plat.restoreSession(credentials: creds) }
        }
    }

    func removeAccount(provider: String) {
        accounts.removeAll { $0.provider == provider }
        prefs.saveAccounts(accounts)
        if let plat = pluginManager.platform(for: provider) {
            Task { await plat.logout() }
        }
    }

    func updatePreloadNextAudio(_ enabled: Bool) {
        preloadNextAudio = enabled
        prefs.preloadNextAudio = enabled
    }

    // MARK: - WebDAV

    func uploadWebDavBackup() async throws {
        let payload = BackupPayload(
            likedSongs: likedSongs,
            localPlaylists: localPlaylists,
            playStats: statsStore.snapshot.songs,
            dislikedKeys: dislikedSongs.map(\.key),
            priorityOrder: priorityOrder,
            navTabOrder: navTabOrder
        )
        try await WebDavSyncService.uploadBackup(
            baseUrl: prefs.webDavUrl,
            username: prefs.webDavUser,
            password: prefs.webDavPassword,
            payload: payload
        )
    }

    func restoreWebDavBackup() async throws {
        let payload = try await WebDavSyncService.downloadBackup(
            baseUrl: prefs.webDavUrl,
            username: prefs.webDavUser,
            password: prefs.webDavPassword
        )
        await MainActor.run {
            var seen = Set(likedSongs.map(\.stableKey))
            for s in payload.likedSongs where seen.insert(s.stableKey).inserted {
                likedSongs.append(s)
            }
            prefs.saveLikedSongs(likedSongs)

            var plIds = Set(localPlaylists.map(\.id))
            for pl in payload.localPlaylists where plIds.insert(pl.id).inserted {
                localPlaylists.append(pl)
            }
            prefs.saveLocalPlaylists(localPlaylists)

            statsStore.mergeImportedStats(payload.playStats)
            if !payload.priorityOrder.isEmpty {
                updatePriorityOrder(payload.priorityOrder)
            }
            if !payload.navTabOrder.isEmpty {
                navTabOrder = AppPreferences.normalizeNavOrder(payload.navTabOrder)
                prefs.navTabOrder = navTabOrder
            }
        }
    }

    // MARK: - Logs

    func appendLog(scope: String, level: String, message: String) {
        let entry = DiagnosticLogEntry(
            timestamp: Int64(Date().timeIntervalSince1970 * 1000),
            scope: scope,
            level: level,
            message: message
        )
        DispatchQueue.main.async {
            self.logs.append(entry)
            if self.logs.count > 250 { self.logs.removeFirst(self.logs.count - 250) }
            self.prefs.saveLogs(self.logs)
        }
    }

    func clearLogs() {
        logs = []
        prefs.saveLogs([])
    }

    // MARK: - Import File URL(s)

    func handleIncomingFileUrl(_ url: URL) {
        handleIncomingFileUrls([url])
    }

    func handleIncomingFileUrls(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        showToast("正在导入 \(urls.count) 个文件…")
        Task {
            var okCount = 0
            var failCount = 0
            var lastMsg = ""
            for url in urls {
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                do {
                    let data = try Self.readFileDataSafely(url)
                    let ext = url.pathExtension.lowercased()
                    if ext == "codaplugin" || ext == "zip" || (data.count >= 4 && data[0] == 0x50 && data[1] == 0x4B) {
                        let rec = try await pluginManager.installPluginZipData(data, accounts: accounts)
                        lastMsg = "已安装插件：\(rec.manifest.name) v\(rec.manifest.version)"
                    } else {
                        let text = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
                        let fallback = url.deletingPathExtension().lastPathComponent
                        let rec = try await pluginManager.installLxScriptSource(text, fallbackName: fallback)
                        lastMsg = "已导入音源：\(rec.name)"
                    }
                    okCount += 1
                    appendLog(scope: "import", level: "info", message: lastMsg)
                } catch {
                    failCount += 1
                    let errMsg = "导入失败（\(url.lastPathComponent)）：\(error.localizedDescription)"
                    appendLog(scope: "import", level: "error", message: errMsg)
                    lastMsg = errMsg
                }
            }
            if urls.count == 1 {
                showToast(lastMsg)
            } else {
                showToast("导入完成：成功 \(okCount) 个，失败 \(failCount) 个")
            }
        }
    }

    private static func readFileDataSafely(_ url: URL) throws -> Data {
        if let direct = try? Data(contentsOf: url), !direct.isEmpty {
            return direct
        }
        var readData: Data?
        var readError: Error?
        var coordError: NSError?
        NSFileCoordinator().coordinate(readingItemAt: url, options: .withoutChanges, error: &coordError) { newUrl in
            do {
                readData = try Data(contentsOf: newUrl)
            } catch {
                readError = error
            }
        }
        if let data = readData { return data }
        throw readError ?? coordError ?? HostCryptoError.invalidInput("无法读取所选文件")
    }
}
