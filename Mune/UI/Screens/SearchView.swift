import SwiftUI

struct SearchView: View {
    let app: AppRuntime
    let bottomPadding: CGFloat

    @State private var query = ""
    @State private var platformFilter = "all"
    @State private var typeTab = 0 // 0 歌曲 / 1 歌单 / 2 专辑 / 3 歌手
    @State private var songs: [Song] = []
    @State private var playlists: [Playlist] = []
    @State private var albums: [Album] = []
    @State private var artists: [Artist] = []
    @State private var searching = false
    @State private var searchGeneration = 0
    @State private var searchTask: Task<Void, Never>? = nil
    @Environment(\.munePalette) private var palette

    var body: some View {
        let platforms = app.pluginManager.browsingPlatforms.filter { $0.canSearch() }
        let hideBadge = platformFilter != "all"

        VStack(spacing: 10) {
            HStack(spacing: 10) {
                MuneSearchBar(text: $query, placeholder: "搜索歌曲、歌手、歌单或粘贴分享链接", barHeight: 42) {
                    triggerSearch()
                }
                Button("搜索") {
                    triggerSearch()
                }
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 64, height: 42)
                .background(Capsule().fill(palette.accent))
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)

            if !platforms.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        filterChip(id: "all", title: "全部平台")
                        ForEach(platforms, id: \.sourceId) { plat in
                            filterChip(id: plat.sourceId, title: PlatformBrandHelper.shortName(for: plat.sourceId))
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }

            Picker("类型", selection: $typeTab) {
                Text("单曲").tag(0)
                Text("歌单").tag(1)
                Text("专辑").tag(2)
                Text("歌手").tag(3)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    if searching {
                        ProgressView("正在搜索…")
                            .frame(maxWidth: .infinity)
                            .padding(.top, 60)
                    } else if songs.isEmpty && playlists.isEmpty && albums.isEmpty && artists.isEmpty && query.isEmpty {
                        if !app.searchHistory.isEmpty {
                            HStack {
                                Text("搜索历史")
                                    .font(.subheadline.bold())
                                    .foregroundStyle(palette.textSecondary)
                                Spacer()
                                Button("清空") { app.clearSearchHistory() }
                                    .font(.caption)
                                    .foregroundStyle(palette.textTertiary)
                            }
                            .padding(.horizontal, 16)

                            FlowHistoryGrid(items: app.searchHistory) { word in
                                query = word
                                triggerSearch()
                            }
                            .padding(.horizontal, 16)
                        } else {
                            Text("输入关键词搜索全平台音乐，或直接粘贴网易云 / QQ / 酷狗 / 酷我分享链接")
                                .font(.subheadline)
                                .foregroundStyle(palette.textSecondary)
                                .frame(maxWidth: .infinity)
                                .padding(.top, 60)
                                .padding(.horizontal, 28)
                                .multilineTextAlignment(.center)
                        }
                    } else if typeTab == 0 {
                        ForEach(Array(songs.enumerated()), id: \.element.stableKey) { idx, song in
                            MuneSongRow(
                                song: song,
                                isCurrent: app.player.ui.currentSong?.stableKey == song.stableKey,
                                hideBadge: hideBadge,
                                onTap: { app.player.playQueue(songs, startIndex: idx) },
                                onMore: { app.actionSheetSong = song }
                            )
                        }
                    } else if typeTab == 1 {
                        ForEach(playlists) { pl in
                            Button {
                                app.pushDetail(.playlist(pl))
                            } label: {
                                HStack(spacing: 12) {
                                    MuneArtwork(urlString: pl.coverUrl, size: 50, cornerRadius: 10)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(pl.title).font(.system(size: 15, weight: .medium)).foregroundStyle(palette.textPrimary).lineLimit(1)
                                        HStack(spacing: 6) {
                                            MunePlatformBadge(provider: pl.provider, hidden: hideBadge)
                                            Text(pl.creatorName ?? "\(pl.trackCount ?? 0) 首")
                                                .font(.caption).foregroundStyle(palette.textSecondary)
                                        }
                                    }
                                    Spacer()
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 6)
                            }
                            .buttonStyle(.plain)
                        }
                    } else if typeTab == 2 {
                        ForEach(albums) { alb in
                            Button {
                                app.pushDetail(.album(alb))
                            } label: {
                                HStack(spacing: 12) {
                                    MuneArtwork(urlString: alb.coverUrl, size: 50, cornerRadius: 10)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(alb.title).font(.system(size: 15, weight: .medium)).foregroundStyle(palette.textPrimary).lineLimit(1)
                                        HStack(spacing: 6) {
                                            MunePlatformBadge(provider: alb.provider, hidden: hideBadge)
                                            Text(alb.artistText).font(.caption).foregroundStyle(palette.textSecondary).lineLimit(1)
                                        }
                                    }
                                    Spacer()
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 6)
                            }
                            .buttonStyle(.plain)
                        }
                    } else {
                        ForEach(artists) { ar in
                            Button {
                                app.pushDetail(.artist(ar))
                            } label: {
                                HStack(spacing: 12) {
                                    MuneArtwork(urlString: ar.coverUrl, size: 50, cornerRadius: 25, fallbackIcon: "person.fill")
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(ar.name).font(.system(size: 15, weight: .medium)).foregroundStyle(palette.textPrimary)
                                        MunePlatformBadge(provider: ar.provider, hidden: hideBadge)
                                    }
                                    Spacer()
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 6)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.bottom, bottomPadding)
            }
        }
        .background(palette.canvasBg)
    }

    private func filterChip(id: String, title: String) -> some View {
        let active = platformFilter == id
        return Button {
            platformFilter = id
            if !query.isEmpty { triggerSearch() }
        } label: {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(active ? .white : palette.textSecondary)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Capsule().fill(active ? palette.accent : palette.surfaceElevated))
        }
        .buttonStyle(.plain)
    }

    private func triggerSearch() {
        searchTask?.cancel()
        searchGeneration += 1
        let gen = searchGeneration
        searchTask = Task {
            await performSearch(generation: gen)
        }
    }

    private func performSearch(generation gen: Int) async {
        let kw = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !kw.isEmpty else { return }

        // 先尝试识别分享链接直达
        if let link = ShareLinkParser.parse(kw) {
            switch link {
            case .playlist(let provider, let id):
                app.pushDetail(.playlist(Playlist(id: id, provider: provider, title: "分享歌单")))
                return
            case .album(let provider, let id):
                app.pushDetail(.album(Album(id: id, provider: provider, title: "分享专辑")))
                return
            case .artist(let provider, let id):
                app.pushDetail(.artist(Artist(id: id, provider: provider, name: "分享歌手")))
                return
            case .song(let provider, let id):
                app.player.playSong(Song(id: id, provider: provider, title: "分享歌曲"))
                return
            }
        }

        app.addSearchHistory(kw)
        let targets = platformFilter == "all"
            ? app.pluginManager.browsingPlatforms.filter { $0.canSearch() }
            : app.pluginManager.browsingPlatforms.filter { $0.sourceId == platformFilter }
        guard !targets.isEmpty else {
            app.showToast("请先在「设置」中导入并启用插件")
            return
        }

        searching = true
        var nextSongs: [Song] = []
        var nextPls: [Playlist] = []
        var nextAlbs: [Album] = []
        var nextArtists: [Artist] = []

        await withTaskGroup(of: ([Song], [Playlist], [Album], [Artist]).self) { group in
            for plat in targets {
                group.addTask {
                    async let s = plat.searchSongs(kw, limit: 25)
                    async let p = plat.searchPlaylists(kw, limit: 10)
                    async let a = plat.searchAlbums(kw, limit: 10)
                    async let ar = plat.searchArtists(kw, limit: 10)
                    return await (s, p, a, ar)
                }
            }
            for await (s, p, a, ar) in group {
                nextSongs.append(contentsOf: s)
                nextPls.append(contentsOf: p)
                nextAlbs.append(contentsOf: a)
                nextArtists.append(contentsOf: ar)
            }
        }

        guard gen == searchGeneration && !Task.isCancelled else { return }
        songs = nextSongs
        playlists = nextPls
        albums = nextAlbs
        artists = nextArtists
        searching = false
    }
}

private struct FlowHistoryGrid: View {
    let items: [String]
    let onTap: (String) -> Void
    @Environment(\.munePalette) private var palette

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 8)], alignment: .leading, spacing: 8) {
            ForEach(items, id: \.self) { word in
                Button { onTap(word) } label: {
                    Text(word)
                        .font(.caption)
                        .foregroundStyle(palette.textPrimary)
                        .lineLimit(1)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .frame(maxWidth: .infinity)
                        .background(Capsule().fill(palette.surfaceElevated))
                }
                .buttonStyle(.plain)
            }
        }
    }
}
