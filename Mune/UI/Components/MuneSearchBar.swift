import SwiftUI

/// 全站统一胶囊搜索 / 筛选栏：主搜索栏 42pt，页内筛选栏 34pt。
struct MuneSearchBar: View {
    @Binding var text: String
    var placeholder: String = "搜索歌曲、歌手、专辑或歌单"
    var barHeight: CGFloat = 42
    var darkOverlay: Bool = false
    var onSubmit: (() -> Void)? = nil

    @Environment(\.munePalette) private var palette

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: barHeight >= 40 ? 15 : 13, weight: .medium))
                .foregroundStyle(darkOverlay ? Color.white.opacity(0.75) : palette.textSecondary)

            TextField(
                "",
                text: $text,
                prompt: Text(placeholder)
                    .foregroundStyle(darkOverlay ? Color.white.opacity(0.55) : palette.textTertiary)
            )
            .font(.system(size: barHeight >= 40 ? 15 : 13))
            .foregroundStyle(darkOverlay ? Color.white : palette.textPrimary)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .submitLabel(.search)
            .onSubmit { onSubmit?() }

            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(darkOverlay ? Color.white.opacity(0.7) : palette.textTertiary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .frame(height: barHeight)
        .background(
            Capsule()
                .fill(darkOverlay ? Color.white.opacity(0.16) : palette.surfaceElevated)
        )
        .overlay(
            Capsule()
                .stroke(darkOverlay ? Color.white.opacity(0.22) : palette.cardStroke, lineWidth: 0.8)
        )
    }
}
