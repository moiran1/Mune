import Foundation

struct NavShellLayoutMetrics: Equatable, Sendable {
    let isWideScreen: Bool
    let useFloatingDock: Bool
    let useSidebar: Bool
    let showBottomBar: Bool
    let showNavCapsule: Bool
    let miniPlayerWidth: CGFloat?
    let miniPlayerBottomOffset: CGFloat
    let contentBottomPadding: CGFloat
}

enum NavShellLayout {
    static let wideBreakpoint: CGFloat = 840
    static let bottomBarHeight: CGFloat = 56
    static let floatingMiniWidth: CGFloat = 420

    /// 纯函数计算响应式导航与迷你条避让数值，确保零像素重叠。
    static func compute(
        width: CGFloat,
        layoutPref: NavLayoutMode,
        atTopLevel: Bool,
        hasCurrentSong: Bool
    ) -> NavShellLayoutMetrics {
        let isWide = width >= wideBreakpoint
        if isWide {
            if layoutPref == .sidebar {
                return NavShellLayoutMetrics(
                    isWideScreen: true,
                    useFloatingDock: false,
                    useSidebar: true,
                    showBottomBar: false,
                    showNavCapsule: false,
                    miniPlayerWidth: 460,
                    miniPlayerBottomOffset: 16,
                    contentBottomPadding: hasCurrentSong ? 96 : 24
                )
            } else {
                return NavShellLayoutMetrics(
                    isWideScreen: true,
                    useFloatingDock: true,
                    useSidebar: false,
                    showBottomBar: false,
                    showNavCapsule: atTopLevel,
                    miniPlayerWidth: floatingMiniWidth,
                    miniPlayerBottomOffset: 16,
                    contentBottomPadding: 100
                )
            }
        } else {
            // 竖屏 / 窄屏：顶层显示 56pt 底栏，迷你条外层抬升 64pt；子页收起底栏回落 16pt
            let miniBottom: CGFloat = atTopLevel ? 64 : 16
            let listBottom: CGFloat = atTopLevel
                ? (hasCurrentSong ? 138 : 76)
                : (hasCurrentSong ? 88 : 24)
            return NavShellLayoutMetrics(
                isWideScreen: false,
                useFloatingDock: false,
                useSidebar: false,
                showBottomBar: atTopLevel,
                showNavCapsule: false,
                miniPlayerWidth: nil,
                miniPlayerBottomOffset: miniBottom,
                contentBottomPadding: listBottom
            )
        }
    }

    static func multiSelectBottomOffset(isWide: Bool, hasMiniPlayer: Bool, atTopLevel: Bool) -> CGFloat {
        if isWide { return hasMiniPlayer ? 92 : 20 }
        if atTopLevel { return hasMiniPlayer ? 132 : 70 }
        return hasMiniPlayer ? 84 : 20
    }
}
