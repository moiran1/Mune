import SwiftUI
import WebKit
import CoreImage
import CoreImage.CIFilterBuiltins

/// 居中弹窗通用容器，统一 modalBg / modalScrim 令牌。
struct MuneCenteredModal<Content: View>: View {
    let title: String
    let onDismiss: () -> Void
    @ViewBuilder let content: () -> Content

    @Environment(\.munePalette) private var palette

    var body: some View {
        ZStack {
            palette.modalScrim
                .ignoresSafeArea()
                .onTapGesture(perform: onDismiss)

            VStack(spacing: 0) {
                HStack {
                    Text(title)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(palette.textPrimary)
                    Spacer()
                    Button(action: onDismiss) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 22))
                            .foregroundStyle(palette.textTertiary)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 14)

                Divider().opacity(0.25)

                content()
            }
            .frame(maxWidth: 460)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(palette.modalBg)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .stroke(palette.cardStroke, lineWidth: 1)
            )
            .padding(20)
        }
    }
}

/// 添加歌曲到歌单弹窗
struct PlaylistPickerModal: View {
    let song: Song
    let app: AppRuntime
    let onDismiss: () -> Void

    @State private var newName = ""
    @Environment(\.munePalette) private var palette

    var body: some View {
        MuneCenteredModal(title: "添加到歌单", onDismiss: onDismiss) {
            VStack(spacing: 12) {
                HStack(spacing: 8) {
                    TextField("新建本地歌单名称", text: $newName)
                        .textFieldStyle(.roundedBorder)
                    Button("创建并加入") {
                        let title = newName.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !title.isEmpty else { return }
                        app.createLocalPlaylist(title: title)
                        if let created = app.localPlaylists.first {
                            app.addSong(song, toPlaylistId: created.id)
                        }
                        onDismiss()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(palette.accent)
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)

                ScrollView {
                    LazyVStack(spacing: 6) {
                        Button {
                            if !app.isLiked(song) { app.toggleLike(song) }
                            onDismiss()
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "heart.fill")
                                    .foregroundStyle(palette.accent)
                                    .frame(width: 36, height: 36)
                                    .background(RoundedRectangle(cornerRadius: 8).fill(palette.accentSoft))
                                Text("我喜欢的音乐")
                                    .foregroundStyle(palette.textPrimary)
                                Spacer()
                                Text("\(app.likedSongs.count) 首")
                                    .font(.caption)
                                    .foregroundStyle(palette.textSecondary)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                        }
                        .buttonStyle(.plain)

                        ForEach(app.localPlaylists) { pl in
                            Button {
                                app.addSong(song, toPlaylistId: pl.id)
                                onDismiss()
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "music.note.list")
                                        .foregroundStyle(palette.textSecondary)
                                        .frame(width: 36, height: 36)
                                        .background(RoundedRectangle(cornerRadius: 8).fill(palette.surfaceElevated))
                                    Text(pl.title)
                                        .foregroundStyle(palette.textPrimary)
                                    Spacer()
                                    Text("\(pl.songs.count) 首")
                                        .font(.caption)
                                        .foregroundStyle(palette.textSecondary)
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 8)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.bottom, 14)
                }
                .frame(maxHeight: 280)
            }
        }
    }
}

/// 全站统一歌曲更多操作菜单（对齐鸿蒙版：下一首、红心、加歌单、下载、查看歌手、查看专辑、不感兴趣）
struct SongActionModal: View {
    let song: Song
    let app: AppRuntime
    let onDismiss: () -> Void

    @Environment(\.munePalette) private var palette

    var body: some View {
        let liked = app.isLiked(song)
        let firstArtist = song.artists.first { ($0.id?.isEmpty == false) || !$0.name.isEmpty }
        let albumId = song.album?.id
        let albumName = song.album?.name ?? ""

        MuneCenteredModal(title: "歌曲操作", onDismiss: onDismiss) {
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    MuneArtwork(urlString: song.coverUrl, size: 48, cornerRadius: 10)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(song.title)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(palette.textPrimary)
                            .lineLimit(1)
                        HStack(spacing: 6) {
                            MunePlatformBadge(provider: song.provider)
                            Text(song.artistText.isEmpty ? "未知歌手" : song.artistText)
                                .font(.caption)
                                .foregroundStyle(palette.textSecondary)
                                .lineLimit(1)
                        }
                    }
                    Spacer()
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 12)

                Divider().opacity(0.22)

                VStack(spacing: 2) {
                    actionRow(icon: "text.line.first.and.arrowtriangle.forward", title: "下一首播放") {
                        app.player.enqueueNext(song)
                        onDismiss()
                    }
                    actionRow(icon: liked ? "heart.fill" : "heart", title: liked ? "取消喜欢" : "我喜欢", tint: liked ? palette.accent : nil) {
                        app.toggleLike(song)
                        onDismiss()
                    }
                    actionRow(icon: "plus.rectangle.on.folder", title: "添加到歌单") {
                        onDismiss()
                        app.playlistPickerSong = song
                    }
                    actionRow(icon: "arrow.down.circle", title: "下载到本地") {
                        app.downloadSong(song)
                        onDismiss()
                    }
                    if let artist = firstArtist {
                        actionRow(icon: "person.circle", title: "查看歌手：\(artist.name)") {
                            onDismiss()
                            app.showNowPlaying = false
                            if let aid = artist.id, !aid.isEmpty {
                                app.pushDetail(.artist(Artist(id: aid, provider: song.provider, name: artist.name, coverUrl: artist.coverUrl)))
                            } else {
                                Task {
                                    if let plat = app.pluginManager.platform(for: song.provider) {
                                        let hits = await plat.searchArtists(artist.name, limit: 3)
                                        if let hit = hits.first {
                                            await MainActor.run { app.pushDetail(.artist(hit)) }
                                            return
                                        }
                                    }
                                    app.showToast("未找到该歌手详情")
                                }
                            }
                        }
                    }
                    if let aid = albumId, !aid.isEmpty, !albumName.isEmpty {
                        actionRow(icon: "square.stack", title: "查看专辑：\(albumName)") {
                            onDismiss()
                            app.showNowPlaying = false
                            app.pushDetail(.album(Album(id: aid, provider: song.provider, title: albumName, coverUrl: song.coverUrl, artists: song.artists)))
                        }
                    }
                    actionRow(icon: "hand.thumbsdown", title: "不感兴趣（不再推荐）", tint: palette.warning) {
                        app.dislikeSong(song)
                        onDismiss()
                    }
                }
                .padding(.vertical, 8)
            }
        }
    }

    private func actionRow(icon: String, title: String, tint: Color? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.system(size: 17))
                    .foregroundStyle(tint ?? palette.textPrimary)
                    .frame(width: 26)
                Text(title)
                    .font(.system(size: 15))
                    .foregroundStyle(tint ?? palette.textPrimary)
                    .lineLimit(1)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(palette.textTertiary)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 11)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// 推荐口味与歌单设置弹窗（3 分段 Tab：数据源 / 歌单精细控制 / 召回平台）
