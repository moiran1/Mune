import Foundation

struct ArtistCredit: Codable, Hashable, Sendable {
    var id: String?
    var name: String
    var coverUrl: String?

    init(id: String? = nil, name: String = "", coverUrl: String? = nil) {
        self.id = id
        self.name = name
        self.coverUrl = coverUrl
    }
}

struct AlbumRef: Codable, Hashable, Sendable {
    var id: String?
    var name: String

    init(id: String? = nil, name: String = "") {
        self.id = id
        self.name = name
    }
}

struct Song: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var provider: String
    var title: String
    var artists: [ArtistCredit]
    var album: AlbumRef?
    var coverUrl: String?
    var durationMs: Int64
    var vip: Bool
    var dataJson: String?

    init(
        id: String,
        provider: String = "",
        title: String,
        artists: [ArtistCredit] = [],
        album: AlbumRef? = nil,
        coverUrl: String? = nil,
        durationMs: Int64 = 0,
        vip: Bool = false,
        dataJson: String? = nil
    ) {
        self.id = id
        self.provider = provider
        self.title = title
        self.artists = artists
        self.album = album
        self.coverUrl = coverUrl
        self.durationMs = durationMs
        self.vip = vip
        self.dataJson = dataJson
    }

    var stableKey: String { "\(provider):\(id)" }
    var artistText: String {
        artists.compactMap { $0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0.name }.joined(separator: " / ")
    }
}

struct Playlist: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var provider: String
    var title: String
    var description: String
    var coverUrl: String?
    var trackCount: Int?
    var creatorName: String?
    var isOwned: Bool
    var dataJson: String?

    init(
        id: String,
        provider: String = "",
        title: String,
        description: String = "",
        coverUrl: String? = nil,
        trackCount: Int? = nil,
        creatorName: String? = nil,
        isOwned: Bool = false,
        dataJson: String? = nil
    ) {
        self.id = id
        self.provider = provider
        self.title = title
        self.description = description
        self.coverUrl = coverUrl
        self.trackCount = trackCount
        self.creatorName = creatorName
        self.isOwned = isOwned
        self.dataJson = dataJson
    }

    var stableKey: String { "\(provider):\(id)" }
}

struct Album: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var provider: String
    var title: String
    var description: String
    var coverUrl: String?
    var artists: [ArtistCredit]
    var trackCount: Int?
    var publishTime: String?

    init(
        id: String,
        provider: String = "",
        title: String,
        description: String = "",
        coverUrl: String? = nil,
        artists: [ArtistCredit] = [],
        trackCount: Int? = nil,
        publishTime: String? = nil
    ) {
        self.id = id
        self.provider = provider
        self.title = title
        self.description = description
        self.coverUrl = coverUrl
        self.artists = artists
        self.trackCount = trackCount
        self.publishTime = publishTime
    }

    var stableKey: String { "\(provider):\(id)" }
    var artistText: String {
        artists.compactMap { $0.name.isEmpty ? nil : $0.name }.joined(separator: " / ")
    }
}

struct Artist: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var provider: String
    var name: String
    var description: String
    var coverUrl: String?
    var trackCount: Int?
    var albumCount: Int?

    init(
        id: String,
        provider: String = "",
        name: String,
        description: String = "",
        coverUrl: String? = nil,
        trackCount: Int? = nil,
        albumCount: Int? = nil
    ) {
        self.id = id
        self.provider = provider
        self.name = name
        self.description = description
        self.coverUrl = coverUrl
        self.trackCount = trackCount
        self.albumCount = albumCount
    }

    var stableKey: String { "\(provider):\(id)" }
}

struct LyricWord: Codable, Hashable, Sendable {
    var text: String
    var startMs: Int64
    var durationMs: Int64
}

struct TimedLyricLine: Codable, Hashable, Sendable {
    var startMs: Int64
    var endMs: Int64
    var text: String
    var translation: String?
    var romanization: String?
    var words: [LyricWord]
    var isOppositeAgent: Bool = false

    init(
        startMs: Int64,
        endMs: Int64 = 0,
        text: String,
        translation: String? = nil,
        romanization: String? = nil,
        words: [LyricWord] = [],
        isOppositeAgent: Bool = false
    ) {
        self.startMs = startMs
        self.endMs = endMs
        self.text = text
        self.translation = translation
        self.romanization = romanization
        self.words = words
        self.isOppositeAgent = isOppositeAgent
    }
}

