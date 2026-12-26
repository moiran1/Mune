import SwiftUI

struct MainShellView: View {
    let app: AppRuntime

    @Environment(\.colorScheme) private var systemScheme
    @State private var shellWidth: CGFloat = UIScreen.main.bounds.width

    var body: some View {
        let palette = MuneTheme.palette(
            for: app.themeId,
            followSystem: app.followSystemScheme,
            systemScheme: systemScheme
        )
        let isWideShell = shellWidth >= NavShellLayout.wideBreakpoint

        ZStack {
            // 隐藏的 PiP 宿主层：确保离开播放页后桌面悬浮逐字歌词依然常驻不断
            PiPLyricHostView()
                .frame(width: 1, height: 1)
                .opacity(0.01)
                .allowsHitTesting(false)

            GeometryReader { geo in
                let atTopLevel = app.detailStack.isEmpty
                let layout = NavShellLayout.compute(
                    width: geo.size.width,
                    layoutPref: app.navLayoutMode,
                    atTopLevel: atTopLevel,
                    hasCurrentSong: app.player.ui.currentSong != nil
                )

                ZStack(alignment: .bottom) {
                    // 底层常驻主壳 zIndex(0)
                    HStack(spacing: 0) {
                        if layout.useSidebar {
                            sidebarView(palette: palette)
                                .frame(width: 210)
                                .background(palette.surface)
                                .overlay(alignment: .trailing) {
                                    Rectangle().fill(palette.cardStroke).frame(width: 0.8)
                                }
                        }

                        ZStack {
                            // 保活一级页面容器，避免切换时丢失滚动状态
                            tabHostView(isWide: layout.isWideScreen, bottomPadding: layout.contentBottomPadding)
                                .zIndex(0)

                            // 详情页不透明整页叠层 zIndex(2)
                            if let top = app.detailStack.last {
                                DetailView(
                                    target: top,
                                    app: app,
                                    isWide: layout.isWideScreen,
                                    bottomPadding: layout.contentBottomPadding,
                                    onBack: {
                                        withAnimation(app.animationsEnabled ? .easeOut(duration: 0.22) : nil) {
                                            app.popDetail()
                                        }
                                    }
                                )
                                .transition(.move(edge: .trailing))
                                .zIndex(2)
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .zIndex(0)

                    // 宽屏悬浮双胶囊底栏
                    if layout.useFloatingDock {
                        HStack(spacing: 12) {
                            if layout.showNavCapsule {
                                floatingNavCapsule(palette: palette)
                            }
                            if app.player.ui.currentSong != nil {
                                MiniPlayerBar(
                                    player: app.player,
                                    onOpenNowPlaying: { openNowPlaying() },
                                    onOpenQueue: { openNowPlaying() }
                                )
                                .frame(width: layout.miniPlayerWidth)
                            }
                        }
                        .padding(.horizontal, 18)
                        .padding(.bottom, layout.miniPlayerBottomOffset)
                        .zIndex(15)
                    } else {
                        // 窄屏 / 左侧栏模式的迷你播控条
                        if app.player.ui.currentSong != nil {
                            MiniPlayerBar(
                                player: app.player,
                                onOpenNowPlaying: { openNowPlaying() },
                                onOpenQueue: { openNowPlaying() }
                            )
                            .frame(maxWidth: layout.miniPlayerWidth ?? .infinity)
                            .padding(.horizontal, 14)
                            .padding(.bottom, layout.miniPlayerBottomOffset)
                            .zIndex(15)
                        }

                        // 窄屏底部导航栏
                        if layout.showBottomBar {
                            bottomNavBar(palette: palette)
                                .zIndex(12)
                        }
                    }
                }
                .background(palette.canvasBg.ignoresSafeArea())
                .onAppear {
                    shellWidth = geo.size.width
                }
                .onChange(of: geo.size.width) { _, w in
                    shellWidth = w
                }
            }
            .zIndex(0)

            // 全屏沉浸播放页：提升到外层 ZStack 完全覆盖安全区，彻底消除上下黑边与露底
            if app.showNowPlaying {
                NowPlayingSheet(
                    app: app,
                    isWide: isWideShell,
                    onDismiss: {
                        withAnimation(app.animationsEnabled ? .easeOut(duration: 0.26) : nil) {
                            app.showNowPlaying = false
                        }
                    }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .transition(.move(edge: .bottom))
                .zIndex(30)
            }

            // 全局居中弹窗层 zIndex(40)
            if let song = app.actionSheetSong {
                SongActionModal(song: song, app: app) { app.actionSheetSong = nil }
                    .zIndex(40)
            }
            if let song = app.playlistPickerSong {
                PlaylistPickerModal(song: song, app: app) { app.playlistPickerSong = nil }
                    .zIndex(40)
            }
            if app.showTasteSettings {
                TasteSettingsModal(app: app) { app.showTasteSettings = false }
                    .zIndex(40)
            }
            if app.showDislikedSheet {
                DislikedSongsModal(app: app) { app.showDislikedSheet = false }
                    .zIndex(40)
            }
            if let provider = app.loginTargetProvider {
                LoginModal(provider: provider, app: app) { app.loginTargetProvider = nil }
                    .zIndex(40)
            }

            // Toast 层 zIndex(60)
            if let msg = app.toastMessage {
                VStack {
                    Text(msg)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .background(Capsule().fill(Color.black.opacity(0.84)))
                        .padding(.top, 14)
                    Spacer()
                }
                .allowsHitTesting(false)
                .transition(.move(edge: .top).combined(with: .opacity))
                .zIndex(60)
            }
        }
        .environment(\.munePalette, palette)
        .preferredColorScheme(app.followSystemScheme ? nil : (palette.isLight ? .light : .dark))
        .background(palette.canvasBg.ignoresSafeArea())
        .sheet(item: Binding(
            get: { app.webSessionRequest },
            set: { app.webSessionRequest = $0 }
        )) { req in
            WebLoginSheet(request: req) { app.webSessionRequest = nil }
        }
        .onAppear {
            app.bootstrapIfNeeded()
        }
    }

    private func tabHostView(isWide: Bool, bottomPadding: CGFloat) -> some View {
        ZStack {
            HomeView(app: app, bottomPadding: bottomPadding)
                .opacity(app.activeTab == .home ? 1 : 0)
                .allowsHitTesting(app.activeTab == .home)

            ForYouView(app: app, bottomPadding: bottomPadding)
                .opacity(app.activeTab == .forYou ? 1 : 0)
                .allowsHitTesting(app.activeTab == .forYou)

            SearchView(app: app, bottomPadding: bottomPadding)
                .opacity(app.activeTab == .search ? 1 : 0)
                .allowsHitTesting(app.activeTab == .search)

            LibraryView(app: app, bottomPadding: bottomPadding)
                .opacity(app.activeTab == .library ? 1 : 0)
                .allowsHitTesting(app.activeTab == .library)

            StatsView(app: app, isWide: isWide, bottomPadding: bottomPadding)
                .opacity(app.activeTab == .stats ? 1 : 0)
                .allowsHitTesting(app.activeTab == .stats)

            SettingsView(app: app, bottomPadding: bottomPadding)
                .opacity(app.activeTab == .settings ? 1 : 0)
                .allowsHitTesting(app.activeTab == .settings)
        }
    }

    private func floatingNavCapsule(palette: MunePalette) -> some View {
        HStack(spacing: 4) {
            ForEach(app.navTabOrder) { tab in
                let active = app.activeTab == tab
                Button {
                    app.activeTab = tab
                    app.popAllDetails()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: tab.systemImage)
                            .font(.system(size: 14, weight: .semibold))
                        Text(tab.shortLabel)
                            .font(.system(size: 13, weight: .semibold))
                    }
                    .foregroundStyle(active ? .white : palette.textSecondary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(Capsule().fill(active ? palette.accent : Color.clear))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 60)
        .background(
            Capsule()
                .fill(palette.isLight ? Color.white.opacity(0.92) : Color(hex: 0x1A1F2B).opacity(0.94))
                .shadow(color: .black.opacity(palette.isLight ? 0.12 : 0.35), radius: 14, y: 6)
        )
        .overlay(Capsule().stroke(palette.cardStroke, lineWidth: 0.9))
    }

    private func sidebarView(palette: MunePalette) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Mune")
                .font(.system(size: 26, weight: .bold))
                .foregroundStyle(palette.textPrimary)
                .padding(.horizontal, 16)
                .padding(.vertical, 16)

            ForEach(app.navTabOrder) { tab in
                let active = app.activeTab == tab
                Button {
                    app.activeTab = tab
                    app.popAllDetails()
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: tab.systemImage)
                            .font(.system(size: 16, weight: .semibold))
                            .frame(width: 22)
                        Text(tab.label)
                            .font(.system(size: 15, weight: active ? .semibold : .medium))
                        Spacer()
                    }
                    .foregroundStyle(active ? palette.accent : palette.textSecondary)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(active ? palette.accentSoft : Color.clear)
                    )
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 10)
            }
            Spacer()
        }
    }

    private func bottomNavBar(palette: MunePalette) -> some View {
        HStack(spacing: 0) {
            ForEach(app.navTabOrder) { tab in
                let active = app.activeTab == tab
                Button {
                    app.activeTab = tab
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: tab.systemImage)
                            .font(.system(size: 17, weight: active ? .semibold : .regular))
                        Text(tab.shortLabel)
                            .font(.system(size: 10, weight: active ? .semibold : .regular))
                    }
                    .foregroundStyle(active ? palette.accent : palette.textSecondary)
                    .frame(maxWidth: .infinity)
                    .frame(height: NavShellLayout.bottomBarHeight)
                }
                .buttonStyle(.plain)
            }
        }
        .background(palette.surface.ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) {
            Rectangle().fill(palette.cardStroke).frame(height: 0.6)
        }
    }

    private func openNowPlaying() {
        withAnimation(app.animationsEnabled ? .easeOut(duration: 0.28) : nil) {
            app.showNowPlaying = true
        }
    }
}
