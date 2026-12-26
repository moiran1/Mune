import Foundation

/// 网易云音频 CDN 孪生域名容灾切换（移植自 iOS 原版 Coda `NeteaseCDNHost.swift`）。
/// 例如 `m7.music.126.net` ↔ `m7c.music.126.net`、`m801.music.126.net` ↔ `m801c.music.126.net`。
enum NeteaseCDNHost {
    private static let unreachableTTL: TimeInterval = 10 * 60
    private static let suffix = ".music.126.net"

    private struct HostState {
        var failedAt: TimeInterval?
        var answeredAt: TimeInterval?
    }

    private static let lock = NSLock()
    private static var hosts: [String: HostState] = [:]

    private static var uptime: TimeInterval {
        ProcessInfo.processInfo.systemUptime
    }

    static func alternate(for url: URL) -> URL? {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let host = components.host?.lowercased(),
              host.hasSuffix(suffix),
              host.hasPrefix("m") else { return nil }
        let prefixLen = 1
        let start = host.index(host.startIndex, offsetBy: prefixLen)
        let end = host.index(host.endIndex, offsetBy: -suffix.count)
        guard start < end else { return nil }
        var label = host[start..<end]
        let isTwin = label.last == "c"
        if isTwin { label = label.dropLast() }
        guard !label.isEmpty, label.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        components.host = "m\(label)\(isTwin ? "" : "c")\(suffix)"
        return components.url
    }

    static func isHostUnreachable(_ error: Error) -> Bool {
        var queue = [error as NSError]
        var visited = 0
        let unreachableCodes: Set<Int> = [
            NSURLErrorCannotFindHost,
            NSURLErrorDNSLookupFailed,
            NSURLErrorCannotConnectToHost,
            NSURLErrorTimedOut,
            NSURLErrorServerCertificateUntrusted
        ]
        while !queue.isEmpty && visited < 16 {
            let err = queue.removeFirst()
            visited += 1
            if err.domain == NSURLErrorDomain && unreachableCodes.contains(err.code) {
                return true
            }
            if err.domain == "kCFErrorDomainCFNetwork" &&
                (unreachableCodes.contains(err.code) || err.code == 1 || err.code == 2) {
                return true
            }
            if let inner = err.userInfo[NSUnderlyingErrorKey] as? NSError {
                queue.append(inner)
            }
            if let list = err.userInfo[NSMultipleUnderlyingErrorsKey] as? [NSError] {
                queue.append(contentsOf: list)
            }
        }
        return false
    }

    static func failover(from url: URL, after error: Error, now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> URL? {
        guard isHostUnreachable(error),
              let twin = alternate(for: url),
              let host = url.host?.lowercased(),
              let twinHost = twin.host?.lowercased() else { return nil }
        lock.lock()
        var st = hosts[host] ?? HostState()
        st.failedAt = now
        hosts[host] = st
        let twinFailed = isFresh(hosts[twinHost], now: now)
        lock.unlock()
        return twinFailed ? nil : twin
    }

    static func markReachable(_ url: URL, now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        guard alternate(for: url) != nil, let host = url.host?.lowercased() else { return }
        lock.lock()
        hosts[host] = HostState(failedAt: nil, answeredAt: now)
        lock.unlock()
    }

    static func preferred(for url: URL, now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> URL {
        guard let twin = alternate(for: url),
              let host = url.host?.lowercased(),
              let twinHost = twin.host?.lowercased() else { return url }
        lock.lock()
        let state = hosts[host]
        let twinState = hosts[twinHost]
        let useTwin: Bool
        if !isFresh(state, now: now) {
            useTwin = false
        } else if !isFresh(twinState, now: now) {
            useTwin = true
        } else {
            useTwin = (twinState?.answeredAt ?? -.infinity) > (state?.answeredAt ?? -.infinity)
        }
        lock.unlock()
        return useTwin ? twin : url
    }

    static func reset() {
        lock.lock()
        hosts.removeAll()
        lock.unlock()
    }

    private static func isFresh(_ state: HostState?, now: TimeInterval) -> Bool {
        guard let failedAt = state?.failedAt else { return false }
        return now - failedAt < unreachableTTL
    }
}
