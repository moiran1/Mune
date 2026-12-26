import Foundation
import SwiftUI
import UIKit

struct ArtworkPaletteColors: Sendable {
    let primary: Color
    let secondary: Color
    let accent: Color
    let isLight: Bool

    static let fallback = ArtworkPaletteColors(
        primary: Color(hex: 0x3A2330),
        secondary: Color(hex: 0x1D2236),
        accent: Color(hex: 0xFA3F59),
        isLight: false
    )
}

/// 轻量封面实时主色提取器（16x16 RGBA 采样 + NSCache 缓存），供流光背景与详情页沉浸底色复用。
enum ArtworkColorExtractor {
    private final class Box: NSObject {
        let value: ArtworkPaletteColors
        init(_ value: ArtworkPaletteColors) { self.value = value }
    }

    private static let cache: NSCache<NSString, Box> = {
        let c = NSCache<NSString, Box>()
        c.countLimit = 120
        return c
    }()

    static func cached(forKey key: String) -> ArtworkPaletteColors? {
        cache.object(forKey: key as NSString)?.value
    }

    static func extract(from image: UIImage, cacheKey: String? = nil) -> ArtworkPaletteColors {
        if let key = cacheKey, let hit = cached(forKey: key) {
            return hit
        }
        guard let cg = image.cgImage else { return .fallback }
        let side = 16
        let bytesPerPixel = 4
        let bytesPerRow = side * bytesPerPixel
        var buffer = [UInt8](repeating: 0, count: side * side * bytesPerPixel)
        guard let ctx = CGContext(
            data: &buffer,
            width: side,
            height: side,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        ) else {
            return .fallback
        }
        ctx.interpolationQuality = .low
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: side, height: side))

        var sumR: Double = 0, sumG: Double = 0, sumB: Double = 0, totalW: Double = 0
        var bestR: Double = 0.98, bestG: Double = 0.25, bestB: Double = 0.35, bestScore: Double = -1
        var secR: Double = 0.15, secG: Double = 0.18, secB: Double = 0.28, secScore: Double = -1

        for y in 0..<side {
            for x in 0..<side {
                let idx = (y * side + x) * bytesPerPixel
                let a = Double(buffer[idx + 3]) / 255.0
                if a < 0.3 { continue }
                let r = Double(buffer[idx]) / 255.0
                let g = Double(buffer[idx + 1]) / 255.0
                let b = Double(buffer[idx + 2]) / 255.0
                let mx = max(r, g, b)
                let mn = min(r, g, b)
                let sat = mx > 0 ? (mx - mn) / mx : 0
                let lum = 0.299 * r + 0.587 * g + 0.114 * b

                let weight = 0.3 + sat * 1.4
                sumR += r * weight
                sumG += g * weight
                sumB += b * weight
                totalW += weight

                // 避开过白和过黑像素选取高饱和点缀色
                let lumFactor = (lum > 0.18 && lum < 0.88) ? 1.0 : 0.35
                let score = (sat * 1.6 + 0.2) * lumFactor
                if score > bestScore {
                    secR = bestR; secG = bestG; secB = bestB; secScore = bestScore
                    bestR = r; bestG = g; bestB = b; bestScore = score
                } else if score > secScore && (abs(r - bestR) + abs(g - bestG) + abs(b - bestB) > 0.28) {
                    secR = r; secG = g; secB = b; secScore = score
                }
            }
        }

        guard totalW > 0 else { return .fallback }
        let avgR = sumR / totalW
        let avgG = sumG / totalW
        let avgB = sumB / totalW
        let avgLum = 0.299 * avgR + 0.587 * avgG + 0.114 * avgB

        // 压制极亮主色保障播放页白字可读性
        let darkScale = avgLum > 0.62 ? 0.58 : (avgLum > 0.45 ? 0.76 : 0.96)
        let primary = Color(red: avgR * darkScale, green: avgG * darkScale, blue: avgB * darkScale)
        let secondary = Color(red: secR * 0.68, green: secG * 0.68, blue: secB * 0.68)
        let accent = Color(red: min(1.0, bestR * 1.08), green: min(1.0, bestG * 1.08), blue: min(1.0, bestB * 1.08))
        let result = ArtworkPaletteColors(primary: primary, secondary: secondary, accent: accent, isLight: avgLum > 0.62)
        if let key = cacheKey {
            cache.setObject(Box(result), forKey: key as NSString)
        }
        return result
    }
}
