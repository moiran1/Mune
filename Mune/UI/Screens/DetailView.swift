import SwiftUI

struct DetailView: View {
    let target: DetailRouteTarget
    let app: AppRuntime
    let isWide: Bool
    let bottomPadding: CGFloat
    let onBack: () -> Void

    @State private var songs: [Song] = []
    @State private var filterText = ""
    @State private var loading = false
    @State private var subtitleText = ""
    @State private var showFullIntro = false
    @State private var loadedKey = ""
    @State private var multiSelectMode = false
    @State private var selectedKeys = Set<String>()
    @State private var headerTint: Color? = nil
    @Environment(\.munePalette) private var palette

    var body: some View {
        let filtered = songs.filter {
            filterText.isEmpty ||
                $0.title.localizedCaseInsensitiveContains(filterText) ||
                $0.artistText.localizedCaseInsensitiveContains(filterText)
        }
        let hideBadge = target.provider != "local"

        ZStack(alignment: .bottom) {
            VStack(spacing: 0) {
                // 顶部返回栏
                HStack(spacing: 10) {
                    Button(action: onBack) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(palette.textPrimary)
                            .frame(width: 34, height: 34)
                            .background(Circle().fill(palette.surfaceElevated))
                    }
                    .buttonStyle(.plain)

                    Text(target.title)
                        .font(.headline)
                        .foregroundStyle(palette.textPrimary)
                        .lineLimit(1)

                    Spacer()

                    Button(multiSelectMode ? "完成" : "多选") {
                        multiSelectMode.toggle()
                        selectedKeys.removeAll()
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(palette.accent)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)

                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        headerCard
                            .padding(.horizontal, 16)

                        MuneSearchBar(text: $filterText, placeholder: "筛选曲目…", barHeight: 34)
                            .padding(.horizontal, 16)

                        if loading && songs.isEmpty {
                            ProgressView("正在加载曲目列表…")
                                .frame(maxWidth: .infinity)
                                .padding(.top, 50)
                        } else if filtered.isEmpty {
                            Text("暂无曲目")
                                .font(.subheadline)
                                .foregroundStyle(palette.textSecondary)
                                .frame(maxWidth: .infinity)
                                .padding(.top, 50)
                        } else {
                            LazyVStack(spacing: 2) {
                                ForEach(Array(filtered.enumerated()), id: \.element.stableKey) { idx, song in
                                    HStack(spacing: 6) {
                                        if multiSelectMode {
                                            Image(systemName: selectedKeys.contains(song.stableKey) ? "checkmark.circle.fill" : "circle")
                                                .foregroundStyle(selectedKeys.contains(song.stableKey) ? palette.accent : palette.textTertiary)
                                                .padding(.leading, 12)
                                        }
                                        MuneSongRow(
                                            song: song,
                                            index: idx + 1,
                                            isCurrent: app.player.ui.currentSong?.stableKey == song.stableKey,
                                            hideBadge: hideBadge,
                                            onTap: {
                                                if multiSelectMode {
                                                    if selectedKeys.contains(song.stableKey) { selectedKeys.remove(song.stableKey) }
                                                    else { selectedKeys.insert(song.stableKey) }
                                                } else {
                                                    app.player.playQueue(filtered, startIndex: idx)
                                                }
                                            },
                                            onMore: multiSelectMode ? nil : { app.actionSheetSong = song }
                                        )
                                    }
                                }
                            }
                            .padding(.horizontal, 8)
                        }
                    }
                    .padding(.bottom, bottomPadding + (multiSelectMode ? 60 : 0))
                }
            }

