import SwiftUI

enum LibrarySubPage: String, Identifiable {
    case recent
    case downloads
    case cloud
    case albums
    case artists
    var id: String { rawValue }
    var title: String {
        switch self {
        case .recent: return "最近播放"
        case .downloads: return "已下载"
        case .cloud: return "云盘音乐"
        case .albums: return "收藏专辑"
        case .artists: return "关注歌手"
        }
    }
}

struct LibraryView: View {
    let app: AppRuntime
    let bottomPadding: CGFloat

    @State private var subPage: LibrarySubPage? = nil
    @State private var showCreatePlaylist = false
    @State private var newPlaylistName = ""
    @State private var filterText = ""
    @Environment(\.munePalette) private var palette

    var body: some View {
        ZStack {
            // 主页常驻 zIndex(0)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack {
                        Text("音乐库")
                            .font(.system(size: 28, weight: .bold))
                            .foregroundStyle(palette.textPrimary)
                        Spacer()
                        Button {
                            showCreatePlaylist = true
                        } label: {
                            Image(systemName: "plus")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(palette.textPrimary)
                                .frame(width: 36, height: 36)
                                .background(Circle().fill(palette.surfaceElevated))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 10)

                    // 我喜欢的音乐主卡片
                    Button {
                        app.pushDetail(.liked(
                            provider: "local",
                            title: "我喜欢的音乐",
                            subtitle: "本地红心收藏 · 共 \(app.likedSongs.count) 首",
                            coverUrl: app.likedSongs.first?.coverUrl,
                            presetSongs: app.likedSongs
                        ))
                    } label: {
                        HStack(spacing: 14) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(LinearGradient(colors: [palette.accent, palette.accent.opacity(0.65)], startPoint: .topLeading, endPoint: .bottomTrailing))
                                    .frame(width: 60, height: 60)
                                Image(systemName: "heart.fill")
                                    .font(.title2)
                                    .foregroundStyle(.white)
                            }
                            VStack(alignment: .leading, spacing: 4) {
                                Text("我喜欢的音乐")
                                    .font(.headline)
                                    .foregroundStyle(palette.textPrimary)
                                Text("本地收藏 · \(app.likedSongs.count) 首")
                                    .font(.caption)
                                    .foregroundStyle(palette.textSecondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .foregroundStyle(palette.textTertiary)
                        }
                        .padding(14)
                        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(palette.surfaceElevated))
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 16)

                    // 5 个快捷入口卡片
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 10)], spacing: 10) {
                        quickCard(.recent, icon: "clock.arrow.circlepath", subtitle: "\(app.playHistory.count) 首")
                        quickCard(.downloads, icon: "arrow.down.circle.fill", subtitle: "\(app.downloads.count) 首")
                        quickCard(.cloud, icon: "icloud.fill", subtitle: "平台云盘")
                        quickCard(.albums, icon: "square.stack.fill", subtitle: "专辑")
                        quickCard(.artists, icon: "person.2.fill", subtitle: "歌手")
                    }
                    .padding(.horizontal, 16)

                    // 自建本地歌单
                    VStack(alignment: .leading, spacing: 10) {
                        Text("我的本地歌单")
                            .font(.headline)
                            .foregroundStyle(palette.textPrimary)
                            .padding(.horizontal, 16)

                        if app.localPlaylists.isEmpty {
                            Text("点击右上角 + 创建你的第一个本地歌单（免登录）")
                                .font(.subheadline)
                                .foregroundStyle(palette.textSecondary)
                                .padding(.horizontal, 16)
                        } else {
                            ForEach(app.localPlaylists) { pl in
                                Button {
                                    app.pushDetail(.liked(
                                        provider: "local",
                                        title: pl.title,
                                        subtitle: pl.description,
                                        coverUrl: pl.songs.first?.coverUrl,
                                        presetSongs: pl.songs
                                    ))
                                } label: {
                                    HStack(spacing: 12) {
                                        MuneArtwork(urlString: pl.songs.first?.coverUrl, size: 48, cornerRadius: 10)
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(pl.title).font(.system(size: 15, weight: .semibold)).foregroundStyle(palette.textPrimary)
                                            Text("\(pl.songs.count) 首").font(.caption).foregroundStyle(palette.textSecondary)
                                        }
                                        Spacer()
                                        Image(systemName: "chevron.right").foregroundStyle(palette.textTertiary)
                                    }
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 6)
                                }
                                .buttonStyle(.plain)
                                .contextMenu {
                                    Button(role: .destructive) {
                                        app.deleteLocalPlaylist(id: pl.id)
                                    } label: {
                                        Label("删除歌单", systemImage: "trash")
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(.bottom, bottomPadding)
            }
            .background(palette.canvasBg)
            .zIndex(0)

            // 二级子页不透明整页叠层 zIndex(2)
            if let page = subPage {
                librarySubPageView(page)
                    .background(palette.canvasBg.ignoresSafeArea())
                    .transition(.move(edge: .trailing))
                    .zIndex(2)
            }
        }
        .alert("新建本地歌单", isPresented: $showCreatePlaylist) {
            TextField("歌单名称", text: $newPlaylistName)
            Button("取消", role: .cancel) { newPlaylistName = "" }
            Button("创建") {
                app.createLocalPlaylist(title: newPlaylistName)
                newPlaylistName = ""
            }
        }
    }

    private func quickCard(_ page: LibrarySubPage, icon: String, subtitle: String) -> some View {
        Button {
            filterText = ""
            withAnimation(app.animationsEnabled ? .easeOut(duration: 0.24) : nil) {
                subPage = page
            }
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 20))
                    .foregroundStyle(palette.accent)
                Text(page.title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(palette.textPrimary)
                Text(subtitle)
                    .font(.caption2)
                    .foregroundStyle(palette.textSecondary)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(palette.surfaceElevated))
        }
        .buttonStyle(.plain)
    }

    private func librarySubPageView(_ page: LibrarySubPage) -> some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                Button {
                    withAnimation(app.animationsEnabled ? .easeOut(duration: 0.22) : nil) {
                        subPage = nil
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                        Text("音乐库")
                    }
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(palette.accent)
                }
                .buttonStyle(.plain)
                Spacer()
                Text(page.title)
                    .font(.headline)
                    .foregroundStyle(palette.textPrimary)
                Spacer()
                Color.clear.frame(width: 64, height: 1)
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)

            MuneSearchBar(text: $filterText, placeholder: "筛选\(page.title)…", barHeight: 34)
                .padding(.horizontal, 16)

            ScrollView {
                LazyVStack(spacing: 4) {
                    switch page {
                    case .recent:
                        let songs = app.playHistory.map(\.song).filter {
                            filterText.isEmpty || $0.title.localizedCaseInsensitiveContains(filterText) || $0.artistText.localizedCaseInsensitiveContains(filterText)
                        }
                        ForEach(Array(songs.enumerated()), id: \.element.stableKey) { idx, song in
                            MuneSongRow(song: song, onTap: { app.player.playQueue(songs, startIndex: idx) }, onMore: { app.playlistPickerSong = song })
                        }
                    case .downloads:
                        let items = app.downloads.filter {
                            filterText.isEmpty || $0.song.title.localizedCaseInsensitiveContains(filterText)
                        }
                        if items.isEmpty {
                            Text("暂无离线下载歌曲").foregroundStyle(palette.textSecondary).padding(.top, 50)
                        } else {
                            ForEach(Array(items.enumerated()), id: \.element.id) { idx, rec in
                                HStack {
                                    MuneSongRow(song: rec.song, onTap: { app.player.playQueue(items.map(\.song), startIndex: idx) })
                                    Text(TimeFormatHelper.formatBytes(rec.sizeBytes))
                                        .font(.caption2).foregroundStyle(palette.textTertiary)
                                    Button(role: .destructive) {
                                        app.deleteDownload(rec)
                                    } label: {
                                        Image(systemName: "trash").font(.caption)
                                    }
                                    .padding(.trailing, 12)
                                }
                            }
                        }
                    case .cloud, .albums, .artists:
                        Text("登录对应音乐平台后可在详情页同步云盘 / 收藏专辑 / 关注歌手")
                            .font(.subheadline)
                            .foregroundStyle(palette.textSecondary)
                            .multilineTextAlignment(.center)
                            .padding(.top, 60)
                            .padding(.horizontal, 28)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.bottom, bottomPadding)
            }
        }
    }
}