struct TasteSettingsModal: View {
    let app: AppRuntime
    let onDismiss: () -> Void
    var onSaved: (() -> Void)? = nil

    @State private var draft: TastePreferenceConfig
    @State private var activeTab = 0
    @State private var platformPlaylists: [Playlist] = []
    @State private var platformLoading = false
    @State private var expandedProviders = Set<String>()
    @Environment(\.munePalette) private var palette

    init(app: AppRuntime, onDismiss: @escaping () -> Void, onSaved: (() -> Void)? = nil) {
        self.app = app
        self.onDismiss = onDismiss
        self.onSaved = onSaved
        _draft = State(initialValue: app.tasteConfig)
    }

    private var recallPlatforms: [ScriptPlatform] {
        app.pluginManager.activePlatforms.filter { $0.canSearch() }
    }

    private var groupedPlatformPlaylists: [(provider: String, items: [Playlist])] {
        var map: [String: [Playlist]] = [:]
        var order: [String] = []
        for pl in platformPlaylists {
            if map[pl.provider] == nil {
                map[pl.provider] = []
                order.append(pl.provider)
            }
            map[pl.provider]?.append(pl)
        }
        return order.map { ($0, map[$0] ?? []) }
    }

    var body: some View {
        MuneCenteredModal(title: "推荐口味与筛选设置", onDismiss: onDismiss) {
            VStack(spacing: 10) {
                Picker("", selection: $activeTab) {
                    Text("数据源").tag(0)
                    Text("歌单控制").tag(1)
                    Text("召回平台").tag(2)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.top, 10)

                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if activeTab == 0 {
                            sourceTabContent
                        } else if activeTab == 1 {
                            playlistControlTabContent
                        } else {
                            recallPlatformTabContent
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 8)
                }
                .frame(maxHeight: 360)

                Text(LocalTasteRecommender.formatSummary(
                    config: draft,
                    localPlaylistCount: app.localPlaylists.count,
                    platformPlaylistCount: platformPlaylists.count,
                    recallPlatformCount: recallPlatforms.count
                ))
                .font(.caption2)
                .foregroundStyle(palette.textSecondary)
                .lineLimit(2)
                .padding(.horizontal, 16)

                HStack(spacing: 10) {
                    Button("恢复默认") {
                        draft = TastePreferenceConfig()
                    }
                    .buttonStyle(.bordered)
                    Spacer()
                    Button("保存并刷新") {
                        app.saveTasteConfig(draft)
                        app.showToast("已保存推荐口味设置")
                        onSaved?()
                        onDismiss()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(palette.accent)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 14)
            }
        }
        .task {
            await loadPlatformPlaylists()
        }
    }

    private var sourceTabContent: some View {
        let inferred = LocalTasteRecommender.inferPreset(from: draft)
        return VStack(alignment: .leading, spacing: 12) {
            Text("快捷模式")
                .font(.subheadline.bold())
                .foregroundStyle(palette.textSecondary)
            HStack(spacing: 8) {
                ForEach(TastePresetMode.allCases) { mode in
                    let active = inferred == mode
                    Button {
                        draft = LocalTasteRecommender.config(for: mode, current: draft)
                    } label: {
                        Text(mode.label)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(active ? .white : palette.textPrimary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(Capsule().fill(active ? palette.accent : palette.surfaceElevated))
                    }
                    .buttonStyle(.plain)
                }
            }

            Divider().opacity(0.25)
            Toggle("参考本地「我喜欢」（\(app.likedSongs.count) 首）", isOn: $draft.includeLocalLiked)
            Toggle("去重本地「我喜欢」", isOn: $draft.dedupLocalLiked)
            Divider().opacity(0.25)
            Toggle("参考已登录平台红心", isOn: $draft.includePlatformLiked)
            Toggle("去重已登录平台红心", isOn: $draft.dedupPlatformLiked)
            Divider().opacity(0.25)
            Toggle("参考听歌统计高频艺人", isOn: $draft.useListeningStats)
        }
        .font(.subheadline)
    }

    private var playlistControlTabContent: some View {
        let allLocalIds = app.localPlaylists.map(\.id)
        let allPlatKeys = platformPlaylists.map(\.stableKey)
        return VStack(alignment: .leading, spacing: 12) {
            Text("本地歌单（左参考 / 右去重）")
                .font(.subheadline.bold())
                .foregroundStyle(palette.textSecondary)
            if app.localPlaylists.isEmpty {
                Text("暂无本地歌单").font(.caption).foregroundStyle(palette.textTertiary)
            } else {
                ForEach(app.localPlaylists) { pl in
                    let seedOn = LocalTasteRecommender.isItemSelected(mode: draft.localPlaylistSeedMode, selectedIds: draft.selectedLocalSeedPlaylistIds, itemId: pl.id)
                    let dedupOn = LocalTasteRecommender.isItemSelected(mode: draft.localPlaylistDedupMode, selectedIds: draft.selectedLocalDedupPlaylistIds, itemId: pl.id)
                    HStack(spacing: 8) {
                        Text(pl.title).font(.caption).foregroundStyle(palette.textPrimary).lineLimit(1)
                        Spacer()
                        chipToggle("参考", active: seedOn) {
                            let res = LocalTasteRecommender.toggleSelection(currentMode: draft.localPlaylistSeedMode, currentIds: draft.selectedLocalSeedPlaylistIds, allIds: allLocalIds, togglingId: pl.id, enabled: !seedOn)
                            draft.localPlaylistSeedMode = res.mode
                            draft.selectedLocalSeedPlaylistIds = res.ids
                        }
                        chipToggle("去重", active: dedupOn) {
                            let res = LocalTasteRecommender.toggleSelection(currentMode: draft.localPlaylistDedupMode, currentIds: draft.selectedLocalDedupPlaylistIds, allIds: allLocalIds, togglingId: pl.id, enabled: !dedupOn)
                            draft.localPlaylistDedupMode = res.mode
                            draft.selectedLocalDedupPlaylistIds = res.ids
                        }
                    }
                }
            }

            Divider().opacity(0.25)
            Text("平台歌单（按平台折叠）")
                .font(.subheadline.bold())
                .foregroundStyle(palette.textSecondary)
            if platformLoading {
                ProgressView("正在拉取已登录平台歌单…").font(.caption)
            } else if groupedPlatformPlaylists.isEmpty {
                Text("暂无已登录平台歌单").font(.caption).foregroundStyle(palette.textTertiary)
            } else {
                ForEach(groupedPlatformPlaylists, id: \.provider) { group in
                    let expanded = expandedProviders.contains(group.provider)
                    DisclosureGroup(
                        isExpanded: Binding(
                            get: { expanded },
                            set: { on in
                                if on { expandedProviders.insert(group.provider) }
                                else { expandedProviders.remove(group.provider) }
                            }
                        )
                    ) {
                        ForEach(group.items) { pl in
                            let seedOn = LocalTasteRecommender.isItemSelected(mode: draft.platformPlaylistSeedMode, selectedIds: draft.selectedPlatformSeedPlaylistKeys, itemId: pl.stableKey)
                            let dedupOn = LocalTasteRecommender.isItemSelected(mode: draft.platformPlaylistDedupMode, selectedIds: draft.selectedPlatformDedupPlaylistKeys, itemId: pl.stableKey)
                            HStack(spacing: 8) {
                                Text(pl.title).font(.caption).foregroundStyle(palette.textPrimary).lineLimit(1)
                                Spacer()
                                chipToggle("参考", active: seedOn) {
                                    let res = LocalTasteRecommender.toggleSelection(currentMode: draft.platformPlaylistSeedMode, currentIds: draft.selectedPlatformSeedPlaylistKeys, allIds: allPlatKeys, togglingId: pl.stableKey, enabled: !seedOn)
                                    draft.platformPlaylistSeedMode = res.mode
                                    draft.selectedPlatformSeedPlaylistKeys = res.ids
                                }
                                chipToggle("去重", active: dedupOn) {
                                    let res = LocalTasteRecommender.toggleSelection(currentMode: draft.platformPlaylistDedupMode, currentIds: draft.selectedPlatformDedupPlaylistKeys, allIds: allPlatKeys, togglingId: pl.stableKey, enabled: !dedupOn)
                                    draft.platformPlaylistDedupMode = res.mode
                                    draft.selectedPlatformDedupPlaylistKeys = res.ids
                                }
                            }
                            .padding(.vertical, 3)
                        }
                    } label: {
                        HStack(spacing: 6) {
                            MunePlatformBadge(provider: group.provider)
                            Text("\(PlatformBrandHelper.displayName(for: group.provider))（\(group.items.count)）")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(palette.textPrimary)
                        }
                    }
                }
            }
        }
    }

    private var recallPlatformTabContent: some View {
        let allIds = recallPlatforms.map(\.sourceId)
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("召回来源平台")
                    .font(.subheadline.bold())
                    .foregroundStyle(palette.textSecondary)
                Spacer()
                Button("全选") {
                    draft.recallPlatformMode = "all"
                    draft.selectedRecallPlatformIds = []
                }
                .font(.caption)
            }
            if recallPlatforms.isEmpty {
                Text("请先在「设置 → 插件」中启用支持搜索的平台插件。")
                    .font(.caption)
                    .foregroundStyle(palette.textTertiary)
            } else {
                ForEach(recallPlatforms, id: \.sourceId) { plat in
                    let on = LocalTasteRecommender.isItemSelected(mode: draft.recallPlatformMode, selectedIds: draft.selectedRecallPlatformIds, itemId: plat.sourceId)
                    Button {
                        let res = LocalTasteRecommender.toggleSelection(currentMode: draft.recallPlatformMode, currentIds: draft.selectedRecallPlatformIds, allIds: allIds, togglingId: plat.sourceId, enabled: !on)
                        draft.recallPlatformMode = res.mode
                        draft.selectedRecallPlatformIds = res.ids
                    } label: {
                        HStack {
                            MunePlatformBadge(provider: plat.sourceId)
                            Text(PlatformBrandHelper.displayName(for: plat.sourceId))
                                .font(.subheadline)
                                .foregroundStyle(palette.textPrimary)
                            Spacer()
                            Image(systemName: on ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(on ? palette.accent : palette.textTertiary)
                        }
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 10).fill(palette.surfaceElevated))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func chipToggle(_ label: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.caption2.bold())
                .foregroundStyle(active ? .white : palette.textSecondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Capsule().fill(active ? palette.accent : palette.surfaceElevated))
        }
        .buttonStyle(.plain)
    }

    private func loadPlatformPlaylists() async {
        let eligible = app.pluginManager.activePlatforms.filter { $0.hasMember("library@1", "getUserPlaylists") }
        guard !eligible.isEmpty else { return }
        platformLoading = true
        var list: [Playlist] = []
        for plat in eligible {
            let pls = await plat.getUserPlaylists()
            list.append(contentsOf: pls)
        }
        platformPlaylists = list
        platformLoading = false
    }
}

/// 不感兴趣歌曲管理弹窗
struct DislikedSongsModal: View {
    let app: AppRuntime
    let onDismiss: () -> Void