struct LyricsData: Codable, Hashable, Sendable {
    var lrc: String
    var tlyric: String
    var romalrc: String
    var yrc: String
    var qrc: String
    var krc: String
    var ttml: String
    var lines: [TimedLyricLine]

    init(
        lrc: String = "",
        tlyric: String = "",
        romalrc: String = "",
        yrc: String = "",
        qrc: String = "",
        krc: String = "",
        ttml: String = "",
        lines: [TimedLyricLine] = []
    ) {
        self.lrc = lrc
        self.tlyric = tlyric
        self.romalrc = romalrc
        self.yrc = yrc
        self.qrc = qrc
        self.krc = krc
        self.ttml = ttml
        self.lines = lines
    }
}

enum AudioQuality: String, Codable, CaseIterable, Identifiable, Sendable {
    case standard
    case higher
    case exhigh
    case lossless
    case hires
    case jymaster

    var id: String { rawValue }
    var apiValue: String { rawValue }

    var label: String {
        switch self {
        case .standard: return "标准 128k"
        case .higher: return "较高 192k"
        case .exhigh: return "极高 320k"
        case .lossless: return "无损 FLAC"
        case .hires: return "Hi-Res"
        case .jymaster: return "超清母带"
        }
    }

    static func fromApi(_ raw: String?) -> AudioQuality {
        guard let raw = raw?.lowercased() else { return .lossless }
        return Self.allCases.first { $0.rawValue == raw } ?? .lossless
    }
}

enum SourceSelectionMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case auto
    case official
    case lx

    var id: String { rawValue }
    var apiValue: String { rawValue }

    var label: String {
        switch self {
        case .auto: return "自动智能"
        case .official: return "仅官方插件"
        case .lx: return "仅自定义音源"
        }
    }

    static func fromRaw(_ raw: String?) -> SourceSelectionMode {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() else { return .auto }
        switch raw {
        case "official", "official_only": return .official
        case "lx", "lx_only": return .lx
        default: return .auto
        }
    }
}

enum PlayMode: String, Codable, CaseIterable, Sendable {
    case sequential
    case shuffle
    case single

    var label: String {
        switch self {
        case .sequential: return "顺序播放"
        case .shuffle: return "随机播放"
        case .single: return "单曲循环"
        }
    }

    var systemImage: String {
        switch self {
        case .sequential: return "repeat"
        case .shuffle: return "shuffle"
        case .single: return "repeat.1"
        }
    }

    func next() -> PlayMode {
        switch self {
        case .sequential: return .shuffle
        case .shuffle: return .single
        case .single: return .sequential
        }
    }
}

enum PlaybackStatus: String, Codable, Sendable {
    case idle
    case loading
    case playing
    case paused
    case error
}

enum NavTabId: String, Codable, CaseIterable, Identifiable, Sendable {
    case home = "HOME"
    case forYou = "FOR_YOU"
    case search = "SEARCH"
    case library = "LIBRARY"
    case stats = "STATS"
    case settings = "SETTINGS"

    var id: String { rawValue }

    static let defaultOrder: [NavTabId] = [.home, .forYou, .search, .library, .stats, .settings]

    var label: String {
        switch self {
        case .home: return "首页"
        case .forYou: return "为你推荐"
        case .search: return "搜索"
        case .library: return "音乐库"
        case .stats: return "听歌统计"
        case .settings: return "设置"
        }
    }

    var shortLabel: String {
        switch self {
        case .home: return "首页"
        case .forYou: return "推荐"
        case .search: return "搜索"
        case .library: return "音乐库"
        case .stats: return "统计"
        case .settings: return "设置"
        }
    }

    var systemImage: String {
        switch self {
        case .home: return "house.fill"
        case .forYou: return "sparkles"
        case .search: return "magnifyingglass"
        case .library: return "music.note.list"
        case .stats: return "chart.bar.fill"
        case .settings: return "gearshape.fill"
        }
    }
}

enum NavLayoutMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case floatingDock = "floating_dock"
    case sidebar = "sidebar"

    var id: String { rawValue }
    var label: String {
        switch self {
        case .floatingDock: return "悬浮底栏"
        case .sidebar: return "经典左侧栏"
        }
    }

    static func fromRaw(_ raw: String?) -> NavLayoutMode {
        raw == "sidebar" ? .sidebar : .floatingDock
    }
}

