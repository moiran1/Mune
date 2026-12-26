import SwiftUI

struct ForYouView: View {
    let app: AppRuntime
    let bottomPadding: CGFloat

    @State private var recommendations: [Song] = []
    @State private var loading = false
    @State private var loadingMore = false
    @State private var loadGeneration = 0
    @State private var platformFilter = "all"
    @State private var offsetPage = 0
    @State private var knownPlatformPlaylistCount = 0
    @State private var cachedPlatformLiked: [Song] = []
    @State private var cachedPlatformPlaylists: [String: [Song]] = [:]
    @State private var platformCacheLoadedAt: TimeInterval = 0
    @Environment(\.munePalette) private var palette

    private var searchablePlatforms: [ScriptPlatform] {
        app.pluginManager.browsingPlatforms.filter { $0.canSearch() }
    }

    private var displayedSongs: [Song] {
        if platformFilter == "all" { return recommendations }
        return recommendations.filter { $0.provider == platformFilter }
    }

    private var recallPlatformCount: Int {
        let cfg = app.tasteConfig
        switch cfg.recallPlatformMode {
        case "selected":
            return searchablePlatforms.filter { cfg.selectedRecallPlatformIds.contains($0.sourceId) }.count
        case "none":
            return 0
        default:
            return searchablePlatforms.count
        }
    }

