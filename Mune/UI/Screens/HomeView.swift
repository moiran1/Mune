import SwiftUI

struct HomeView: View {
    let app: AppRuntime
    let bottomPadding: CGFloat

    @State private var selectedPlatform: String = "all"
    @State private var playlists: [Playlist] = []
    @State private var charts: [Playlist] = []
    @State private var songs: [Song] = []
    @State private var loading = false
    @State private var loadGeneration = 0
    @Environment(\.munePalette) private var palette

    var body: some View {
        let platforms = app.pluginManager.browsingPlatforms
        let hideBadge = selectedPlatform != "all"

        VStack(spacing: 0) {
            // 顶部标题与平台切换胶囊
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Mune")
                            .font(.system(size: 28, weight: .bold))
                            .foregroundStyle(palette.textPrimary)
                        Text(platforms.isEmpty ? "尚未导入音源插件" : "已连接 \(platforms.count) 个平台")
                            .font(.caption)
                            .foregroundStyle(palette.textSecondary)
                    }
                    Spacer()
                    Button {
                        Task { await loadFeed() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(palette.textPrimary)
                            .frame(width: 36, height: 36)
                            .background(Circle().fill(palette.surfaceElevated))
                    }
                    .buttonStyle(.plain)
                }

                if !platforms.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            platformChip(id: "all", title: "全部聚合")
                            ForEach(platforms, id: \.sourceId) { plat in
                                platformChip(id: plat.sourceId, title: PlatformBrandHelper.displayName(for: plat.sourceId))
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 10)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 20) {
                    if platforms.isEmpty {
                        emptyPluginBanner
                    } else if loading && playlists.isEmpty && songs.isEmpty {
                        ProgressView("正在聚合各平台发现内容…")
                            .frame(maxWidth: .infinity)
                            .padding(.top, 80)
                    } else {
                        if !playlists.isEmpty {
                            VStack(alignment: .leading, spacing: 12) {
                                Text(selectedPlatform == "all" ? "精选歌单" : "\(PlatformBrandHelper.displayName(for: selectedPlatform)) · 歌单")
                                    .font(.system(size: 19, weight: .bold))
                                    .foregroundStyle(palette.textPrimary)
                                    .padding(.horizontal, 16)

                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(alignment: .top, spacing: 14) {
                                        ForEach(playlists.prefix(20)) { pl in
                                            Button {
                                                app.pushDetail(.playlist(pl))
                                            } label: {
                                                VStack(alignment: .leading, spacing: 8) {
                                                    ZStack(alignment: .topLeading) {
                                                        MuneArtwork(urlString: pl.coverUrl, size: 142, cornerRadius: 14)
                                                        if !hideBadge {
                                                            MunePlatformBadge(provider: pl.provider)
                                                                .padding(8)
                                                        }
                                                    }
                                                    Text(pl.title)
                                                        .font(.system(size: 13, weight: .semibold))
                                                        .foregroundStyle(palette.textPrimary)
                                                        .lineLimit(2)
                                                        .frame(width: 142, alignment: .leading)
                                                }
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                    .padding(.horizontal, 16)
                                }
                            }
                        }

                        if !charts.isEmpty {
                            VStack(alignment: .leading, spacing: 12) {
                                Text("排行榜")
                                    .font(.system(size: 19, weight: .bold))
                                    .foregroundStyle(palette.textPrimary)
                                    .padding(.horizontal, 16)

                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(alignment: .top, spacing: 14) {
                                        ForEach(charts.prefix(16)) { pl in
                                            Button {
                                                app.pushDetail(.playlist(pl))
                                            } label: {
                                                VStack(alignment: .leading, spacing: 8) {
                                                    ZStack(alignment: .topLeading) {
                                                        MuneArtwork(urlString: pl.coverUrl, size: 128, cornerRadius: 14)
                                                        if !hideBadge {
                                                            MunePlatformBadge(provider: pl.provider)
                                                                .padding(7)
                                                        }
                                                    }
                                                    Text(pl.title)
                                                        .font(.system(size: 13, weight: .semibold))
                                                        .foregroundStyle(palette.textPrimary)
                                                        .lineLimit(1)
                                                        .frame(width: 128, alignment: .leading)
                                                }
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                    .padding(.horizontal, 16)
                                }
                            }
                        }

                        if !songs.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text("每日推荐")
                                        .font(.system(size: 19, weight: .bold))
                                        .foregroundStyle(palette.textPrimary)
                                    Spacer()
                                    Button("播放全部") {
                                        app.player.playQueue(songs, startIndex: 0)
                                    }
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(palette.accent)
                                }
                                .padding(.horizontal, 16)

                                LazyVStack(spacing: 4) {
                                    ForEach(Array(songs.enumerated()), id: \.element.stableKey) { idx, song in
                                        MuneSongRow(
                                            song: song,
                                            isCurrent: app.player.ui.currentSong?.stableKey == song.stableKey,
                                            hideBadge: hideBadge,
                                            onTap: { app.player.playQueue(songs, startIndex: idx) },
                                            onMore: { app.actionSheetSong = song }
                                        )
                                    }
                                }
                                .padding(.horizontal, 8)
                            }
                        }

                        if !loading && playlists.isEmpty && songs.isEmpty {
                            Text("当前平台暂无可展示的发现内容，可下拉刷新或切换到「搜索」探索")
                                .font(.subheadline)
                                .foregroundStyle(palette.textSecondary)
                                .frame(maxWidth: .infinity)
                                .padding(.top, 60)
                        }
                    }
                }
                .padding(.bottom, bottomPadding)
            }
            .refreshable { await loadFeed() }
        }
        .background(palette.canvasBg)
        .onChange(of: app.pluginManager.revision) { _, _ in
            Task { await loadFeed() }
        }
        .onChange(of: selectedPlatform) { _, next in
            app.prefs.savedHomePartition = next
            Task { await loadFeed() }
        }
        .task {
            let saved = app.prefs.savedHomePartition
            if !saved.isEmpty && selectedPlatform != saved && (saved == "all" || app.pluginManager.browsingPlatforms.contains(where: { $0.sourceId == saved })) {
                selectedPlatform = saved
            }
            if playlists.isEmpty && songs.isEmpty {
                await loadFeed()
            }
        }
    }

    private func platformChip(id: String, title: String) -> some View {
        let active = selectedPlatform == id
        return Button {
            selectedPlatform = id
        } label: {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(active ? Color.white : palette.textSecondary)
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(
                    Capsule()
                        .fill(active ? palette.accent : palette.surfaceElevated)
                )
        }
        .buttonStyle(.plain)
    }

    private var emptyPluginBanner: some View {
        VStack(spacing: 14) {
            Image(systemName: "puzzlepiece.extension.fill")
                .font(.system(size: 46))
                .foregroundStyle(palette.accent)
            Text("欢迎来到 Mune")
                .font(.title2.bold())
                .foregroundStyle(palette.textPrimary)
            Text("Mune 不内置任何受版权保护的音源。\n请前往「设置」导入 .codaplugin 平台插件或洛雪自定义音源脚本。")
                .font(.subheadline)
                .foregroundStyle(palette.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28)
            Button("前往导入插件与音源") {
                app.activeTab = .settings
            }
            .buttonStyle(.borderedProminent)
            .tint(palette.accent)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 90)
    }

    private func loadFeed() async {
        let platforms = app.pluginManager.browsingPlatforms
        guard !platforms.isEmpty else {
            playlists = []
            songs = []
            return
        }
        loadGeneration += 1
        let gen = loadGeneration
        loading = true

        let targets = selectedPlatform == "all"
            ? platforms.filter { $0.canHome() }
            : platforms.filter { $0.sourceId == selectedPlatform }

        var plBuckets: [[Playlist]] = []
        var chartBuckets: [[Playlist]] = []
        var songBuckets: [[Song]] = []

        await withTaskGroup(of: (HomeFeedData, [Playlist]).self) { group in
            for plat in targets {
                group.addTask {
                    async let feed = plat.getHomeFeed()
                    async let top = plat.getToplists()
                    return await (feed, top)
                }
            }
            for await (feed, top) in group {
                if !feed.playlists.isEmpty { plBuckets.append(feed.playlists) }
                if !feed.songs.isEmpty { songBuckets.append(feed.songs) }
                if !top.isEmpty { chartBuckets.append(top) }
                else if !feed.charts.isEmpty { chartBuckets.append(feed.charts) }
            }
        }

        guard gen == loadGeneration else { return }
        playlists = roundRobin(plBuckets, limit: 36)
        charts = roundRobin(chartBuckets, limit: 20)
        songs = roundRobin(songBuckets, limit: 40)
        loading = false
    }

    private func roundRobin<T>(_ buckets: [[T]], limit: Int) -> [T] {
        var out: [T] = []
        var round = 0
        while out.count < limit {
            var added = false
            for b in buckets where round < b.count {
                out.append(b[round])
                added = true
                if out.count >= limit { break }
            }
            if !added { break }
            round += 1
        }
        return out
    }
}