enum AppThemeId: String, Codable, CaseIterable, Identifiable, Sendable {
    case coral = "CORAL"
    case mono = "MONO"
    case glacier = "GLACIER"
    case violet = "VIOLET"
    case emerald = "EMERALD"
    case daylight = "DAYLIGHT"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .coral: return "珊瑚玫红"
        case .mono: return "极简纯白"
        case .glacier: return "冰川霓蓝"
        case .violet: return "星夜紫韵"
        case .emerald: return "翡翠微光"
        case .daylight: return "晴空浅白"
        }
    }

    var description: String {
        switch self {
        case .coral: return "经典 Apple Music 质感"
        case .mono: return "高对比黑白冷淡风"
        case .glacier: return "通透赛博现代蓝"
        case .violet: return "柔和梦幻电音紫"
        case .emerald: return "自然静谧翠绿"
        case .daylight: return "通透日间浅色玻璃"
        }
    }

    var isLight: Bool { self == .daylight }

    static func fromRaw(_ raw: String?) -> AppThemeId {
        switch raw?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() {
        case "MONO": return .mono
        case "GLACIER", "OCEAN": return .glacier
        case "VIOLET", "AMETHYST": return .violet
        case "EMERALD": return .emerald
        case "DAYLIGHT": return .daylight
        case "CORAL", "AMBER", "ROSE": return .coral
        default: return .coral
        }
    }
}

struct AccountRecord: Codable, Identifiable, Hashable, Sendable {
    var id: String { provider }
    var provider: String
    var nickname: String
    var avatarUrl: String
    var userId: String
    var credentialsJson: String
    var membershipName: String
    var isMember: Bool
    var updatedAt: Int64

    init(
        provider: String,
        nickname: String = "",
        avatarUrl: String = "",
        userId: String = "",
        credentialsJson: String = "",
        membershipName: String = "",
        isMember: Bool = false,
        updatedAt: Int64 = 0
    ) {
        self.provider = provider
        self.nickname = nickname
        self.avatarUrl = avatarUrl
        self.userId = userId
        self.credentialsJson = credentialsJson
        self.membershipName = membershipName
        self.isMember = isMember
        self.updatedAt = updatedAt
    }
}

struct LocalPlaylist: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var title: String
    var description: String
    var songs: [Song]
    var createdAt: Int64

    init(
        id: String,
        title: String,
        description: String = "本地歌单 · 无需登录",
        songs: [Song] = [],
        createdAt: Int64 = 0
    ) {
        self.id = id
        self.title = title
        self.description = description
        self.songs = songs
        self.createdAt = createdAt
    }
}

struct PlayHistoryEntry: Codable, Identifiable, Hashable, Sendable {
    var id: String { "\(song.stableKey)-\(playedAt)" }
    var song: Song
    var playedAt: Int64
}

struct DiagnosticLogEntry: Codable, Identifiable, Hashable, Sendable {
    var id: String { "\(timestamp)-\(scope)-\(message.prefix(24))" }
    var timestamp: Int64
    var scope: String
    var level: String
    var message: String
}

struct PluginSourceDecl: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var name: String
    var shortName: String
    var requires: [String]

    init(id: String, name: String = "", shortName: String = "", requires: [String] = []) {
        self.id = id
        self.name = name
        self.shortName = shortName
        self.requires = requires
    }
}

struct PluginManifest: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var name: String
    var version: String
    var description: String
    var author: String
    var main: String
    var formatVersion: Int
    var permissions: [String]
    var hosts: [String]
    var secrets: [String]
    var sources: [PluginSourceDecl]

    init(
        id: String,
        name: String,
        version: String,
        description: String = "",
        author: String = "",
        main: String = "main.js",
        formatVersion: Int = 1,
        permissions: [String] = [],
        hosts: [String] = [],
        secrets: [String] = [],
        sources: [PluginSourceDecl] = []
    ) {
        self.id = id
        self.name = name
        self.version = version
        self.description = description
        self.author = author
        self.main = main
        self.formatVersion = formatVersion
        self.permissions = permissions
        self.hosts = hosts
        self.secrets = secrets
        self.sources = sources
    }
}

struct InstalledPluginRecord: Codable, Identifiable, Hashable, Sendable {
    var id: String { manifest.id }
    var manifest: PluginManifest
    var scriptPath: String
    var enabled: Bool
    var approved: Bool
    var sourceUrl: String
    var installedAt: Int64

