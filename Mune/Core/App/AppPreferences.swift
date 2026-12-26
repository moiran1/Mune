import Foundation

final class AppPreferences: @unchecked Sendable {
    private let defaults: UserDefaults
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    // MARK: - Appearance & Nav

    var themeId: AppThemeId {
        get { AppThemeId.fromRaw(defaults.string(forKey: "mune_theme_id")) }
        set { defaults.set(newValue.rawValue, forKey: "mune_theme_id") }
    }

    var followSystemScheme: Bool {
        get { defaults.object(forKey: "mune_follow_system_scheme") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "mune_follow_system_scheme") }
    }

    var animationsEnabled: Bool {
        get { defaults.object(forKey: "mune_animations_enabled") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "mune_animations_enabled") }
    }

    var navLayoutMode: NavLayoutMode {
        get { NavLayoutMode.fromRaw(defaults.string(forKey: "mune_nav_layout_mode")) }
        set { defaults.set(newValue.rawValue, forKey: "mune_nav_layout_mode") }
    }

    var navTabOrder: [NavTabId] {
        get {
            guard let raw = load([NavTabId].self, key: "mune_nav_tab_order") else {
                return NavTabId.defaultOrder
            }
            return Self.normalizeNavOrder(raw)
        }
        set { save(Self.normalizeNavOrder(newValue), key: "mune_nav_tab_order") }
    }

    static func normalizeNavOrder(_ raw: [NavTabId]) -> [NavTabId] {
        var seen = Set<NavTabId>()
        var out: [NavTabId] = []
        for item in raw where seen.insert(item).inserted {
            out.append(item)
        }
        for item in NavTabId.defaultOrder where seen.insert(item).inserted {
            out.append(item)
        }
        return out
    }

    // MARK: - Playback & Cache

    var streamCacheEnabled: Bool {
        get { defaults.object(forKey: "mune_stream_cache_enabled") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "mune_stream_cache_enabled") }
    }

    var preloadNextAudio: Bool {
        get { defaults.object(forKey: "mune_preload_next_audio") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "mune_preload_next_audio") }
    }

    var cacheLimitMb: Int {
        get {
            let v = defaults.integer(forKey: "mune_cache_limit_mb")
            return [200, 500, 1024].contains(v) ? v : 500
        }
        set { defaults.set(newValue, forKey: "mune_cache_limit_mb") }
    }

    var lyricOffsetMs: Int64 {
        get { Int64(defaults.integer(forKey: "mune_lyric_offset_ms")) }
        set { defaults.set(Int(newValue), forKey: "mune_lyric_offset_ms") }
    }

    var trackLyricOffsets: [String: Int64] {
        get { load([String: Int64].self, key: "mune_track_lyric_offsets") ?? [:] }
        set {
            var trimmed = newValue
            if trimmed.count > 300 {
                let dropKeys = Array(trimmed.keys.sorted().prefix(trimmed.count - 300))
                for k in dropKeys { trimmed.removeValue(forKey: k) }
            }
            save(trimmed, key: "mune_track_lyric_offsets")
        }
    }

    func lyricOffsetMs(for songKey: String?) -> Int64 {
        guard let key = songKey, !key.isEmpty, let perTrack = trackLyricOffsets[key] else {
            return lyricOffsetMs
        }
        return perTrack
    }

    func setLyricOffsetMs(_ value: Int64, for songKey: String?) {
        let clamped = max(-10_000, min(10_000, value))
        if let key = songKey, !key.isEmpty {
            var map = trackLyricOffsets
            if clamped == 0 {
                map.removeValue(forKey: key)
            } else {
                map[key] = clamped
            }
            trackLyricOffsets = map
        } else {
            lyricOffsetMs = clamped
        }
    }

    var showLyricTranslation: Bool {
        get { defaults.object(forKey: "mune_show_lyric_trans") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "mune_show_lyric_trans") }
    }

    var showLyricRomanization: Bool {
        get { defaults.object(forKey: "mune_show_lyric_roma") as? Bool ?? false }
        set { defaults.set(newValue, forKey: "mune_show_lyric_roma") }
    }

    var vinylMode: Bool {
        get { defaults.object(forKey: "mune_vinyl_mode") as? Bool ?? false }
        set { defaults.set(newValue, forKey: "mune_vinyl_mode") }
    }

    var priorityOrder: [String] {
        get { load([String].self, key: "mune_priority_order") ?? [] }
        set { save(newValue, key: "mune_priority_order") }
    }

    var pluginSources: [String] {
        get { load([String].self, key: "mune_plugin_sources") ?? [] }
        set { save(newValue, key: "mune_plugin_sources") }
    }

    var savedHomePartition: String {
        get { defaults.string(forKey: "mune_saved_home_partition") ?? "all" }
        set { defaults.set(newValue, forKey: "mune_saved_home_partition") }
    }

    var autoCheckPluginUpdates: Bool {
        get { defaults.object(forKey: "mune_auto_check_plugin_updates") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "mune_auto_check_plugin_updates") }
    }

    var matchOnlySourceIds: [String] {
        get { load([String].self, key: "mune_match_only_sources") ?? [] }
        set { save(newValue, key: "mune_match_only_sources") }
    }

    var crossfadeDurationSec: Double {
        get { defaults.object(forKey: "mune_crossfade_sec") as? Double ?? 0 }
        set { defaults.set(max(0, min(8.0, newValue)), forKey: "mune_crossfade_sec") }
    }

    var searchHistory: [String] {
        get { load([String].self, key: "mune_search_history") ?? [] }
        set { save(Array(newValue.prefix(20)), key: "mune_search_history") }
    }

    // MARK: - WebDAV

    var webDavUrl: String {
        get { defaults.string(forKey: "mune_webdav_url") ?? "" }
        set { defaults.set(newValue, forKey: "mune_webdav_url") }
    }

    var webDavUser: String {
        get { defaults.string(forKey: "mune_webdav_user") ?? "" }
        set { defaults.set(newValue, forKey: "mune_webdav_user") }
    }

    var webDavPassword: String {
        get { defaults.string(forKey: "mune_webdav_password") ?? "" }
        set { defaults.set(newValue, forKey: "mune_webdav_password") }
    }

    // MARK: - Complex Collections

    func loadPlugins() -> [InstalledPluginRecord] { load([InstalledPluginRecord].self, key: "mune_plugins") ?? [] }
    func savePlugins(_ v: [InstalledPluginRecord]) { save(v, key: "mune_plugins") }

    func loadLxScripts() -> [LxScriptRecord] { load([LxScriptRecord].self, key: "mune_lx_scripts") ?? [] }
    func saveLxScripts(_ v: [LxScriptRecord]) { save(v, key: "mune_lx_scripts") }

    func loadAccounts() -> [AccountRecord] { load([AccountRecord].self, key: "mune_accounts") ?? [] }
    func saveAccounts(_ v: [AccountRecord]) { save(v, key: "mune_accounts") }

    func loadLikedSongs() -> [Song] { load([Song].self, key: "mune_liked_songs") ?? [] }
    func saveLikedSongs(_ v: [Song]) { save(v, key: "mune_liked_songs") }

    func loadLocalPlaylists() -> [LocalPlaylist] { load([LocalPlaylist].self, key: "mune_local_playlists") ?? [] }
    func saveLocalPlaylists(_ v: [LocalPlaylist]) { save(v, key: "mune_local_playlists") }

    func loadHistory() -> [PlayHistoryEntry] { load([PlayHistoryEntry].self, key: "mune_play_history") ?? [] }
    func saveHistory(_ v: [PlayHistoryEntry]) { save(Array(v.prefix(300)), key: "mune_play_history") }

    func loadDownloads() -> [DownloadedTrackRecord] { load([DownloadedTrackRecord].self, key: "mune_downloads") ?? [] }
    func saveDownloads(_ v: [DownloadedTrackRecord]) { save(v, key: "mune_downloads") }

    func loadDisliked() -> [DislikedSongEntry] { load([DislikedSongEntry].self, key: "mune_disliked") ?? [] }
    func saveDisliked(_ v: [DislikedSongEntry]) { save(v, key: "mune_disliked") }

    func loadTasteConfig() -> TastePreferenceConfig { load(TastePreferenceConfig.self, key: "mune_taste_config") ?? TastePreferenceConfig() }
    func saveTasteConfig(_ v: TastePreferenceConfig) { save(v, key: "mune_taste_config") }

    func loadPlayerState() -> PersistedPlayerState { load(PersistedPlayerState.self, key: "mune_player_state") ?? PersistedPlayerState() }
    func savePlayerState(_ v: PersistedPlayerState) { save(v, key: "mune_player_state") }

    func loadStatsSnapshot() -> ListeningStatsSnapshot { load(ListeningStatsSnapshot.self, key: "mune_stats_v2") ?? ListeningStatsSnapshot() }
    func saveStatsSnapshot(_ v: ListeningStatsSnapshot) { save(v, key: "mune_stats_v2") }

    func loadLogs() -> [DiagnosticLogEntry] { load([DiagnosticLogEntry].self, key: "mune_diag_logs") ?? [] }
    func saveLogs(_ v: [DiagnosticLogEntry]) { save(Array(v.suffix(250)), key: "mune_diag_logs") }

    private func load<T: Decodable>(_ type: T.Type, key: String) -> T? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? decoder.decode(type, from: data)
    }

    private func save<T: Encodable>(_ value: T, key: String) {
        if let data = try? encoder.encode(value) {
            defaults.set(data, forKey: key)
        }
    }
}