            if multiSelectMode && !selectedKeys.isEmpty {
                HStack(spacing: 14) {
                    Text("已选 \(selectedKeys.count) 首")
                        .font(.subheadline.bold())
                        .foregroundStyle(palette.textPrimary)
                    Spacer()
                    Button("下一首") {
                        let picked = songs.filter { selectedKeys.contains($0.stableKey) }
                        picked.reversed().forEach { app.player.enqueueNext($0) }
                        multiSelectMode = false
                        selectedKeys.removeAll()
                    }
                    .font(.caption.bold())
                    Button("加入歌单") {
                        if let first = songs.first(where: { selectedKeys.contains($0.stableKey) }) {
                            app.playlistPickerSong = first
                        }
                    }
                    .font(.caption.bold())
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
                .background(Capsule().fill(palette.modalBg).shadow(radius: 12))
                .padding(.horizontal, 16)
                .padding(.bottom, NavShellLayout.multiSelectBottomOffset(isWide: isWide, hasMiniPlayer: app.player.ui.currentSong != nil, atTopLevel: false))
            }
        }
        .background {
            ZStack(alignment: .top) {
                palette.canvasBg.ignoresSafeArea()
                if let tint = headerTint {
                    LinearGradient(
                        colors: [tint.opacity(0.32), tint.opacity(0.10), .clear],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: 280)
                    .ignoresSafeArea(edges: .top)
                }
            }
        }
        .task(id: target.coverUrl ?? "") {
            guard let raw = target.coverUrl, !raw.isEmpty,
                  let img = await MuneImageCache.shared.image(for: raw, targetPixelSize: 200) else {
                headerTint = nil
                return
            }
            let pal = ArtworkColorExtractor.extract(from: img, cacheKey: raw)
            withAnimation(.easeInOut(duration: 0.45)) {
                headerTint = pal.accent
            }
        }
        .sheet(isPresented: $showFullIntro) {
            NavigationStack {
                ScrollView {
                    Text(subtitleText)
                        .font(.body)
                        .padding(20)
                        .textSelection(.enabled)
                }
                .navigationTitle("简介")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("关闭") { showFullIntro = false }
                    }
                }
            }
        }
        .task(id: target.id) {
            await loadTargetIfNeeded()
        }
    }

    private var headerCard: some View {
        HStack(alignment: .center, spacing: 14) {
            MuneArtwork(urlString: target.coverUrl, size: isWide ? 128 : 96, cornerRadius: 16)
            VStack(alignment: .leading, spacing: 8) {
                Text(target.title)
                    .font(.system(size: isWide ? 24 : 19, weight: .bold))
                    .foregroundStyle(palette.textPrimary)
                    .lineLimit(2)

                if !subtitleText.isEmpty {
                    Text(subtitleText)
                        .font(.caption)
                        .foregroundStyle(palette.textSecondary)
                        .lineLimit(2)
                        .onTapGesture { showFullIntro = true }
                }

                HStack(spacing: 10) {
                    Button {
                        if !songs.isEmpty { app.player.playQueue(songs, startIndex: 0) }
                    } label: {
                        Label("播放全部", systemImage: "play.fill")
                            .font(.caption.bold())
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(Capsule().fill(palette.accent))
                    }
                    .buttonStyle(.plain)

                    Button {
                        if !songs.isEmpty { app.player.playQueue(songs.shuffled(), startIndex: 0) }
                    } label: {
                        Label("随机", systemImage: "shuffle")
                            .font(.caption.bold())
                            .foregroundStyle(palette.textPrimary)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(Capsule().fill(palette.surfaceElevated))
                    }
                    .buttonStyle(.plain)
                }
            }
            Spacer(minLength: 0)
        }
    }

    private func loadTargetIfNeeded() async {
        // 稳定身份键守卫：避免播放进度刷新反复清空状态
        guard loadedKey != target.id else { return }
        loadedKey = target.id
        subtitleText = target.subtitle
        songs = []

        switch target {
        case .liked(_, _, _, _, let preset):
            songs = preset
        case .playlist(let pl):
            guard let plat = app.pluginManager.platform(for: pl.provider) else { return }
            loading = true
            let (meta, list) = await plat.getPlaylistDetail(pl)
            if let desc = meta?.description, !desc.isEmpty { subtitleText = desc }
            songs = list
            loading = false
        case .album(let alb):
            guard let plat = app.pluginManager.platform(for: alb.provider) else { return }
            loading = true
            let (meta, list) = await plat.getAlbumDetail(alb)
            if let desc = meta?.description, !desc.isEmpty { subtitleText = desc }
            songs = list
            loading = false
        case .artist(let ar):
            guard let plat = app.pluginManager.platform(for: ar.provider) else { return }
            loading = true
            let (meta, list) = await plat.getArtistDetail(ar)
            if let desc = meta?.description, !desc.isEmpty { subtitleText = desc }
            songs = list
            loading = false
        }
    }
}
