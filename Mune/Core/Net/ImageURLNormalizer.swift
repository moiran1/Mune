import Foundation

/// 跨平台封面 URL 归一化、防盗链请求头与多候选回退工具（纯 Foundation，可直接纳入 macOS 单元测试）。
/// 借鉴 iOS 原版 Coda 的 `resizedImageURL` 与网易云 `percentEncodedQuery` 逐字节保留策略，
/// 彻底避免 `URLComponents.queryItems` 转义 `imageView` 中的 `=` 导致 CDN 返回 HTTP 400。
enum ImageURLNormalizer {
    private static let qqImageTiers: [Int] = [150, 300, 500, 800]
    private static let qqPhotoPattern = "^(/music/photo_new/T00[12])M000(.+)$"
    private static let desktopUA = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Mobile/15E148 Safari/604.1"

    /// 按优先级生成封面下载候选 URL：首选归一化 HTTPS 尺寸链接 → 原始 HTTPS 链接 → 原始链接兜底。
    static func fallbackURLs(for raw: String?, targetPixelSize: Int? = nil) -> [URL] {
        guard var trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return []
        }
        if trimmed.hasPrefix("//") {
            trimmed = "https:\(trimmed)"
        }
        guard let originalURL = URL(string: trimmed),
              let scheme = originalURL.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            return []
        }

        var result: [URL] = []
        var seen = Set<String>()

        func appendUnique(_ url: URL?) {
            guard let url = url else { return }
            let key = url.absoluteString
            if seen.insert(key).inserted {
                result.append(url)
            }
        }

        // 1. 若指定了尺寸，先加入按 CDN 规则改写的 HTTPS 链接
        if let size = targetPixelSize, size > 0 {
            appendUnique(resizedURL(from: originalURL, size: size))
        }

        // 2. HTTPS 升级但保留原路径和查询参数（防某些封面不支持 param/R 改写）
        if scheme == "http", var comps = URLComponents(url: originalURL, resolvingAgainstBaseURL: false) {
            comps.scheme = "https"
            appendUnique(comps.url)
        } else {
            appendUnique(originalURL)
        }

        // 3. 若原始为 http，保留在最后作为网络层兜底（ATS 已允许 ArbitraryLoads）
        if scheme == "http" {
            appendUnique(originalURL)
        }

        return result
    }

    static func primaryURL(for raw: String?, targetPixelSize: Int? = nil) -> URL? {
        fallbackURLs(for: raw, targetPixelSize: targetPixelSize).first
    }

    static func headers(for url: URL) -> [String: String] {
        var hdr: [String: String] = [
            "User-Agent": desktopUA,
            "Accept": "image/avif,image/webp,image/apng,image/*,*/*;q=0.8"
        ]
        if let ref = referer(forHost: url.host?.lowercased() ?? "") {
            hdr["Referer"] = ref
        }
        return hdr
    }

    static func referer(forHost host: String) -> String? {
        if host.contains("music.126.net") || host.contains("music.163.com") {
            return "https://music.163.com/"
        }
        if host.contains("gtimg.cn") || host.contains("y.qq.com") || host.contains("qq.com") {
            return "https://y.qq.com/"
        }
        if host.contains("kugou.com") {
            return "https://www.kugou.com/"
        }
        return nil
    }

    private static func isNeteaseImageHost(_ host: String) -> Bool {
        host.contains("music.126.net") || host.contains("music.163.com")
    }

    private static func isQQImageHost(_ host: String) -> Bool {
        host.contains("y.gtimg.cn") || host.contains("gtimg.cn") || host.contains("y.qq.com")
    }

    private static func isKugouImageHost(_ host: String) -> Bool {
        host == "kugou.com" || host.hasSuffix(".kugou.com")
    }

    private static func isByteDanceImageHost(_ host: String) -> Bool {
        host.contains("byteimg.com") || host.contains("douyinpic.com") || host.contains("pstatp.com")
    }

    private static func resizedURL(from original: URL, size: Int) -> URL? {
        guard var components = URLComponents(url: original, resolvingAgainstBaseURL: false) else { return nil }
        if components.scheme?.lowercased() == "http" {
            components.scheme = "https"
        }
        let host = components.host?.lowercased() ?? ""

        // 字节 / 汽水音乐签名 CDN：原样保留路径与 query
        if isByteDanceImageHost(host) {
            return components.url
        }

        // 酷狗：替换 {size} 或 /stdmusic|softhead|custom/<数字>/
        if isKugouImageHost(host) {
            var segments = components.path.components(separatedBy: "/")
            if segments.count > 3,
               ["stdmusic", "softhead", "custom"].contains(segments[1]),
               Int(segments[2]) != nil {
                segments[2] = String(size)
                components.path = segments.joined(separator: "/")
            }
            components.path = components.path.replacingOccurrences(of: "{size}", with: String(size))
            return components.url
        }

        // QQ 音乐：固定 R 档位，不追加网易云 param=
        if isQQImageHost(host),
           components.path.range(of: qqPhotoPattern, options: .regularExpression) != nil {
            let tier = qqImageTiers.first { $0 >= size } ?? qqImageTiers[qqImageTiers.count - 1]
            components.path = components.path.replacingOccurrences(
                of: qqPhotoPattern,
                with: "$1R\(tier)x\(tier)M000$2",
                options: .regularExpression
            )
            return components.url
        }

        // 网易云：逐字节保留 percentEncodedQuery，仅替换或追加 param=WxH
        if isNeteaseImageHost(host) {
            var items = components.percentEncodedQuery?.components(separatedBy: "&").filter { pair in
                let trimmedPair = pair.trimmingCharacters(in: .whitespaces)
                guard !trimmedPair.isEmpty else { return false }
                let key = trimmedPair.components(separatedBy: "=").first?.removingPercentEncoding ?? ""
                return key.lowercased() != "param"
            } ?? []
            items.append("param=\(size)y\(size)")
            components.percentEncodedQuery = items.joined(separator: "&")
            return components.url
        }

        return components.url
    }
}