    @Environment(\.munePalette) private var palette

    var body: some View {
        MuneCenteredModal(title: "不感兴趣的歌曲", onDismiss: onDismiss) {
            if app.dislikedSongs.isEmpty {
                Text("暂无屏蔽记录")
                    .foregroundStyle(palette.textSecondary)
                    .padding(32)
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(app.dislikedSongs) { item in
                            HStack(spacing: 10) {
                                MuneArtwork(urlString: item.coverUrl, size: 40, cornerRadius: 8)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.title)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(palette.textPrimary)
                                        .lineLimit(1)
                                    Text(item.artists.joined(separator: " / "))
                                        .font(.caption)
                                        .foregroundStyle(palette.textSecondary)
                                        .lineLimit(1)
                                }
                                Spacer()
                                Button("恢复") {
                                    app.restoreDisliked(key: item.key)
                                }
                                .font(.caption.weight(.semibold))
                                .buttonStyle(.bordered)
                            }
                            .padding(.horizontal, 16)
                        }
                    }
                    .padding(.vertical, 12)
                }
                .frame(maxHeight: 360)
            }
        }
    }
}

/// 1:1 对齐鸿蒙 `SourceSwitcherSheet.ets` 的交互式换源弹窗：
/// - 顶部横向平台标签栏（智能推荐 / 各可用平台检索状态 / 自定义音源就绪数）
/// - 打开立即并发检索（并发度 3）并增量回填「智能推荐」
/// - 支持跨平台 LX 联动（Apple Music 等非 LX 平台曲目也可通过匹配 ID 一键切换 LX 完整源）
/// - 候选卡片展示 44x44 封面、副标题、彩色状态胶囊、音质标识与时长
/// - 原子切源：成功接续进度关闭；失败原曲不断音并原地标红原因
struct SourceSwitcherModal: View {
    let app: AppRuntime
    let player: PlayerController
    let onDismiss: () -> Void

    private static let tabSmartId = "__smart__"
    private static let tabLxId = "__lx__"
    private static let maxConcurrency = 3

    private struct SwitchTabItem: Identifiable, Hashable {
        let id: String
        let label: String
    }

    @State private var tabs: [SwitchTabItem] = []
    @State private var selectedTab: String = "__smart__"
    @State private var byPlatform: [String: [AudioCandidate]] = [:]
    @State private var platformFetchState: [String: String] = [:] // loading | done | error
    @State private var platformFetchErrors: [String: String] = [:]
    @State private var failedReasons: [String: String] = [:]
    @State private var directCandidates: [AudioCandidate] = []
    @State private var lxCandidates: [AudioCandidate] = []
    @State private var platformOrder: [String] = []
    @State private var loading = false
    @State private var switchingId: String? = nil
    @State private var generation = 0
    @Environment(\.munePalette) private var palette

