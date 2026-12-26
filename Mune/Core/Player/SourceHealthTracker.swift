import Foundation

struct SourceHealthStats: Sendable {
    var successCount: Int = 0
    var failureCount: Int = 0
    var consecutiveFailures: Int = 0
    var avgLatencyMs: Double = 0
    var cooldownUntilMs: Int64 = 0
}

/// 跨端统一的音源健康度追踪、短期熔断与单曲失败记忆（纯 Foundation，线程安全）。
/// - 连续失败 >= 2 次进入 3 分钟冷却降权；
/// - 成功一次即清零连续失败并以 EMA 平滑更新平均响应耗时；
/// - 单曲维度失败记忆 TTL 为 10 分钟，避免重复请求无版权/无匹配源。
final class SourceHealthTracker: @unchecked Sendable {
    static let maxConsecutiveFailures = 2
    static let cooldownDurationMs: Int64 = 3 * 60 * 1000
    static let trackFailureTtlMs: Int64 = 10 * 60 * 1000
    static let maxTrackFailureEntries = 500

    private let lock = NSLock()
    private var stats: [String: SourceHealthStats] = [:]
    private var trackFailures: [String: Int64] = [:]

    func recordSuccess(sourceKey: String, latencyMs: Int64, nowMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000)) {
        guard !sourceKey.isEmpty else { return }
        let safeLatency = Double(max(1, latencyMs))
        lock.lock()
        var entry = stats[sourceKey] ?? SourceHealthStats()
        entry.successCount += 1
        entry.consecutiveFailures = 0
        entry.cooldownUntilMs = 0
        if entry.avgLatencyMs <= 0 {
            entry.avgLatencyMs = safeLatency
        } else {
            entry.avgLatencyMs = entry.avgLatencyMs * 0.65 + safeLatency * 0.35
        }
        stats[sourceKey] = entry
        lock.unlock()
    }

    func recordFailure(sourceKey: String, nowMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000)) {
        guard !sourceKey.isEmpty else { return }
        lock.lock()
        var entry = stats[sourceKey] ?? SourceHealthStats()
        entry.failureCount += 1
        entry.consecutiveFailures += 1
        if entry.consecutiveFailures >= Self.maxConsecutiveFailures {
            entry.cooldownUntilMs = nowMs + Self.cooldownDurationMs
        }
        stats[sourceKey] = entry
        lock.unlock()
    }

    func isInCooldown(sourceKey: String, nowMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000)) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard let entry = stats[sourceKey] else { return false }
        return nowMs < entry.cooldownUntilMs
    }

    func stats(for sourceKey: String) -> SourceHealthStats? {
        lock.lock()
        defer { lock.unlock() }
        return stats[sourceKey]
    }

    func recordTrackFailure(songKey: String, sourceKey: String, nowMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000)) {
        guard !songKey.isEmpty, !sourceKey.isEmpty else { return }
        let key = "\(songKey)|\(sourceKey)"
        lock.lock()
        trackFailures[key] = nowMs + Self.trackFailureTtlMs
        if trackFailures.count > Self.maxTrackFailureEntries {
            let expired = trackFailures.filter { $0.value <= nowMs }.map(\.key)
            for k in expired { trackFailures.removeValue(forKey: k) }
            if trackFailures.count > Self.maxTrackFailureEntries {
                let oldest = trackFailures.sorted { $0.value < $1.value }.prefix(trackFailures.count - Self.maxTrackFailureEntries)
                for (k, _) in oldest { trackFailures.removeValue(forKey: k) }
            }
        }
        lock.unlock()
    }

    func hasRecentTrackFailure(songKey: String, sourceKey: String, nowMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000)) -> Bool {
        let key = "\(songKey)|\(sourceKey)"
        lock.lock()
        defer { lock.unlock() }
        guard let exp = trackFailures[key] else { return false }
        if nowMs >= exp {
            trackFailures.removeValue(forKey: key)
            return false
        }
        return true
    }

    /// 排序优先级：未冷却优先 → 健康分高且响应快优先 → 原顺序保序。
    func rankSources(_ keys: [String], nowMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000)) -> [String] {
        guard keys.count > 1 else { return keys }
        lock.lock()
        let snapshot = stats
        lock.unlock()
        return keys.enumerated().sorted { lhs, rhs in
            let lStat = snapshot[lhs.element]
            let rStat = snapshot[rhs.element]
            let lCool = (lStat?.cooldownUntilMs ?? 0) > nowMs
            let rCool = (rStat?.cooldownUntilMs ?? 0) > nowMs
            if lCool != rCool { return !lCool }

            let lScore = Self.healthScore(lStat)
            let rScore = Self.healthScore(rStat)
            if abs(lScore - rScore) > 0.05 { return lScore > rScore }

            let lLat = lStat?.avgLatencyMs ?? 1500
            let rLat = rStat?.avgLatencyMs ?? 1500
            if lLat > 0 && rLat > 0 && abs(lLat - rLat) > 120 { return lLat < rLat }

            return lhs.offset < rhs.offset
        }.map(\.element)
    }

    private static func healthScore(_ stat: SourceHealthStats?) -> Double {
        guard let s = stat else { return 0.7 }
        let total = s.successCount + s.failureCount
        guard total > 0 else { return 0.7 }
        // Laplace 平滑成功率，再轻度惩罚连续失败
        let rate = Double(s.successCount + 1) / Double(total + 2)
        return max(0.05, rate - Double(s.consecutiveFailures) * 0.15)
    }

    func reset() {
        lock.lock()
        stats.removeAll()
        trackFailures.removeAll()
        lock.unlock()
    }
}