    var body: some View {
        let hideBadge = platformFilter != "all"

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
                LazyVStack(alignment: .leading, spacing: 12) {
                    // 口味筛选摘要条（点击打开设置弹窗）
                    Button {
                        app.showTasteSettings = true
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "tuningfork")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(palette.accent)
                            Text(LocalTasteRecommender.formatSummary(
                                config: app.tasteConfig,
                                localPlaylistCount: app.localPlaylists.count,
                                platformPlaylistCount: knownPlatformPlaylistCount,
                                recallPlatformCount: recallPlatformCount
                            ))
                            .font(.caption)
                            .foregroundStyle(palette.textSecondary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                            Spacer(minLength: 4)
                            Image(systemName: "chevron.right")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(palette.textTertiary)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(palette.surfaceElevated))
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 16)

                    // 快捷漫游卡片
                    HStack(spacing: 12) {
                        Button {
                            let list = displayedSongs
                            if !list.isEmpty {
                                app.player.playQueue(list, startIndex: 0)
                            } else {
                                Task { await loadRecommendations(playImmediately: true, append: false) }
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
                            offsetPage = 0
                            Task { await loadRecommendations(playImmediately: false, append: false) }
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

                    // 平台结果筛选胶囊
                    if searchablePlatforms.count > 1 {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                platformChip(id: "all", title: "全部")
                                ForEach(searchablePlatforms, id: \.sourceId) { plat in
                                    platformChip(id: plat.sourceId, title: PlatformBrandHelper.shortName(for: plat.sourceId))
                                }
                            }
                            .padding(.horizontal, 16)
                        }
                    }

                    if loading && recommendations.isEmpty {
                        ProgressView("正在根据你的口味筛选推荐曲目…")
                            .frame(maxWidth: .infinity)
                            .padding(.top, 70)
                    } else if displayedSongs.isEmpty {
                        VStack(spacing: 10) {
                            Image(systemName: "heart.text.square")
                                .font(.system(size: 40))
                                .foregroundStyle(palette.textTertiary)
                            Text(platformFilter == "all"
                                 ? "暂无推荐内容，请确保已启用至少一个支持搜索的平台插件，或调整筛选条件"
                                 : "当前平台暂无推荐结果，可切换为「全部」或点击换一批")
                                .font(.subheadline)
                                .foregroundStyle(palette.textSecondary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 60)
                        .padding(.horizontal, 24)
                    } else {
                        LazyVStack(spacing: 4) {
                            ForEach(Array(displayedSongs.enumerated()), id: \.element.stableKey) { idx, song in
                                HStack(spacing: 4) {
                                    MuneSongRow(
                                        song: song,
                                        isCurrent: app.player.ui.currentSong?.stableKey == song.stableKey,
                                        hideBadge: hideBadge,
                                        onTap: { app.player.playQueue(displayedSongs, startIndex: idx) },
                                        onMore: { app.actionSheetSong = song }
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

                        // 底部换一批 / 加载更多
                        HStack(spacing: 12) {
                            Button {
                                offsetPage += 1
                                Task { await loadRecommendations(playImmediately: false, append: true) }
                            } label: {
                                HStack(spacing: 6) {
                                    if loadingMore {
                                        ProgressView().scaleEffect(0.8)
                                    } else {
                                        Image(systemName: "plus.circle")
                                    }
                                    Text(loadingMore ? "加载中…" : "加载更多")
                                }
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(palette.textPrimary)
                                .frame(maxWidth: .infinity)
                                .frame(height: 42)
                                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(palette.surfaceElevated))
                            }
                            .buttonStyle(.plain)
                            .disabled(loadingMore || loading)

                            Button {
                                offsetPage += 1
                                Task { await loadRecommendations(playImmediately: false, append: false) }
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "shuffle")
                                    Text("换一批")
                                }
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(palette.accent)
                                .frame(maxWidth: .infinity)
                                .frame(height: 42)
                                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(palette.accentSoft))
                            }
                            .buttonStyle(.plain)
                            .disabled(loadingMore || loading)
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 8)
                    }
                }
                .padding(.bottom, bottomPadding)
            }
            .refreshable {
                platformCacheLoadedAt = 0
                offsetPage = 0
                await loadRecommendations(playImmediately: false, append: false)
            }
        }
        .background(palette.canvasBg)
        .onChange(of: app.pluginManager.revision) { _, _ in
            if platformFilter != "all" && !searchablePlatforms.contains(where: { $0.sourceId == platformFilter }) {
                platformFilter = "all"
            }
            platformCacheLoadedAt = 0
            offsetPage = 0
            Task { await loadRecommendations(playImmediately: false, append: false) }
        }
        .onChange(of: app.tasteRevision) { _, _ in
            platformCacheLoadedAt = 0
            offsetPage = 0
            Task { await loadRecommendations(playImmediately: false, append: false) }
        }
        .task {
            if recommendations.isEmpty && !app.pluginManager.browsingPlatforms.isEmpty {
                await loadRecommendations(playImmediately: false, append: false)
            }
        }
    }

    private func platformChip(id: String, title: String) -> some View {
        let active = platformFilter == id
        return Button {
            platformFilter = id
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

    private func loadPlatformTasteDataIfNeeded(platforms: [ScriptPlatform]) async {
        let cfg = app.tasteConfig
        let needLiked = cfg.includePlatformLiked || cfg.dedupPlatformLiked
        let needPlaylists = cfg.platformPlaylistSeedMode != "none" || cfg.platformPlaylistDedupMode != "none"
        guard needLiked || needPlaylists else { return }

        let now = Date().timeIntervalSince1970
        if now - platformCacheLoadedAt < 180 && (!cachedPlatformLiked.isEmpty || !cachedPlatformPlaylists.isEmpty) {
            return
        }

        var nextLiked: [Song] = []
        var nextPlaylists: [String: [Song]] = [:]
        var totalPlCount = 0

        if needLiked {
            await withTaskGroup(of: [Song].self) { group in
                for plat in platforms {
                    group.addTask { await plat.getLikedSongs() }
                }
                for await batch in group { nextLiked.append(contentsOf: batch) }
            }
        }

        if needPlaylists {
            var discovered: [(ScriptPlatform, Playlist)] = []
            for plat in platforms {
                let pls = await plat.getUserPlaylists()
                totalPlCount += pls.count
                for pl in pls {
                    let key = "\(pl.provider):\(pl.id)"
                    let usedAsSeed = LocalTasteRecommender.isItemSelected(
                        mode: cfg.platformPlaylistSeedMode,
                        selectedIds: cfg.selectedPlatformSeedPlaylistKeys,
                        itemId: key
                    )
                    let usedAsDedup = LocalTasteRecommender.isItemSelected(
                        mode: cfg.platformPlaylistDedupMode,
                        selectedIds: cfg.selectedPlatformDedupPlaylistKeys,
                        itemId: key
                    )
                    if usedAsSeed || usedAsDedup {
                        discovered.append((plat, pl))
                    }
                }
            }
            // 最多并发拉取前 8 个选中平台歌单详情，控制首屏耗时
            let slice = Array(discovered.prefix(8))
            await withTaskGroup(of: (String, [Song]).self) { group in
                for (plat, pl) in slice {
                    let key = "\(pl.provider):\(pl.id)"
                    group.addTask {
                        let (_, tracks) = await plat.getPlaylistDetail(pl)
                        return (key, tracks)
                    }
                }
                for await (key, tracks) in group {
                    if !tracks.isEmpty { nextPlaylists[key] = tracks }
                }
            }
        }

        cachedPlatformLiked = nextLiked
        cachedPlatformPlaylists = nextPlaylists
        knownPlatformPlaylistCount = totalPlCount
        platformCacheLoadedAt = now
    }

    private func loadRecommendations(playImmediately: Bool, append: Bool) async {
        let platforms = searchablePlatforms
        guard !platforms.isEmpty else { return }
        loadGeneration += 1
        let gen = loadGeneration
        if append {
            loadingMore = true
        } else {
            loading = true
        }

        await loadPlatformTasteDataIfNeeded(platforms: app.pluginManager.activePlatforms)
        guard gen == loadGeneration else { return }

        let seeds = LocalTasteRecommender.buildSeedSongs(
            config: app.tasteConfig,
            likedSongs: app.likedSongs,
            localPlaylists: app.localPlaylists,
            platformLikedSongs: cachedPlatformLiked,
            platformPlaylists: cachedPlatformPlaylists,
            topStatSongs: app.statsStore.topSongs
        )
        let dedup = LocalTasteRecommender.buildDedupSignatures(
            config: app.tasteConfig,
            likedSongs: app.likedSongs,
            localPlaylists: app.localPlaylists,
            platformLikedSongs: cachedPlatformLiked,
            platformPlaylists: cachedPlatformPlaylists
        )
        let keywords = LocalTasteRecommender.extractSearchKeywords(from: seeds, maxCount: 4)
        let allowed: Set<String>?
        switch app.tasteConfig.recallPlatformMode {
        case "selected":
            allowed = Set(app.tasteConfig.selectedRecallPlatformIds)
        case "none":
            allowed = Set()
        default:
            allowed = nil
        }

        if let allowed = allowed, allowed.isEmpty, app.tasteConfig.recallPlatformMode != "all" {
            recommendations = []
            loading = false
            loadingMore = false
            return
        }

        let pageOffset = offsetPage * 10
        var raw: [Song] = []
        await withTaskGroup(of: [Song].self) { group in
            for kw in keywords {
                for plat in platforms {
                    if let allowed = allowed, !allowed.contains(plat.sourceId) { continue }
                    group.addTask { await plat.searchSongs(kw, limit: 12, offset: pageOffset) }
                }
            }
            for await batch in group {
                raw.append(contentsOf: batch)
            }
        }

        guard gen == loadGeneration else { return }
        var effectiveDedup = dedup
        if append {
            for existing in recommendations {
                effectiveDedup.insert(LocalTasteRecommender.songSignature(existing))
            }
        }
        let ranked = LocalTasteRecommender.filterAndRank(
            candidates: raw,
            dedupSignatures: effectiveDedup,
            disliked: app.dislikedSongs,
            allowedProviders: allowed,
            limit: append ? 24 : 40
        )
        if append {
            recommendations.append(contentsOf: ranked)
            loadingMore = false
        } else {
            recommendations = ranked
            loading = false
            if playImmediately && !ranked.isEmpty {
                app.player.playQueue(ranked, startIndex: 0)
            }
        }
    }
}
