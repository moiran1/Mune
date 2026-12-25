import SwiftUI

struct ForYouView: View {
    let app: AppRuntime
    let bottomPadding: CGFloat

    @State private var recommendations: [Song] = []
    @State private var loading = false
    @State private var loadGeneration = 0
    @Environment(\.munePalette) private var palette

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("为你推荐")
                        .font(.system(size: 28, weight: .bold))
                        .foregroundStyle(palette.textPrimary)
                    Text("基于端侧红心、歌单与听歌习惯实时生成")
                        .font(.caption)
                        .foregroundStyle(palette.textSecondary)
                }
                Spacer()
                Button {
                    app.showTasteSettings = true
                } label: {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(palette.textPrimary)
                        .frame(width: 36, height: 36)
                        .background(Circle().fill(palette.surfaceElevated))
                }
                .buttonStyle(.plain)

                Button {
                    app.showDislikedSheet = true
                } label: {
                    Image(systemName: "hand.thumbsdown")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(palette.textPrimary)
                        .frame(width: 36, height: 36)
                        .background(Circle().fill(palette.surfaceElevated))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    // 快捷漫游卡片
                    HStack(spacing: 12) {
                        Button {
                            if !recommendations.isEmpty {
                                app.player.playQueue(recommendations, startIndex: 0)
                            } else {
                                Task { await loadRecommendations(playImmediately: true) }
                            }
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "sparkles")
                                    .font(.title3)
                                Text("开启私人漫游")
                                    .font(.system(size: 15, weight: .bold))
                            }
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 50)
                            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(palette.accent))
                        }
                        .buttonStyle(.plain)

                        Button {
                            Task { await loadRecommendations(playImmediately: false) }
                        } label: {
                            Image(systemName: "arrow.triangle.2.circlepath")
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(palette.textPrimary)
                                .frame(width: 50, height: 50)
                                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(palette.surfaceElevated))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 16)

                    if loading && recommendations.isEmpty {
                        ProgressView("正在根据你的口味筛选推荐曲目…")
                            .frame(maxWidth: .infinity)
                            .padding(.top, 70)
                    } else if recommendations.isEmpty {
                        VStack(spacing: 10) {
                            Image(systemName: "heart.text.square")
                                .font(.system(size: 40))
                                .foregroundStyle(palette.textTertiary)
                            Text("暂无推荐内容，请确保已启用至少一个支持搜索的平台插件")
                                .font(.subheadline)
                                .foregroundStyle(palette.textSecondary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 60)
                        .padding(.horizontal, 24)
                    } else {
                        LazyVStack(spacing: 4) {
                            ForEach(Array(recommendations.enumerated()), id: \.element.stableKey) { idx, song in
                                HStack(spacing: 4) {
                                    MuneSongRow(
                                        song: song,
                                        isCurrent: app.player.ui.currentSong?.stableKey == song.stableKey,
                                        onTap: { app.player.playQueue(recommendations, startIndex: idx) },
                                        onMore: { app.playlistPickerSong = song }
                                    )
                                    Button {
                                        app.dislikeSong(song)
                                        recommendations.removeAll { $0.stableKey == song.stableKey }
                                    } label: {
                                        Image(systemName: "hand.thumbsdown")
                                            .font(.system(size: 13))
                                            .foregroundStyle(palette.textTertiary)
                                            .frame(width: 30, height: 30)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        .padding(.horizontal, 8)
                    }
                }
                .padding(.bottom, bottomPadding)
            }
            .refreshable { await loadRecommendations(playImmediately: false) }
        }
        .background(palette.canvasBg)
        .onChange(of: app.pluginManager.revision) { _, _ in
            Task { await loadRecommendations(playImmediately: false) }
        }
        .task {
            if recommendations.isEmpty && !app.pluginManager.activePlatforms.isEmpty {
                await loadRecommendations(playImmediately: false)
            }
        }
    }

    private func loadRecommendations(playImmediately: Bool) async {
        let platforms = app.pluginManager.activePlatforms.filter { $0.canSearch() }
        guard !platforms.isEmpty else { return }
        loadGeneration += 1
        let gen = loadGeneration
        loading = true

        let seeds = LocalTasteRecommender.buildSeedSongs(
            config: app.tasteConfig,
            likedSongs: app.likedSongs,
            localPlaylists: app.localPlaylists,
            topStatSongs: app.statsStore.topSongs
        )
        let dedup = LocalTasteRecommender.buildDedupSignatures(
            config: app.tasteConfig,
            likedSongs: app.likedSongs,
            localPlaylists: app.localPlaylists
        )
        let keywords = LocalTasteRecommender.extractSearchKeywords(from: seeds, maxCount: 4)
        let allowed: Set<String>? = app.tasteConfig.recallPlatformMode == "selected"
            ? Set(app.tasteConfig.selectedRecallPlatformIds)
            : nil

        var raw: [Song] = []
        await withTaskGroup(of: [Song].self) { group in
            for kw in keywords {
                for plat in platforms {
                    if let allowed = allowed, !allowed.isEmpty, !allowed.contains(plat.sourceId) { continue }
                    group.addTask { await plat.searchSongs(kw, limit: 10) }
                }
            }
            for await batch in group {
                raw.append(contentsOf: batch)
            }
        }

        guard gen == loadGeneration else { return }
        let ranked = LocalTasteRecommender.filterAndRank(
            candidates: raw,
            dedupSignatures: dedup,
            disliked: app.dislikedSongs,
            allowedProviders: allowed,
            limit: 40
        )
        recommendations = ranked
        loading = false
        if playImmediately && !ranked.isEmpty {
            app.player.playQueue(ranked, startIndex: 0)
        }
    }
}