    init(
        manifest: PluginManifest,
        scriptPath: String,
        enabled: Bool = true,
        approved: Bool = true,
        sourceUrl: String = "",
        installedAt: Int64 = 0
    ) {
        self.manifest = manifest
        self.scriptPath = scriptPath
        self.enabled = enabled
        self.approved = approved
        self.sourceUrl = sourceUrl
        self.installedAt = installedAt
    }
}

struct LxScriptRecord: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var name: String
    var version: String
    var author: String
    var description: String
    var scriptPath: String
    var enabled: Bool
    var sourceUrl: String
    var installedAt: Int64

    init(
        id: String,
        name: String,
        version: String = "",
        author: String = "",
        description: String = "",
        scriptPath: String,
        enabled: Bool = true,
        sourceUrl: String = "",
        installedAt: Int64 = 0
    ) {
        self.id = id
        self.name = name
        self.version = version
        self.author = author
        self.description = description
        self.scriptPath = scriptPath
        self.enabled = enabled
        self.sourceUrl = sourceUrl
        self.installedAt = installedAt
    }
}

enum RuntimeState: String, Codable, Sendable {
    case idle
    case loading
    case active
    case error
    case disabled
}

struct PluginRuntimeStatus: Codable, Hashable, Sendable {
    var state: RuntimeState
    var message: String
    var updatedAt: Int64
    var sourceCount: Int
    var lastResolveOk: Bool?
    var platformsSummary: String

    init(
        state: RuntimeState = .idle,
        message: String = "",
        updatedAt: Int64 = 0,
        sourceCount: Int = 0,
        lastResolveOk: Bool? = nil,
        platformsSummary: String = ""
    ) {
        self.state = state
        self.message = message
        self.updatedAt = updatedAt
        self.sourceCount = sourceCount
        self.lastResolveOk = lastResolveOk
        self.platformsSummary = platformsSummary
    }
}

struct PlayStatEntry: Codable, Identifiable, Hashable, Sendable {
    var id: String { key }
    var key: String
    var title: String
    var artist: String
    var provider: String
    var albumName: String
    var coverUrl: String?
    var playCount: Int
    var listenMs: Int64

    init(
        key: String,
        title: String,
        artist: String = "",
        provider: String = "",
        albumName: String = "",
        coverUrl: String? = nil,
        playCount: Int = 0,
        listenMs: Int64 = 0
    ) {
        self.key = key
        self.title = title
        self.artist = artist
        self.provider = provider
        self.albumName = albumName
        self.coverUrl = coverUrl
        self.playCount = playCount
        self.listenMs = listenMs
    }
}

struct DislikedSongEntry: Codable, Identifiable, Hashable, Sendable {
    var id: String { key }
    var key: String
    var signature: String
    var title: String
    var artists: [String]
    var provider: String
    var coverUrl: String?
    var dislikedAt: Int64

    init(
        key: String,
        signature: String,
        title: String,
        artists: [String] = [],
        provider: String = "",
        coverUrl: String? = nil,
        dislikedAt: Int64 = 0
    ) {
        self.key = key
        self.signature = signature
        self.title = title
        self.artists = artists
        self.provider = provider
        self.coverUrl = coverUrl
        self.dislikedAt = dislikedAt
    }
}

struct TastePreferenceConfig: Codable, Hashable, Sendable {
    var includeLocalLiked: Bool
    var dedupLocalLiked: Bool
    var includePlatformLiked: Bool
    var dedupPlatformLiked: Bool
    var useListeningStats: Bool
    var localPlaylistSeedMode: String
    var selectedLocalSeedPlaylistIds: [String]
    var localPlaylistDedupMode: String
    var selectedLocalDedupPlaylistIds: [String]
    var platformPlaylistSeedMode: String
    var selectedPlatformSeedPlaylistKeys: [String]
    var platformPlaylistDedupMode: String
    var selectedPlatformDedupPlaylistKeys: [String]
    var recallPlatformMode: String
    var selectedRecallPlatformIds: [String]

