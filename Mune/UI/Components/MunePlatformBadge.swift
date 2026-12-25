import SwiftUI

/// 全站统一中文平台名与品牌色胶囊徽章（单平台视角自动隐藏）。
struct MunePlatformBadge: View {
    let provider: String
    var hidden: Bool = false

    var body: some View {
        if !hidden && !provider.trimmingCharacters(in: .whitespaces).isEmpty {
            let info = PlatformBrandHelper.info(for: provider)
            let brand = Color(hex: info.hexColor)
            Text(info.shortName)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(brand)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(
                    Capsule()
                        .fill(brand.opacity(0.14))
                )
        }
    }
}
