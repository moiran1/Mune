import Foundation
import AppIntents

@available(iOS 17.0, *)
struct PlayPauseMuneIntent: AppIntent {
    static var title: LocalizedStringResource = "播放或暂停音乐"
    static var description = IntentDescription("切换 Mune 的播放与暂停状态。")
    static var openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult {
        AppRuntime.shared.player.togglePlayPause()
        return .result()
    }
}

@available(iOS 17.0, *)
struct NextTrackMuneIntent: AppIntent {
    static var title: LocalizedStringResource = "切到下一首"
    static var description = IntentDescription("在 Mune 中播放队列的下一首歌曲。")
    static var openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult {
        AppRuntime.shared.player.next(userInitiated: true)
        return .result()
    }
}

@available(iOS 17.0, *)
struct ToggleLikeMuneIntent: AppIntent {
    static var title: LocalizedStringResource = "喜欢当前歌曲"
    static var description = IntentDescription("收藏或取消收藏 Mune 正在播放的歌曲。")
    static var openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult {
        if let song = AppRuntime.shared.player.ui.currentSong {
            AppRuntime.shared.toggleLike(song)
        }
        return .result()
    }
}

@available(iOS 17.0, *)
struct StartRoamMuneIntent: AppIntent {
    static var title: LocalizedStringResource = "开启私人漫游"
    static var description = IntentDescription("打开 Mune 并跳转到为你推荐页面。")
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        AppRuntime.shared.activeTab = .forYou
        return .result()
    }
}

@available(iOS 17.0, *)
struct MuneAppShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: PlayPauseMuneIntent(),
            phrases: [
                "用 \(.applicationName) 播放音乐",
                "暂停 \(.applicationName)"
            ],
            shortTitle: "播放/暂停",
            systemImageName: "playpause.fill"
        )
        AppShortcut(
            intent: NextTrackMuneIntent(),
            phrases: [
                "\(.applicationName) 下一首",
                "用 \(.applicationName) 切歌"
            ],
            shortTitle: "下一首",
            systemImageName: "forward.fill"
        )
        AppShortcut(
            intent: ToggleLikeMuneIntent(),
            phrases: [
                "收藏 \(.applicationName) 当前歌曲"
            ],
            shortTitle: "红心当前曲",
            systemImageName: "heart.fill"
        )
        AppShortcut(
            intent: StartRoamMuneIntent(),
            phrases: [
                "打开 \(.applicationName) 私人漫游"
            ],
            shortTitle: "私人漫游",
            systemImageName: "sparkles"
        )
    }
}