    init(
        includeLocalLiked: Bool = true,
        dedupLocalLiked: Bool = true,
        includePlatformLiked: Bool = false,
        dedupPlatformLiked: Bool = false,
        useListeningStats: Bool = true,
        localPlaylistSeedMode: String = "all",
        selectedLocalSeedPlaylistIds: [String] = [],
        localPlaylistDedupMode: String = "all",
        selectedLocalDedupPlaylistIds: [String] = [],
        platformPlaylistSeedMode: String = "none",
        selectedPlatformSeedPlaylistKeys: [String] = [],
        platformPlaylistDedupMode: String = "none",
        selectedPlatformDedupPlaylistKeys: [String] = [],
        recallPlatformMode: String = "all",
        selectedRecallPlatformIds: [String] = []
    ) {
        self.includeLocalLiked = includeLocalLiked
        self.dedupLocalLiked = dedupLocalLiked
        self.includePlatformLiked = includePlatformLiked
        self.dedupPlatformLiked = dedupPlatformLiked
        self.useListeningStats = useListeningStats
        self.localPlaylistSeedMode = localPlaylistSeedMode
        self.selectedLocalSeedPlaylistIds = selectedLocalSeedPlaylistIds
        self.localPlaylistDedupMode = localPlaylistDedupMode
        self.selectedLocalDedupPlaylistIds = selectedLocalDedupPlaylistIds
        self.platformPlaylistSeedMode = platformPlaylistSeedMode
        self.selectedPlatformSeedPlaylistKeys = selectedPlatformSeedPlaylistKeys
        self.platformPlaylistDedupMode = platformPlaylistDedupMode
        self.selectedPlatformDedupPlaylistKeys = selectedPlatformDedupPlaylistKeys
        self.recallPlatformMode = recallPlatformMode
        self.selectedRecallPlatformIds = selectedRecallPlatformIds
    }
}

struct PersistedPlayerState: Codable, Sendable {
    var queue: [Song]
    var currentIndex: Int
    var positionMs: Int64
    var playMode: PlayMode
    var playbackSpeed: Float
    var volume: Float
    var desiredQuality: AudioQuality
    var sourceMode: SourceSelectionMode

    init(
        queue: [Song] = [],
        currentIndex: Int = -1,
        positionMs: Int64 = 0,
        playMode: PlayMode = .sequential,
        playbackSpeed: Float = 1,
        volume: Float = 1,
        desiredQuality: AudioQuality = .lossless,
        sourceMode: SourceSelectionMode = .auto
    ) {
        self.queue = queue
        self.currentIndex = currentIndex
        self.positionMs = positionMs
        self.playMode = playMode
        self.playbackSpeed = playbackSpeed
        self.volume = volume
        self.desiredQuality = desiredQuality
        self.sourceMode = sourceMode
    }
}

struct DailyListenRecord: Codable, Identifiable, Hashable, Sendable {
    var id: String { dateKey }
    var dateKey: String
    var playCount: Int
    var listenMs: Int64
}

struct SongComment: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var author: String
    var avatarUrl: String?
    var content: String
    var likedCount: Int
    var timeText: String

    init(
        id: String,
        author: String = "用户",
        avatarUrl: String? = nil,
        content: String = "",
        likedCount: Int = 0,
        timeText: String = ""
    ) {
        self.id = id
        self.author = author
        self.avatarUrl = avatarUrl
        self.content = content
        self.likedCount = likedCount
        self.timeText = timeText
    }
}

struct DownloadedTrackRecord: Codable, Identifiable, Hashable, Sendable {
    var id: String { song.stableKey }
    var song: Song
    var filePath: String
    var sizeBytes: Int64
    var quality: String
    var downloadedAt: Int64
}

enum AudioCandidateKind: String, Sendable, Hashable {
    case platformSong
    case foreignPlatform
    case lxSource
}

struct AudioCandidate: Identifiable, Hashable, Sendable {
    var id: String
    var kind: AudioCandidateKind
    var sourceId: String
    var sourceLabel: String
    var isLx: Bool
    var song: Song
    var quality: AudioQuality
    var matchScore: Int
    var urlHint: String?
    var badgeText: String
    var qualityHint: String
    var durationMs: Int64
    var isCurrentPlaying: Bool
    var readinessTier: Int
    /// 跨平台联动时，供 LX 自定义音源使用的目标平台曲目 ID 载体
    var backingSong: Song?

    init(
        id: String,
        kind: AudioCandidateKind? = nil,
        sourceId: String,
        sourceLabel: String,
        isLx: Bool,
        song: Song,
        quality: AudioQuality,
        matchScore: Int,
        urlHint: String? = nil,
        badgeText: String? = nil,
        qualityHint: String = "",
        durationMs: Int64? = nil,
        isCurrentPlaying: Bool = false,
        readinessTier: Int = 2,
        backingSong: Song? = nil
    ) {
        self.id = id
        self.kind = kind ?? (isLx ? .lxSource : .platformSong)
        self.sourceId = sourceId
        self.sourceLabel = sourceLabel
        self.isLx = isLx
        self.song = song
        self.quality = quality
        self.matchScore = matchScore
        self.urlHint = urlHint
        self.badgeText = badgeText ?? (isLx ? "LX 音源" : sourceLabel)
        self.qualityHint = qualityHint
        self.durationMs = durationMs ?? song.durationMs
        self.isCurrentPlaying = isCurrentPlaying
        self.readinessTier = readinessTier
        self.backingSong = backingSong
    }
}

