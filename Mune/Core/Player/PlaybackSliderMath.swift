import Foundation

/// 进度条点击与拖动坐标换算纯函数，供 UI 与单元测试共用。
enum PlaybackSliderMath {
    static func msForLocation(x: Double, width: Double, durationMs: Int64) -> Int64 {
        guard width > 0, durationMs > 0 else { return 0 }
        let ratio = max(0.0, min(1.0, x / width))
        return Int64((Double(durationMs) * ratio).rounded())
    }

    static func fraction(positionMs: Int64, durationMs: Int64) -> Double {
        guard durationMs > 0 else { return 0 }
        return max(0.0, min(1.0, Double(positionMs) / Double(durationMs)))
    }
}
