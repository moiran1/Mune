import SwiftUI

struct MunePalette {
    let isLight: Bool
    let accent: Color
    let accentSoft: Color
    let canvasBg: Color
    let surface: Color
    let surfaceElevated: Color
    let cardStroke: Color
    let modalBg: Color
    let modalScrim: Color
    let textPrimary: Color
    let textSecondary: Color
    let textTertiary: Color
    let danger: Color
    let success: Color
    let warning: Color
}

extension Color {
    init(hex: UInt32, opacity: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: opacity)
    }
}

enum MuneTheme {
    static func palette(for themeId: AppThemeId, followSystem: Bool, systemScheme: ColorScheme) -> MunePalette {
        let effectiveLight: Bool
        if followSystem {
            effectiveLight = (systemScheme == .light)
        } else {
            effectiveLight = themeId.isLight
        }
        let accentHex: UInt32
        switch themeId {
        case .coral: accentHex = 0xFA3F59
        case .mono: accentHex = effectiveLight ? 0x18181B : 0xF4F4F5
        case .glacier: accentHex = 0x38BDF8
        case .violet: accentHex = 0xA855F7
        case .emerald: accentHex = 0x10B981
        case .daylight: accentHex = 0x2563EB
        }
        let accent = Color(hex: accentHex)

        if effectiveLight {
            return MunePalette(
                isLight: true,
                accent: accent,
                accentSoft: accent.opacity(0.14),
                canvasBg: Color(hex: 0xF5F7FB),
                surface: Color.white.opacity(0.86),
                surfaceElevated: Color.white,
                cardStroke: Color.black.opacity(0.06),
                modalBg: Color.white,
                modalScrim: Color.black.opacity(0.32),
                textPrimary: Color(hex: 0x111827),
                textSecondary: Color(hex: 0x4B5563),
                textTertiary: Color(hex: 0x9CA3AF),
                danger: Color(hex: 0xEF4444),
                success: Color(hex: 0x10B981),
                warning: Color(hex: 0xF59E0B)
            )
        } else {
            return MunePalette(
                isLight: false,
                accent: accent,
                accentSoft: accent.opacity(0.20),
                canvasBg: Color(hex: 0x0B0D12),
                surface: Color(hex: 0x151923).opacity(0.92),
                surfaceElevated: Color(hex: 0x1C212E),
                cardStroke: Color.white.opacity(0.08),
                modalBg: Color(hex: 0x161A24),
                modalScrim: Color.black.opacity(0.62),
                textPrimary: Color(hex: 0xF4F6FA),
                textSecondary: Color(hex: 0xA0AABF),
                textTertiary: Color(hex: 0x647088),
                danger: Color(hex: 0xF87171),
                success: Color(hex: 0x34D399),
                warning: Color(hex: 0xFBBF24)
            )
        }
    }
}

private struct MunePaletteKey: EnvironmentKey {
    static let defaultValue = MuneTheme.palette(for: .coral, followSystem: false, systemScheme: .dark)
}

extension EnvironmentValues {
    var munePalette: MunePalette {
        get { self[MunePaletteKey.self] }
        set { self[MunePaletteKey.self] = newValue }
    }
}