struct BackupPayload: Codable, Sendable {
    var version: Int
    var exportedAt: Int64
    var likedSongs: [Song]
    var localPlaylists: [LocalPlaylist]
    var playStats: [PlayStatEntry]
    var dislikedKeys: [String]
    var pluginSources: [String]
    var priorityOrder: [String]
    var navTabOrder: [NavTabId]

    init(
        version: Int = 1,
        exportedAt: Int64 = Int64(Date().timeIntervalSince1970 * 1000),
        likedSongs: [Song] = [],
        localPlaylists: [LocalPlaylist] = [],
        playStats: [PlayStatEntry] = [],
        dislikedKeys: [String] = [],
        pluginSources: [String] = [],
        priorityOrder: [String] = [],
        navTabOrder: [NavTabId] = NavTabId.defaultOrder
    ) {
        self.version = version
        self.exportedAt = exportedAt
        self.likedSongs = likedSongs
        self.localPlaylists = localPlaylists
        self.playStats = playStats
        self.dislikedKeys = dislikedKeys
        self.pluginSources = pluginSources
        self.priorityOrder = priorityOrder
        self.navTabOrder = navTabOrder
    }
}

enum DetailRouteTarget: Identifiable, Hashable, Sendable {
    case playlist(Playlist)
    case album(Album)
    case artist(Artist)
    case liked(provider: String, title: String, subtitle: String, coverUrl: String?, presetSongs: [Song])

    var id: String {
        switch self {
        case .playlist(let p): return "playlist:\(p.provider):\(p.id)"
        case .album(let a): return "album:\(a.provider):\(a.id)"
        case .artist(let ar): return "artist:\(ar.provider):\(ar.id)"
        case .liked(let provider, let title, _, _, _): return "liked:\(provider):\(title)"
        }
    }

    var provider: String {
        switch self {
        case .playlist(let p): return p.provider
        case .album(let a): return a.provider
        case .artist(let ar): return ar.provider
        case .liked(let provider, _, _, _, _): return provider
        }
    }

    var title: String {
        switch self {
        case .playlist(let p): return p.title
        case .album(let a): return a.title
        case .artist(let ar): return ar.name
        case .liked(_, let title, _, _, _): return title
        }
    }

    var subtitle: String {
        switch self {
        case .playlist(let p): return p.description
        case .album(let a): return a.description
        case .artist(let ar): return ar.description
        case .liked(_, _, let subtitle, _, _): return subtitle
        }
    }

    var coverUrl: String? {
        switch self {
        case .playlist(let p): return p.coverUrl
        case .album(let a): return a.coverUrl
        case .artist(let ar): return ar.coverUrl
        case .liked(_, _, _, let coverUrl, _): return coverUrl
        }
    }
}

struct WebSessionRequest: Identifiable {
    let id = UUID()
    let title: String
    let url: String
    let cookieDomains: [String]
    let finishCookies: [String]
    let finishUrlPrefixes: [String]
    let finishButton: String?
    let initialCookies: [[String: String]]
    let userAgent: String?
    let onDone: (_ cookies: [(name: String, value: String, domain: String)], _ finalUrl: String, _ cancelled: Bool) -> Void

    init(
        title: String,
        url: String,
        cookieDomains: [String] = [],
        finishCookies: [String] = [],
        finishUrlPrefixes: [String] = [],
        finishButton: String? = nil,
        initialCookies: [[String: String]] = [],
        userAgent: String? = nil,
        onDone: @escaping (_ cookies: [(name: String, value: String, domain: String)], _ finalUrl: String, _ cancelled: Bool) -> Void
    ) {
        self.title = title
        self.url = url
        self.cookieDomains = cookieDomains
        self.finishCookies = finishCookies
        self.finishUrlPrefixes = finishUrlPrefixes
        self.finishButton = finishButton
        self.initialCookies = initialCookies
        self.userAgent = userAgent
        self.onDone = onDone
    }
}
