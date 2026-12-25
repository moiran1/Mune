import Foundation

/// 33ms 逐字歌词插值时钟：缓冲期（isBuffering == true）暂停时间外推，避免先多跑再回弹。
struct LyricClock {
    static let scrollLeadMs: Int64 = 80

    private(set) var anchorPositionMs: Int64 = 0
    private(set) var anchorWallMs: Int64 = 0
    private(set) var isPlaying: Bool = false
    private(set) var isBuffering: Bool = false
    private(set) var speed: Float = 1.0

    mutating func sync(positionMs: Int64, isPlaying: Bool, isBuffering: Bool, speed: Float, nowMs: Int64) {
        self.anchorPositionMs = max(0, positionMs)
        self.anchorWallMs = nowMs
        self.isPlaying = isPlaying
        self.isBuffering = isBuffering
        self.speed = max(0.5, min(speed, 2.0))
    }

    func interpolatedPositionMs(nowMs: Int64, offsetMs: Int64 = 0) -> Int64 {
        let base: Int64
        if isPlaying && !isBuffering {
            let elapsed = max(0, nowMs - anchorWallMs)
            // 最多外推 1.2 秒防止后台切回时跳变
            let clamped = min(elapsed, 1200)
            base = anchorPositionMs + Int64(Double(clamped) * Double(speed))
        } else {
            base = anchorPositionMs
        }
        return max(0, base + offsetMs)
    }

    static func activeLineIndex(in lines: [TimedLyricLine], positionMs: Int64, scrollLeadMs: Int64 = Self.scrollLeadMs) -> Int {
        guard !lines.isEmpty else { return -1 }
        let target = positionMs + scrollLeadMs
        var lo = 0
        var hi = lines.count - 1
        var ans = -1
        while lo <= hi {
            let mid = (lo + hi) / 2
            if lines[mid].startMs <= target {
                ans = mid
                lo = mid + 1
            } else {
                hi = mid - 1
            }
        }
        return ans
    }
}
