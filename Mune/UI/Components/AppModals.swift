import SwiftUI
import WebKit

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

/// 交互式换源弹窗
struct SourceSwitcherModal: View {
    let player: PlayerController
    let onDismiss: () -> Void

    @State private var loading = true
    @State private var candidates: [AudioCandidate] = []
    @State private var switchingId: String? = nil
    @Environment(\.munePalette) private var palette

    var body: some View {
        MuneCenteredModal(title: "切换播放音源", onDismiss: onDismiss) {
            if loading {
                VStack(spacing: 12) {
                    ProgressView()
                    Text("正在搜索全平台可用音源…")
                        .font(.subheadline)
                        .foregroundStyle(palette.textSecondary)
                }
                .padding(36)
            } else if candidates.isEmpty {
                Text("未找到其他可用候选源")
                    .foregroundStyle(palette.textSecondary)
                    .padding(36)
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(candidates) { c in
                            Button {
                                switchingId = c.id
                                Task {
                                    let ok = await player.switchToCandidate(c)
                                    await MainActor.run {
                                        switchingId = nil
                                        if ok { onDismiss() }
                                    }
                                }
                            } label: {
                                HStack(spacing: 10) {
                                    VStack(alignment: .leading, spacing: 3) {
                                        HStack(spacing: 6) {
                                            Text(c.sourceLabel)
                                                .font(.subheadline.weight(.semibold))
                                                .foregroundStyle(palette.textPrimary)
                                            Text("匹配 \(c.matchScore)%")
                                                .font(.caption2.bold())
                                                .foregroundStyle(c.matchScore >= 90 ? palette.success : palette.accent)
                                        }
                                        Text("\(c.song.title) · \(c.song.artistText)")
                                            .font(.caption)
                                            .foregroundStyle(palette.textSecondary)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    if switchingId == c.id {
                                        ProgressView().scaleEffect(0.8)
                                    } else {
                                        Image(systemName: "arrow.triangle.swap")
                                            .foregroundStyle(palette.accent)
                                    }
                                }
                                .padding(12)
                                .background(RoundedRectangle(cornerRadius: 12).fill(palette.surfaceElevated))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(16)
                }
                .frame(maxHeight: 380)
            }
        }
        .task {
            candidates = await player.findCandidatesForCurrent()
            loading = false
        }
    }
}

/// 平台扫码 / 网页登录弹窗
struct LoginModal: View {
    let provider: String
    let app: AppRuntime
    let onDismiss: () -> Void

    @State private var statusText = "请选择登录方式"
    @State private var qrImage: UIImage? = nil
    @State private var qrKey: String? = nil
    @State private var pollTask: Task<Void, Never>? = nil
    @Environment(\.munePalette) private var palette

    var body: some View {
        let plat = app.pluginManager.platform(for: provider)
        MuneCenteredModal(title: "登录 \(PlatformBrandHelper.displayName(for: provider))", onDismiss: {
            pollTask?.cancel()
            onDismiss()
        }) {
            VStack(spacing: 14) {
                if let img = qrImage {
                    Image(uiImage: img)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 190, height: 190)
                        .background(Color.white)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                }

                Text(statusText)
                    .font(.subheadline)
                    .foregroundStyle(palette.textSecondary)
                    .multilineTextAlignment(.center)

                HStack(spacing: 10) {
                    if plat?.hasMember("auth@1", "createQr") == true {
                        Button("扫码登录") { startQr(plat!) }
                            .buttonStyle(.borderedProminent)
                            .tint(palette.accent)
                    }
                    if plat?.hasMember("auth@1", "webLogin") == true || plat?.hasMember("auth@1", "login") == true {
                        Button("网页登录") { startWeb(plat!) }
                            .buttonStyle(.bordered)
                    }
                }
            }
            .padding(24)
        }
    }

    private func startQr(_ plat: ScriptPlatform) {
        pollTask?.cancel()
        statusText = "正在获取二维码…"
        Task {
            do {
                let qr = try await plat.createQr()
                if let data = Data(base64Encoded: qr.imageBase64.replacingOccurrences(of: "data:image/png;base64,", with: "")),
                   let img = UIImage(data: data) {
                    await MainActor.run {
                        self.qrImage = img
                        self.qrKey = qr.key
                        self.statusText = qr.prompt.isEmpty ? "请使用对应 App 扫码确认" : qr.prompt
                    }
                }
                pollTask = Task {
                    while !Task.isCancelled {
                        try? await Task.sleep(nanoseconds: 2_500_000_000)
                        let res = await plat.checkLogin(key: qr.key)
                        if res.status == "authorized" || res.status == "success", let creds = res.credentials {
                            let prof = await plat.getProfile(credentials: creds)
                            let json = PluginRuntime.toJsonString(creds)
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
                            return
                        } else if res.status == "expired" || res.status == "error" {
                            await MainActor.run { self.statusText = res.message ?? "二维码已过期，请重试" }
                            return
                        }
                    }
                }
            } catch {
                await MainActor.run { self.statusText = "获取二维码失败：\(error.localizedDescription)" }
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

/// 内嵌 WKWebView 网页登录 Sheet（自动抓取并回传 Cookie）
struct WebLoginSheet: View {
    let request: WebSessionRequest
    let onDismiss: () -> Void

    @State private var finished = false

    var body: some View {
        NavigationStack {
            WebLoginViewRepresentable(request: request) { cookies, finalUrl in
                guard !finished else { return }
                finished = true
                request.onDone(cookies, finalUrl, false)
                onDismiss()
            }
            .navigationTitle(request.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        if !finished {
                            finished = true
                            request.onDone([], request.url, true)
                        }
                        onDismiss()
                    }
                }
            }
        }
    }
}

private struct WebLoginViewRepresentable: UIViewRepresentable {
    let request: WebSessionRequest
    let onMatched: (_ cookies: [(name: String, value: String, domain: String)], _ finalUrl: String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(request: request, onMatched: onMatched) }

    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .default()
        let wv = WKWebView(frame: .zero, configuration: cfg)
        if let ua = request.userAgent, !ua.isEmpty { wv.customUserAgent = ua }
        wv.navigationDelegate = context.coordinator
        if let url = URL(string: request.url) {
            wv.load(URLRequest(url: url))
        }
        return wv
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        let request: WebSessionRequest
        let onMatched: ([(name: String, value: String, domain: String)], String) -> Void
        private var done = false

        init(request: WebSessionRequest, onMatched: @escaping ([(name: String, value: String, domain: String)], String) -> Void) {
            self.request = request
            self.onMatched = onMatched
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            guard !done else { return }
            let urlStr = webView.url?.absoluteString ?? ""
            webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { [weak self] all in
                guard let self = self, !self.done else { return }
                let filtered = all.filter { c in
                    guard !self.request.cookieDomains.isEmpty else { return true }
                    let cd = CookieJar.normalizeDomain(c.domain)
                    return self.request.cookieDomains.contains { CookieJar.domainMatches(host: cd, cookieDomain: CookieJar.normalizeDomain($0)) }
                }
                let hitUrl = self.request.finishUrlPrefixes.contains { urlStr.hasPrefix($0) || urlStr.contains($0) }
                let hitCookie = !self.request.finishCookies.isEmpty && self.request.finishCookies.allSatisfy { target in
                    filtered.contains { $0.name == target && !$0.value.isEmpty }
                }
                if hitUrl || hitCookie {
                    self.done = true
                    let tuples = filtered.map { (name: $0.name, value: $0.value, domain: $0.domain) }
                    DispatchQueue.main.async { self.onMatched(tuples, urlStr) }
                }
            }
        }
    }
}
