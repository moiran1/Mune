import SwiftUI

struct MuneArtwork: View {
    let urlString: String?
    var size: CGFloat = 48
    var cornerRadius: CGFloat = 10
    var fallbackIcon: String = "music.note"

    @Environment(\.munePalette) private var palette

    var body: some View {
        Group {
            if let raw = urlString, let url = URL(string: raw), !raw.isEmpty {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .scaledToFill()
                    case .empty, .failure:
                        placeholder
                    @unknown default:
                        placeholder
                    }
                }
            } else {
                placeholder
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }

    private var placeholder: some View {
        ZStack {
            LinearGradient(
                colors: [palette.accent.opacity(0.28), palette.surfaceElevated],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Image(systemName: fallbackIcon)
                .font(.system(size: max(14, size * 0.34), weight: .medium))
                .foregroundStyle(palette.accent.opacity(0.85))
        }
    }
}

enum TimeFormatHelper {
    static func formatMs(_ ms: Int64) -> String {
        let totalSec = max(0, Int(ms / 1000))
        let m = totalSec / 60
        let s = totalSec % 60
        return String(format: "%02d:%02d", m, s)
    }

    static func formatDurationHours(_ ms: Int64) -> String {
        let mins = Int(ms / 60_000)
        if mins < 60 { return "\(mins) 分钟" }
        let h = mins / 60
        let m = mins % 60
        return m > 0 ? "\(h) 小时 \(m) 分钟" : "\(h) 小时"
    }

    static func formatBytes(_ bytes: Int64) -> String {
        let mb = Double(bytes) / (1024.0 * 1024.0)
        if mb < 1.0 {
            return String(format: "%.0f KB", Double(bytes) / 1024.0)
        }
        return String(format: "%.1f MB", mb)
    }
}

struct MuneSongRow: View {
    let song: Song
    var index: Int? = nil
    var isCurrent: Bool = false
    var hideBadge: Bool = false
    var onTap: () -> Void
    var onMore: (() -> Void)? = nil

    @Environment(\.munePalette) private var palette

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 12) {
                if let idx = index {
                    Text("\(idx)")
                        .font(.system(size: 13, weight: .semibold).monospacedDigit())
                        .foregroundStyle(isCurrent ? palette.accent : palette.textTertiary)
                        .frame(width: 24)
                } else {
                    MuneArtwork(urlString: song.coverUrl, size: 46, cornerRadius: 9)
                }

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(song.title)
                            .font(.system(size: 15, weight: isCurrent ? .semibold : .medium))
                            .foregroundStyle(isCurrent ? palette.accent : palette.textPrimary)
                            .lineLimit(1)
                        if song.vip {
                            Text("VIP")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(palette.warning)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(palette.warning.opacity(0.16)))
                        }
                    }

                    HStack(spacing: 6) {
                        MunePlatformBadge(provider: song.provider, hidden: hideBadge)
                        Text(song.artistText.isEmpty ? "未知歌手" : song.artistText)
                            .font(.system(size: 12))
                            .foregroundStyle(palette.textSecondary)
                            .lineLimit(1)
                        if let alb = song.album?.name, !alb.isEmpty {
                            Text("· \(alb)")
                                .font(.system(size: 12))
                                .foregroundStyle(palette.textTertiary)
                                .lineLimit(1)
                        }
                    }
                }

                Spacer(minLength: 4)

                if let onMore = onMore {
                    Button(action: onMore) {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 15))
                            .foregroundStyle(palette.textSecondary)
                            .frame(width: 32, height: 32)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(isCurrent ? palette.accentSoft : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