    private var currentSong: Song? { player.ui.currentSong }

    private var eligiblePlatforms: [ScriptPlatform] {
        app.pluginManager.activePlatforms.filter {
            $0.canAudio() && ($0.isForeignSongSource() || $0.canSearch())
        }
    }

    private var lxRuntimes: [LxRuntime] {
        app.pluginManager.activeLxRuntimes()
    }

    private var visibleItems: [AudioCandidate] {
        if selectedTab == Self.tabSmartId {
            return SourceSwitcher.buildSmartRecommendations(
                byPlatform: byPlatform,
                directCandidates: directCandidates,
                platformOrder: platformOrder,
                maxPerPlatform: 4,
                tierResolver: { c in resolveReadinessTier(for: c) }
            )
        }
        if selectedTab == Self.tabLxId {
            return lxCandidates
        }
        return byPlatform[selectedTab] ?? []
    }

    var body: some View {
        ZStack {
            palette.modalScrim
                .ignoresSafeArea()
                .onTapGesture(perform: onDismiss)

            VStack(spacing: 12) {
                // 标题栏
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("切换歌曲平台")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(palette.textPrimary)
                        if let song = currentSong {
                            let curSrc = player.ui.activeSourceLabel.isEmpty
                                ? PlatformBrandHelper.displayName(for: song.provider)
                                : player.ui.activeSourceLabel
                            Text("\(song.title) · \(song.artistText)（当前：\(curSrc)）")
                                .font(.caption)
                                .foregroundStyle(palette.textSecondary)
                                .lineLimit(1)
                        }
                    }
                    Spacer()
                    Button(action: onDismiss) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 22))
                            .foregroundStyle(palette.textTertiary)
                    }
                    .buttonStyle(.plain)
                }

                // 横向平台标签栏
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(tabs) { tab in
                            let active = selectedTab == tab.id
                            let isErr = platformFetchState[tab.id] == "error"
                            Button {
                                selectedTab = tab.id
                            } label: {
                                Text(tabDisplayLabel(tab))
                                    .font(.system(size: 12, weight: active ? .semibold : .regular))
                                    .foregroundStyle(active ? .white : (isErr ? palette.warning : palette.textSecondary))
                                    .padding(.horizontal, 13)
                                    .padding(.vertical, 7)
                                    .background(
                                        Capsule().fill(active ? palette.accent : palette.surfaceElevated)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(height: 34)

                // 候选列表主体
                let items = visibleItems
                if items.isEmpty {
                    VStack(spacing: 12) {
                        if loading {
                            ProgressView()
                            Text("正在并发检索各平台可用音源…")
                                .font(.subheadline)
                                .foregroundStyle(palette.textSecondary)
                        } else {
                            let err = platformFetchErrors[selectedTab]
                            Text(err.map { "检索失败：\($0)" } ?? "未找到匹配的候选音源")
                                .font(.subheadline)
                                .foregroundStyle(err != nil ? palette.warning : palette.textSecondary)
                                .multilineTextAlignment(.center)
                            Button("重新搜索") {
                                initTabsAndLoad()
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 8) {
                            ForEach(items) { item in
                                candidateCard(item)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }

                if loading && !items.isEmpty {
                    Text("正在继续检索更多平台…")
                        .font(.caption2)
                        .foregroundStyle(palette.textTertiary)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(16)
            .frame(maxWidth: 520)
            .frame(height: 520)
            .background(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(palette.modalBg)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .stroke(palette.cardStroke, lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.45), radius: 28, y: 10)
            .padding(16)
        }
        .onAppear {
            initTabsAndLoad()
        }
    }

    private func candidateCard(_ item: AudioCandidate) -> some View {
        let failedReason = failedReasons[item.id]
        let isSwitching = switchingId == item.id
        let status = candidateStatus(item, failedReason: failedReason)

        return Button {
            guard switchingId == nil else { return }
            handleSelect(item)
        } label: {
            HStack(spacing: 10) {
                MuneArtwork(urlString: item.song.coverUrl, size: 44, cornerRadius: 8)

                VStack(alignment: .leading, spacing: 3) {
                    Text(item.kind == .lxSource ? item.sourceLabel : item.song.title)
                        .font(.system(size: 14, weight: item.isCurrentPlaying ? .bold : .medium))
                        .foregroundStyle(item.isCurrentPlaying ? palette.accent : palette.textPrimary)
                        .lineLimit(1)

                    Text(candidateSubtitle(item))
                        .font(.system(size: 11))
                        .foregroundStyle(palette.textSecondary)
                        .lineLimit(1)

                    Text(status.text)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(status.fg)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(RoundedRectangle(cornerRadius: 5).fill(status.bg))
                        .lineLimit(1)
                }
                Spacer(minLength: 4)

                VStack(alignment: .trailing, spacing: 4) {
                    HStack(spacing: 4) {
                        Text(item.badgeText)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(Color(hex: 0x64C7FF))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(RoundedRectangle(cornerRadius: 5).fill(Color(hex: 0x1B3444)))
                        if !item.qualityHint.isEmpty {
                            Text(item.qualityHint)
                                .font(.system(size: 10))
                                .foregroundStyle(palette.textSecondary)
                        }
                    }
                    if isSwitching {
                        ProgressView().scaleEffect(0.75)
                    } else {
                        Text(item.durationMs > 0 ? TimeFormatHelper.formatMs(item.durationMs) : "--:--")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(item.isCurrentPlaying ? palette.accent : palette.textTertiary)
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(item.isCurrentPlaying ? palette.accentSoft : palette.surfaceElevated)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(
                        failedReason != nil ? palette.danger.opacity(0.65)
                            : (item.isCurrentPlaying ? palette.accent.opacity(0.7) : palette.cardStroke),
                        lineWidth: 0.9
                    )
            )
        }
        .buttonStyle(.plain)
    }

    private func candidateSubtitle(_ item: AudioCandidate) -> String {
        if item.kind == .foreignPlatform {
            return "\(item.song.artistText) · 外源直解聚合"
        }
        if item.kind == .lxSource {
            if let backing = item.backingSong {
                return "通过 \(PlatformBrandHelper.shortName(for: backing.provider)) 同曲驱动 · 洛雪自定义音源"
            }
            return "洛雪自定义音源脚本"
        }
        let alb = item.song.album?.name.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return alb.isEmpty ? item.song.artistText : "\(item.song.artistText) · \(alb)"
    }

    private func tabDisplayLabel(_ tab: SwitchTabItem) -> String {
        if tab.id == Self.tabSmartId {
            return loading ? "\(tab.label)…" : "\(tab.label) (\(visibleItems.count))"
        }
        if tab.id == Self.tabLxId {
            let ready = lxCandidates.filter { cand in
                lxRuntimes.first(where: { $0.id == cand.sourceId })?.isReady == true
            }.count
            return "\(tab.label) (\(ready)/\(lxCandidates.count))"
        }
        switch platformFetchState[tab.id] {
        case "loading": return "\(tab.label)…"
        case "error": return "\(tab.label) (!)"
        case "done": return "\(tab.label) (\(byPlatform[tab.id]?.count ?? 0))"
        default: return tab.label
        }
    }

    private func candidateStatus(_ item: AudioCandidate, failedReason: String?) -> (text: String, fg: Color, bg: Color) {
        if let reason = failedReason {
            let short = reason.count > 22 ? String(reason.prefix(22)) + "…" : reason
            return ("不可用 · \(short)", palette.danger, palette.danger.opacity(0.16))
        }
        if item.isCurrentPlaying {
            return ("当前播放", palette.accent, palette.accentSoft)
        }
        if item.kind == .foreignPlatform {
            return ("外源 · 就绪", palette.success, palette.success.opacity(0.16))
        }
        if item.kind == .lxSource {
            let ready = lxRuntimes.first(where: { $0.id == item.sourceId })?.isReady == true
            return ready
                ? ("LX · 就绪", palette.success, palette.success.opacity(0.16))
                : ("LX · 异常", palette.warning, palette.warning.opacity(0.16))
        }
        let plat = app.pluginManager.platform(for: item.sourceId)
        let hasAuth = plat?.canLogin() == true
        let loggedIn = app.accounts.contains { $0.provider == item.sourceId }
        if hasAuth {
            return loggedIn
                ? ("已登录", palette.success, palette.success.opacity(0.16))
                : ("未登录", palette.textSecondary, palette.surface)
        }
        return plat != nil
            ? ("就绪", Color(hex: 0x64C7FF), Color(hex: 0x1B3444))
            : ("未运行", palette.warning, palette.warning.opacity(0.16))
    }

    private func resolveReadinessTier(for item: AudioCandidate) -> Int {
        let failed = failedReasons[item.id] != nil
        if item.kind == .lxSource {
            let ready = lxRuntimes.first(where: { $0.id == item.sourceId })?.isReady == true
            return SourceSwitcher.computeCandidateReadinessTier(
                kind: .lxSource,
                isCurrentPlaying: item.isCurrentPlaying,
                isFailed: failed,
                isActive: ready,
                hasAuth: false,
                loggedIn: false
            )
        }
        let plat = app.pluginManager.platform(for: item.sourceId)
        let hasAuth = plat?.canLogin() == true
        let loggedIn = app.accounts.contains { $0.provider == item.sourceId }
        return SourceSwitcher.computeCandidateReadinessTier(
            kind: item.kind,
            isCurrentPlaying: item.isCurrentPlaying,
            isFailed: failed,
            isActive: plat != nil,
            hasAuth: hasAuth,
            loggedIn: loggedIn
        )
    }

    private func initTabsAndLoad() {
        guard let song = currentSong else { return }
        generation += 1
        let gen = generation
        byPlatform = [:]
        platformFetchState = [:]
        platformFetchErrors = [:]
        failedReasons = [:]
        directCandidates = []
        lxCandidates = []

        let platforms = eligiblePlatforms
        platformOrder = platforms.map(\.sourceId)
        var builtTabs: [SwitchTabItem] = [SwitchTabItem(id: Self.tabSmartId, label: "智能推荐")]
        for plat in platforms {
            builtTabs.append(SwitchTabItem(id: plat.sourceId, label: PlatformBrandHelper.shortName(for: plat.sourceId)))
        }

        // 先构建原平台直连 LX 候选
        let directLx = SourceSwitcher.buildLxCandidates(
            reference: song,
            lxRuntimes: lxRuntimes,
            desiredQuality: player.ui.desiredQuality,
            activeSourceLabel: player.ui.activeSourceLabel
        )
        lxCandidates = directLx
        directCandidates = directLx
        if !lxRuntimes.isEmpty {
            builtTabs.append(SwitchTabItem(id: Self.tabLxId, label: "自定义音源"))
        }

        tabs = builtTabs
        selectedTab = Self.tabSmartId

        guard !platforms.isEmpty else {
            loading = false
            return
        }
        loading = true

        Task {
            let query = "\(song.title) \(song.artists.first?.name ?? "")".trimmingCharacters(in: .whitespaces)
            let qTag = SourceSwitcher.shortQualityTag(player.ui.desiredQuality)
            let desiredQ = player.ui.desiredQuality
            let activeLabel = player.ui.activeSourceLabel

            // 限制并发度为 3，边返回边增量回填
            var idx = 0
            while idx < platforms.count {
                let end = min(platforms.count, idx + Self.maxConcurrency)
                let slice = Array(platforms[idx..<end])
                idx = end

                for p in slice {
                    platformFetchState[p.sourceId] = "loading"
                }

                await withTaskGroup(of: (String, [AudioCandidate], String?).self) { group in
                    for plat in slice {
                        group.addTask {
                            if plat.isForeignSongSource() {
                                let cand = AudioCandidate(
                                    id: "foreign:\(plat.sourceId)",
                                    kind: .foreignPlatform,
                                    sourceId: plat.sourceId,
                                    sourceLabel: plat.displayName,
                                    isLx: false,
                                    song: song,
                                    quality: desiredQ,
                                    matchScore: 140,
                                    badgeText: PlatformBrandHelper.shortName(for: plat.sourceId),
                                    qualityHint: "外源聚合",
                                    durationMs: song.durationMs,
                                    isCurrentPlaying: activeLabel.contains(plat.displayName)
                                )
                                return (plat.sourceId, [cand], nil)
                            }
                            let hits = (await SourceSwitcher.withOptionalTimeout(6.0) {
                                await plat.searchSongs(query, limit: 8)
                            }) ?? []
                            var list: [AudioCandidate] = []
                            var hasSelf = false
                            for hit in hits {
                                if plat.sourceId == song.provider && hit.id == song.id {
                                    hasSelf = true
                                }
                                let active = activeLabel.contains(plat.displayName) && hit.id == song.id
                                let sc = SourceSwitcher.scoreCandidateMatch(reference: song, candidate: hit)
                                list.append(AudioCandidate(
                                    id: "ps:\(plat.sourceId):\(hit.id)",
                                    kind: .platformSong,
                                    sourceId: plat.sourceId,
                                    sourceLabel: plat.displayName,
                                    isLx: false,
                                    song: hit,
                                    quality: desiredQ,
                                    matchScore: sc,
                                    badgeText: PlatformBrandHelper.shortName(for: plat.sourceId),
                                    qualityHint: qTag,
                                    durationMs: hit.durationMs,
                                    isCurrentPlaying: active
                                ))
                            }
                            if plat.sourceId == song.provider && !hasSelf {
                                list.append(AudioCandidate(
                                    id: "ps:\(plat.sourceId):\(song.id)",
                                    kind: .platformSong,
                                    sourceId: plat.sourceId,
                                    sourceLabel: plat.displayName,
                                    isLx: false,
                                    song: song,
                                    quality: desiredQ,
                                    matchScore: SourceSwitcher.scoreCandidateMatch(reference: song, candidate: song),
                                    badgeText: PlatformBrandHelper.shortName(for: plat.sourceId),
                                    qualityHint: qTag,
                                    durationMs: song.durationMs,
                                    isCurrentPlaying: activeLabel.contains(plat.displayName)
                                ))
                            }
                            list.sort { a, b in
                                if a.isCurrentPlaying != b.isCurrentPlaying { return a.isCurrentPlaying }
                                return a.matchScore > b.matchScore
                            }
                            return (plat.sourceId, list, nil)
                        }
                    }
                    for await (sid, items, err) in group {
                        guard gen == generation else { return }
                        byPlatform[sid] = items
                        if let err = err {
                            platformFetchState[sid] = "error"
                            platformFetchErrors[sid] = err
                        } else {
                            platformFetchState[sid] = "done"
                            // 跨平台匹配缓存 + 若该平台高分匹配成功且 LX 支持，动态补充跨平台 LX 候选
                            if let top = items.first, top.kind == .platformSong, top.matchScore >= 85, top.song.provider != song.provider {
                                player.putCachedMatch(sourceId: sid, songKey: song.stableKey, matched: top.song)
                                let crossLx = SourceSwitcher.buildLxCandidates(
                                    reference: song,
                                    lxRuntimes: lxRuntimes,
                                    desiredQuality: desiredQ,
                                    activeSourceLabel: activeLabel,
                                    backingSong: top.song
                                )
                                for c in crossLx where !lxCandidates.contains(where: { $0.id == c.id }) {
                                    lxCandidates.append(c)
                                    directCandidates.append(c)
                                }
                            }
                            for c in items where c.kind == .foreignPlatform && !directCandidates.contains(where: { $0.id == c.id }) {
                                directCandidates.append(c)
                            }
                        }
                    }
                }
            }
            guard gen == generation else { return }
            loading = false
        }
    }

    private func handleSelect(_ item: AudioCandidate) {
        switchingId = item.id
        Task {
            let res = await player.switchToCandidateDetailed(item)
            await MainActor.run {
                switchingId = nil
                if res.ok {
                    failedReasons.removeValue(forKey: item.id)
                    app.showToast("已切换音源：\(item.sourceLabel)")
                    onDismiss()
                } else {
                    failedReasons[item.id] = res.errorMessage ?? "解析失败"
                    app.showToast("切换失败：\(res.errorMessage ?? "解析失败")")
                }
            }
        }
    }
}

/// 平台扫码 / 短信 / 网页登录弹窗（完整支持 qr.url 渲染、qrChannels 切换、标准 confirmed 状态与容错轮询）
struct LoginModal: View {
    let provider: String
    let app: AppRuntime
    let onDismiss: () -> Void

    @State private var statusText = "请选择登录方式"
    @State private var qrImage: UIImage? = nil
    @State private var qrKey: String? = nil
    @State private var selectedChannelId: String = ""
    @State private var activeQrChannelId: String? = nil
    @State private var qrCreateTask: Task<Void, Never>? = nil
    @State private var pollTask: Task<Void, Never>? = nil
    @State private var showSmsMode = false
    @State private var phoneInput = ""
    @State private var smsCodeInput = ""
    @State private var smsCooldown = 0
    @State private var smsBusy = false
    @State private var qrLoading = false
    @Environment(\.munePalette) private var palette

    private static let ciContext = CIContext()

    var body: some View {
        let plat = app.pluginManager.platform(for: provider)
        let channels = plat?.getQrChannels() ?? []
        MuneCenteredModal(title: "登录 \(PlatformBrandHelper.displayName(for: provider))", onDismiss: {
            cleanupQr(plat)
            onDismiss()
        }) {
            VStack(spacing: 14) {
                if !showSmsMode && !channels.isEmpty {
                    Picker("扫码渠道", selection: $selectedChannelId) {
                        ForEach(channels) { ch in
                            Text(ch.name).tag(ch.id)
                        }
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: selectedChannelId) { _, newId in
                        if let plat = plat, plat.hasMember("auth@1", "createQr"), !newId.isEmpty {
                            startQr(plat, channelId: newId, force: false)
                        }
                    }
                }

                if !showSmsMode {
                    ZStack {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Color.white)
                            .frame(width: 204, height: 204)
                            .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
                        if let img = qrImage {
                            Image(uiImage: img)
                                .interpolation(.none)
                                .resizable()
                                .scaledToFit()
                                .frame(width: 184, height: 184)
                        } else if qrLoading {
                            ProgressView()
                                .tint(.gray)
                        } else {
                            Image(systemName: "qrcode")
                                .font(.system(size: 56))
                                .foregroundStyle(Color.gray.opacity(0.45))
                        }
                    }
                }

                Text(statusText)
                    .font(.subheadline)
                    .foregroundStyle(palette.textSecondary)
                    .multilineTextAlignment(.center)

                if showSmsMode, let plat = plat, plat.canSmsLogin() {
                    VStack(spacing: 10) {
                        HStack(spacing: 8) {
                            TextField("手机号", text: $phoneInput)
                                .keyboardType(.phonePad)
                                .textFieldStyle(.roundedBorder)
                            Button(smsCooldown > 0 ? "\(smsCooldown)s" : "发送验证码") {
                                sendSms(plat)
                            }
                            .buttonStyle(.bordered)
                            .disabled(smsCooldown > 0 || smsBusy || phoneInput.trimmingCharacters(in: .whitespaces).isEmpty)
                        }
                        TextField("短信验证码", text: $smsCodeInput)
                            .keyboardType(.numberPad)
                            .textFieldStyle(.roundedBorder)
                        Button("验证码登录") {
                            submitSms(plat)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(palette.accent)
                        .disabled(smsBusy || phoneInput.trimmingCharacters(in: .whitespaces).isEmpty || smsCodeInput.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }

                HStack(spacing: 10) {
                    if plat?.hasMember("auth@1", "createQr") == true {
                        Button(qrImage == nil ? "获取二维码" : "刷新二维码") {
                            showSmsMode = false
                            let chId = selectedChannelId.isEmpty ? channels.first?.id : selectedChannelId
                            startQr(plat!, channelId: chId, force: true)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(palette.accent)
                    }
                    if plat?.canSmsLogin() == true {
                        Button("短信登录") {
                            cleanupQr(plat)
                            qrImage = nil
                            showSmsMode = true
                            statusText = "请输入手机号获取验证码"
                        }
                        .buttonStyle(.bordered)
                    }
                    if plat?.hasMember("auth@1", "webLogin") == true || plat?.hasMember("auth@1", "login") == true {
                        Button("网页登录") {
                            cleanupQr(plat)
                            showSmsMode = false
                            startWeb(plat!)
                        }
                        .buttonStyle(.bordered)
                    }
                }
            }
            .padding(24)
            .onAppear {
                guard let plat = plat else {
                    statusText = "该平台插件未启用或不支持登录"
                    return
                }
                if selectedChannelId.isEmpty, let first = channels.first {
                    selectedChannelId = first.id
                }
                if plat.hasMember("auth@1", "createQr") {
                    startQr(plat, channelId: channels.first?.id, force: false)
                } else if plat.canSmsLogin() {
                    showSmsMode = true
                    statusText = "请输入手机号获取验证码"
                } else if plat.hasMember("auth@1", "webLogin") || plat.hasMember("auth@1", "login") {
                    statusText = "点击「网页登录」前往平台页面登录"
                }
            }
            .onDisappear {
                cleanupQr(plat)
            }
        }
    }

    private func cleanupQr(_ plat: ScriptPlatform?) {
        qrCreateTask?.cancel()
        qrCreateTask = nil
        pollTask?.cancel()
        pollTask = nil
        activeQrChannelId = nil
        if let key = qrKey, !key.isEmpty, let plat = plat {
            qrKey = nil
            Task { await plat.cancelQr(key: key) }
        }
    }

    private static func renderQrImage(from qr: QrCreateResult) -> UIImage? {
        if !qr.imageBase64.isEmpty {
            var rawB64 = qr.imageBase64.trimmingCharacters(in: .whitespacesAndNewlines)
            if let range = rawB64.range(of: "base64,") {
                rawB64 = String(rawB64[range.upperBound...])
            }
            rawB64 = rawB64
                .replacingOccurrences(of: "\r", with: "")
                .replacingOccurrences(of: "\n", with: "")
                .replacingOccurrences(of: " ", with: "")
            if let data = Data(base64Encoded: rawB64, options: .ignoreUnknownCharacters),
               let img = UIImage(data: data) {
                return img
            }
        }
        let content = qr.url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !content.isEmpty, let msgData = content.data(using: .utf8) else { return nil }
        let filter = CIFilter.qrCodeGenerator()
        filter.message = msgData
        filter.correctionLevel = "M"
        guard let outputImage = filter.outputImage else { return nil }
        let scaled = outputImage.transformed(by: CGAffineTransform(scaleX: 10, y: 10))
        guard let cgImage = ciContext.createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }

    private func sendSms(_ plat: ScriptPlatform) {
        let phone = phoneInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !phone.isEmpty else { return }
        smsBusy = true
        statusText = "正在发送验证码…"
        Task {
            do {
                try await plat.sendSmsCode(phone: phone)
                await MainActor.run {
                    smsBusy = false
                    smsCooldown = 60
                    statusText = "验证码已发送，请查收短信"
                }
                while await MainActor.run(body: { smsCooldown > 0 }) {
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                    await MainActor.run {
                        if smsCooldown > 0 { smsCooldown -= 1 }
                    }
                }
            } catch {
                await MainActor.run {
                    smsBusy = false
                    statusText = "发送失败：\(error.localizedDescription)"
                }
            }
        }
    }

    private func submitSms(_ plat: ScriptPlatform) {
        let phone = phoneInput.trimmingCharacters(in: .whitespacesAndNewlines)
        let code = smsCodeInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !phone.isEmpty, !code.isEmpty else { return }
        smsBusy = true
        statusText = "正在验证登录…"
        Task {
            do {
                let res = try await plat.loginBySms(phone: phone, code: code)
                let prof = await plat.getProfile(credentials: res.credentials)
                let json = PluginRuntime.toJsonString(res.credentials)
                await MainActor.run {
                    smsBusy = false
                    app.saveAccount(AccountRecord(
                        provider: provider,
                        nickname: prof?.nickname ?? res.nickname ?? PlatformBrandHelper.displayName(for: provider),
                        avatarUrl: prof?.avatarUrl ?? "",
                        userId: prof?.userId ?? "",
                        credentialsJson: json,
                        updatedAt: Int64(Date().timeIntervalSince1970 * 1000)
                    ))
                    app.showToast("登录成功")
                    onDismiss()
                }
            } catch {
                await MainActor.run {
                    smsBusy = false
                    statusText = "登录失败：\(error.localizedDescription)"
                }
            }
        }
    }

    private func startQr(_ plat: ScriptPlatform, channelId: String? = nil, force: Bool = false) {
        let normalizedChannel = channelId ?? ""
        if !force && activeQrChannelId == normalizedChannel && (qrCreateTask != nil || qrLoading || qrImage != nil) {
            return
        }
        cleanupQr(plat)
        activeQrChannelId = normalizedChannel
        qrImage = nil
        qrLoading = true
        statusText = "正在获取二维码…"
        qrCreateTask = Task {
            do {
                let qr = try await plat.createQr(channel: channelId)
                if Task.isCancelled { return }
                guard let img = Self.renderQrImage(from: qr) else {
                    await MainActor.run {
                        self.qrCreateTask = nil
                        self.qrLoading = false
                        self.statusText = "二维码生成失败（插件未提供有效 url 或 imageBase64）"
                    }
                    return
                }
                await MainActor.run {
                    self.qrCreateTask = nil
                    self.qrLoading = false
                    self.qrImage = img
                    self.qrKey = qr.key
                    self.statusText = qr.prompt.isEmpty ? "请使用对应 App 扫码确认" : qr.prompt
                }
                guard !qr.key.isEmpty else { return }
                pollTask = Task {
                    var consecutiveErrors = 0
                    while !Task.isCancelled {
                        try? await Task.sleep(nanoseconds: 2_500_000_000)
                        if Task.isCancelled { return }
                        let res = await plat.checkLogin(key: qr.key)
                        let st = res.status.lowercased()
                        if ScriptPlatform.isQrConfirmedStatus(st), let creds = res.credentials, !creds.isEmpty {
                            let prof = await plat.getProfile(credentials: creds)
                            let json = PluginRuntime.toJsonString(creds)
                            await MainActor.run {
                                self.qrKey = nil
                                app.saveAccount(AccountRecord(
                                    provider: provider,
                                    nickname: prof?.nickname ?? res.nickname ?? PlatformBrandHelper.displayName(for: provider),
                                    avatarUrl: prof?.avatarUrl ?? "",
                                    userId: prof?.userId ?? "",
                                    credentialsJson: json,
                                    updatedAt: Int64(Date().timeIntervalSince1970 * 1000)
                                ))
                                app.showToast("登录成功")
                                onDismiss()
                            }
                            return
                        } else if st == "scanned" {
                            consecutiveErrors = 0
                            await MainActor.run { self.statusText = res.message ?? "已扫码，请在手机上点击确认" }
                        } else if st == "waiting" {
                            consecutiveErrors = 0
                        } else if st == "expired" {
                            await MainActor.run { self.statusText = res.message ?? "二维码已过期，请点击刷新二维码" }
                            return
                        } else {
                            consecutiveErrors += 1
                            if consecutiveErrors >= 15 {
                                await MainActor.run { self.statusText = res.message ?? "轮询失败次数过多，请刷新重试" }
                                return
                            }
                        }
                    }
                }
            } catch {
                if Task.isCancelled { return }
                await MainActor.run {
                    self.qrCreateTask = nil
                    self.qrLoading = false
                    self.statusText = "获取二维码失败：\(error.localizedDescription)"
                }
            }
        }
    }

    private func startWeb(_ plat: ScriptPlatform) {
        statusText = "正在打开网页登录…"
        Task {
            do {
                let res = try await plat.webLogin()
                let prof = await plat.getProfile(credentials: res.credentials)
                let json = PluginRuntime.toJsonString(res.credentials)
                await MainActor.run {
                    app.saveAccount(AccountRecord(
                        provider: provider,
                        nickname: prof?.nickname ?? res.nickname ?? PlatformBrandHelper.displayName(for: provider),
                        avatarUrl: prof?.avatarUrl ?? "",
                        userId: prof?.userId ?? "",
                        credentialsJson: json,
                        updatedAt: Int64(Date().timeIntervalSince1970 * 1000)
                    ))
                    app.showToast("登录成功")
                    onDismiss()
                }
            } catch {
                await MainActor.run { self.statusText = "网页登录未完成：\(error.localizedDescription)" }
            }
        }
    }
}

/// 内嵌 WKWebView 网页登录控制器（对齐原版 Coda PluginWebSession：手动确认按钮 + Cookie 轮询 + urlPrefix 拦截 + 同窗打开新链接）
@MainActor
private final class WebLoginSessionController: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate {
    let request: WebSessionRequest
    let webView: WKWebView
    @Published var isLoading = true
    @Published var currentHost = ""

    private var finished = false
    private var cookieWatchTask: Task<Void, Never>?
    private let onComplete: ([(name: String, value: String, domain: String)], String, Bool) -> Void

    init(request: WebSessionRequest, onComplete: @escaping ([(name: String, value: String, domain: String)], String, Bool) -> Void) {
        self.request = request
        self.onComplete = onComplete
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .nonPersistent()
        self.webView = WKWebView(frame: .zero, configuration: cfg)
        super.init()
        if let ua = request.userAgent, !ua.isEmpty {
            webView.customUserAgent = ua
        }
        webView.navigationDelegate = self
        webView.uiDelegate = self
    }

    func start() {
        Task { @MainActor in
            let store = webView.configuration.websiteDataStore.httpCookieStore
            let defaultDomain = URL(string: request.url)?.host ?? ""
            for raw in request.initialCookies {
                guard let name = raw["name"], let value = raw["value"] else { continue }
                let props: [HTTPCookiePropertyKey: Any] = [
                    .name: name,
                    .value: value,
                    .path: raw["path"] ?? "/",
                    .domain: raw["domain"] ?? defaultDomain
                ]
                if let cookie = HTTPCookie(properties: props) {
                    await store.setCookie(cookie)
                }
            }
            if let url = URL(string: request.url) {
                webView.load(URLRequest(url: url))
            }
            startCookiePolling()
        }
    }

    func completeNow(at address: String? = nil) {
        guard !finished else { return }
        finished = true
        cookieWatchTask?.cancel()
        cookieWatchTask = nil
        webView.stopLoading()
        let finalUrl = address ?? webView.url?.absoluteString ?? request.url
        webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { [weak self] all in
            guard let self = self else { return }
            let matched: [HTTPCookie]
            if self.request.cookieDomains.isEmpty {
                matched = all
            } else {
                let filtered = all.filter { c in
                    let cd = CookieJar.normalizeDomain(c.domain)
                    return self.request.cookieDomains.contains {
                        CookieJar.domainMatches(host: cd, cookieDomain: CookieJar.normalizeDomain($0))
                    }
                }
                matched = filtered.isEmpty ? all : filtered
            }
            let tuples = matched.map { (name: $0.name, value: $0.value, domain: $0.domain) }
            Task { @MainActor in
                self.onComplete(tuples, finalUrl, false)
            }
        }
    }

    func cancel() {
        guard !finished else { return }
        finished = true
        cookieWatchTask?.cancel()
        cookieWatchTask = nil
        webView.stopLoading()
        onComplete([], request.url, true)
    }

    private func startCookiePolling() {
        guard !request.finishCookies.isEmpty else { return }
        cookieWatchTask?.cancel()
        cookieWatchTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 500_000_000)
                guard let self = self, !self.finished, !Task.isCancelled else { return }
                let all = await self.webView.configuration.websiteDataStore.httpCookieStore.allCookies()
                let hit = all.contains { cookie in
                    !cookie.value.isEmpty && self.request.finishCookies.contains(cookie.name)
                }
                if hit {
                    // 等待伴随 Cookie 一起写入完成
                    try? await Task.sleep(nanoseconds: 400_000_000)
                    guard !self.finished, !Task.isCancelled else { return }
                    self.completeNow()
                    return
                }
            }
        }
    }

    nonisolated func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        let address = navigationAction.request.url?.absoluteString ?? ""
        let matchedPrefix = await MainActor.run {
            self.request.finishUrlPrefixes.contains { !$0.isEmpty && (address.hasPrefix($0) || address.contains($0)) }
        }
        if matchedPrefix {
            await MainActor.run { self.completeNow(at: address) }
            return .cancel
        }
        return .allow
    }

    nonisolated func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        Task { @MainActor in
            self.currentHost = webView.url?.host ?? ""
            self.isLoading = true
        }
    }

    nonisolated func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        Task { @MainActor in
            self.currentHost = webView.url?.host ?? ""
            self.isLoading = false
        }
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if navigationAction.targetFrame == nil, let scheme = navigationAction.request.url?.scheme?.lowercased(), scheme == "http" || scheme == "https" {
            webView.load(navigationAction.request)
        }
        return nil
    }
}

/// 内嵌 WKWebView 网页登录 Sheet（含右上角「完成登录」确认按钮 + 自动抓取回传 Cookie）
struct WebLoginSheet: View {
    let request: WebSessionRequest
    let onDismiss: () -> Void

    @StateObject private var controller: WebLoginSessionController

    init(request: WebSessionRequest, onDismiss: @escaping () -> Void) {
        self.request = request
        self.onDismiss = onDismiss
        _controller = StateObject(wrappedValue: WebLoginSessionController(request: request) { cookies, finalUrl, cancelled in
            request.onDone(cookies, finalUrl, cancelled)
            onDismiss()
        })
    }

    var body: some View {
        let confirmTitle: String = {
            if let custom = request.finishButton?.trimmingCharacters(in: .whitespacesAndNewlines), !custom.isEmpty {
                return custom
            }
            return "完成登录"
        }()

        NavigationStack {
            WebLoginViewRepresentable(webView: controller.webView)
                .navigationTitle(request.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("取消") {
                            controller.cancel()
                        }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        HStack(spacing: 8) {
                            if controller.isLoading {
                                ProgressView().controlSize(.small)
                            }
                            Button(confirmTitle) {
                                controller.completeNow()
                            }
                            .bold()
                        }
                    }
                }
        }
        .interactiveDismissDisabled()
        .onAppear {
            controller.start()
        }
        .onDisappear {
            controller.cancel()
        }
    }
}

private struct WebLoginViewRepresentable: UIViewRepresentable {
    let webView: WKWebView

    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
