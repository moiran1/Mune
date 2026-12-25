import SwiftUI

/// 独立悬浮迷你播控条：单独订阅高频 `progressState`，避免主壳随播放进度全量重绘。
struct MiniPlayerBar: View {
    let player: PlayerController
    let onOpenNowPlaying: () -> Void
    let onOpenQueue: () -> Void

    @Environment(\.munePalette) private var palette

    var body: some View {
        let ui = player.ui
        if let song = ui.currentSong {
            Button(action: onOpenNowPlaying) {
                VStack(spacing: 0) {
                    HStack(spacing: 12) {
                        MuneArtwork(urlString: song.coverUrl, size: 42, cornerRadius: 10)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(song.title)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(palette.textPrimary)
                                .lineLimit(1)
                            HStack(spacing: 5) {
                                MunePlatformBadge(provider: song.provider)
                                Text(ui.status == .loading ? "正在加载音源…" : (song.artistText.isEmpty ? "未知歌手" : song.artistText))
                                    .font(.system(size: 12))
                                    .foregroundStyle(palette.textSecondary)
                                    .lineLimit(1)
                            }
                        }

                        Spacer(minLength: 4)

                        Button {
                            player.togglePlayPause()
                        } label: {
                            Group {
                                if ui.status == .loading {
                                    ProgressView()
                                        .tint(palette.textPrimary)
                                        .scaleEffect(0.8)
                                } else {
                                    Image(systemName: ui.isPlaying ? "pause.fill" : "play.fill")
                                        .font(.system(size: 17, weight: .semibold))
                                        .foregroundStyle(palette.textPrimary)
                                }
                            }
                            .frame(width: 34, height: 34)
                            .contentShape(Circle())
                        }
                        .buttonStyle(.plain)

                        Button {
                            player.next(userInitiated: true)
                        } label: {
                            Image(systemName: "forward.fill")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(palette.textPrimary)
                                .frame(width: 34, height: 34)
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 12)
                    .frame(height: 54)

                    // 独立进度子视图，内缩圆角防止溢出胶囊边缘
                    MiniProgressBarStrip(progress: player.progress, accent: palette.accent)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 4)
                }
            }
            .buttonStyle(.plain)
            .frame(height: 60)
            .background(
                Capsule()
                    .fill(palette.isLight ? Color.white.opacity(0.92) : Color(hex: 0x1A1F2B).opacity(0.94))
                    .shadow(color: Color.black.opacity(palette.isLight ? 0.12 : 0.35), radius: 14, y: 6)
            )
            .overlay(
                Capsule()
                    .stroke(palette.cardStroke, lineWidth: 0.9)
            )
        }
    }
}

private struct MiniProgressBarStrip: View {
    let progress: PlayerProgressState
    let accent: Color

    var body: some View {
        let ratio: Double = progress.durationMs > 0
            ? min(1.0, max(0.0, Double(progress.positionMs) / Double(progress.durationMs)))
            : 0.0
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.secondary.opacity(0.22))
                    .frame(height: 2.5)
                Capsule()
                    .fill(accent)
                    .frame(width: max(2, geo.size.width * ratio), height: 2.5)
            }
        }
        .frame(height: 2.5)
    }
}
