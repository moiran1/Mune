import Foundation

let defaultBrowserUserAgent =
    "Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Mobile/15E148 Safari/604.1"

struct NetRequest: Sendable {
    var url: String
    var method: String
    var headers: [String: String]
    var bodyText: String?
    var bodyBase64: String?
    var timeoutMs: Int64
    var followRedirect: Bool

    init(
        url: String,
        method: String = "GET",
        headers: [String: String] = [:],
        bodyText: String? = nil,
        bodyBase64: String? = nil,
        timeoutMs: Int64 = 20_000,
        followRedirect: Bool = true
    ) {
        self.url = url
        self.method = method
        self.headers = headers
        self.bodyText = bodyText
        self.bodyBase64 = bodyBase64
        self.timeoutMs = timeoutMs
        self.followRedirect = followRedirect
    }
}

struct NetResponse: Sendable {
    var url: String
    var status: Int
    var statusText: String
    var headers: [String: String]
    var setCookies: [String]
    var bodyBase64: String
    var bodyText: String?
}

struct DownloadedAsset: Sendable {
    let data: Data
    let statusCode: Int
    let contentType: String
    let finalUrl: String
}

private final class NoRedirectDelegate: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

final class NativeNetProvider: @unchecked Sendable {
    static let shared = NativeNetProvider()

    private let session: URLSession
    private let noRedirectSession: URLSession
    private let noRedirectDelegate = NoRedirectDelegate()

    init() {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 20
        cfg.timeoutIntervalForResource = 60
        cfg.httpCookieAcceptPolicy = .never
        cfg.httpShouldSetCookies = false
        self.session = URLSession(configuration: cfg)

        let nrCfg = URLSessionConfiguration.ephemeral
        nrCfg.timeoutIntervalForRequest = 20
        nrCfg.timeoutIntervalForResource = 60
        nrCfg.httpCookieAcceptPolicy = .never
        nrCfg.httpShouldSetCookies = false
        self.noRedirectSession = URLSession(configuration: nrCfg, delegate: noRedirectDelegate, delegateQueue: nil)
    }

    func fetch(_ req: NetRequest) async throws -> NetResponse {
        guard let url = URL(string: req.url) else {
            throw HostCryptoError.invalidInput("无效的 URL：\(req.url)")
        }
        var request = URLRequest(url: url)
        request.httpMethod = req.method.uppercased()
        let timeoutSec = TimeInterval(max(3_000, min(req.timeoutMs, 60_000))) / 1000.0
        request.timeoutInterval = timeoutSec

        var hasUA = false
        var contentType: String?
        for (k, v) in req.headers {
            if k.lowercased() == "user-agent" { hasUA = true }
            if k.lowercased() == "content-type" { contentType = v }
            request.setValue(v, forHTTPHeaderField: k)
        }
        if !hasUA {
            request.setValue(defaultBrowserUserAgent, forHTTPHeaderField: "User-Agent")
        }

        let upper = request.httpMethod ?? "GET"
        if upper != "GET" && upper != "HEAD" {
            if let b64 = req.bodyBase64, !b64.isEmpty {
                request.httpBody = HostCrypto.decodeBase64(b64)
                if contentType == nil {
                    request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
                }
            } else if let text = req.bodyText {
                request.httpBody = Data(text.utf8)
                if contentType == nil {
                    request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
                }
            }
        }

        let targetSession = req.followRedirect ? session : noRedirectSession
        let (data, response) = try await targetSession.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            return NetResponse(
                url: req.url,
                status: 0,
                statusText: "",
                headers: [:],
                setCookies: [],
                bodyBase64: HostCrypto.encodeBase64(data),
                bodyText: nil
            )
        }

        var headerMap: [String: String] = [:]
        var setCookies: [String] = []
        for (kAny, vAny) in http.allHeaderFields {
            let name = String(describing: kAny)
            let value = String(describing: vAny)
            headerMap[name] = value
            headerMap[name.lowercased()] = value
            if name.lowercased() == "set-cookie" {
                setCookies.append(value)
            }
        }
        // 使用 HTTPCookie 解析更完整的多 Set-Cookie
        let finalUrl = http.url ?? url
        let parsedCookies = HTTPCookie.cookies(withResponseHeaderFields: headerMap, for: finalUrl)
        if !parsedCookies.isEmpty {
            let formatted = parsedCookies.map { c in
                var parts = ["\(c.name)=\(c.value)"]
                if !c.domain.isEmpty { parts.append("Domain=\(c.domain)") }
                if !c.path.isEmpty { parts.append("Path=\(c.path)") }
                return parts.joined(separator: "; ")
            }
            setCookies = formatted
        }

        let ct = (headerMap["content-type"] ?? "").lowercased()
        let isText = data.count <= 4 * 1024 * 1024 && (
            ct.contains("json") || ct.contains("text") || ct.contains("xml") ||
                ct.contains("javascript") || ct.contains("urlencoded") || ct.isEmpty
        )
        let bodyText: String? = isText ? String(data: data, encoding: .utf8) : nil

        return NetResponse(
            url: finalUrl.absoluteString,
            status: http.statusCode,
            statusText: HTTPURLResponse.localizedString(forStatusCode: http.statusCode),
            headers: headerMap,
            setCookies: setCookies,
            bodyBase64: bodyText != nil ? "" : HostCrypto.encodeBase64(data),
            bodyText: bodyText
        )
    }

    func downloadData(url: String, headers: [String: String] = [:], timeoutSec: TimeInterval = 45) async throws -> (Data, HTTPURLResponse?) {
        guard let targetUrl = URL(string: url) else {
            throw HostCryptoError.invalidInput("无效的下载地址：\(url)")
        }
        var request = URLRequest(url: targetUrl)
        request.timeoutInterval = timeoutSec
        var hasUA = false
        for (k, v) in headers {
            if k.lowercased() == "user-agent" { hasUA = true }
            request.setValue(v, forHTTPHeaderField: k)
        }
        if !hasUA {
            request.setValue(defaultBrowserUserAgent, forHTTPHeaderField: "User-Agent")
        }
        let (data, resp) = try await session.data(for: request)
        return (data, resp as? HTTPURLResponse)
    }

    /// 干净的插件/索引下载通道（对齐原版 Coda `PluginManager.download`）：
    /// - 保留默认 Cookie 与重定向，不强行伪装 Mobile Safari UA（避免网关返回 HTML 挑战页）；
    /// - 403/406 自动带浏览器 UA 重试一次；
    /// - `raw.githubusercontent.com` 失败自动回退 `cdn.jsdelivr.net` 镜像；
    /// - 识别 GitHub LFS 指针文本并自动切换 `media.githubusercontent.com` 重下。
    func downloadPluginAsset(url rawUrl: String, timeoutSec: TimeInterval = 45) async throws -> DownloadedAsset {
        let normalized = PluginManifestValidator.resolveUrl(rawUrl)
        guard let primaryUrl = URL(string: normalized) else {
            throw HostCryptoError.invalidInput("无效的下载地址：\(rawUrl)")
        }

        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = timeoutSec
        cfg.timeoutIntervalForResource = max(timeoutSec, 60)
        let cleanSession = URLSession(configuration: cfg)
        defer { cleanSession.finishTasksAndInvalidate() }

        func performFetch(_ target: URL, withBrowserUA: Bool) async throws -> DownloadedAsset {
            var req = URLRequest(url: target, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeoutSec)
            req.setValue("*/*", forHTTPHeaderField: "Accept")
            if withBrowserUA {
                req.setValue(defaultBrowserUserAgent, forHTTPHeaderField: "User-Agent")
            }
            let (data, resp) = try await cleanSession.data(for: req)
            let http = resp as? HTTPURLResponse
            let status = http?.statusCode ?? 0
            let ct = http?.mimeType ?? (http?.value(forHTTPHeaderField: "Content-Type") ?? "")
            let finalUrl = http?.url?.absoluteString ?? target.absoluteString
            return DownloadedAsset(data: data, statusCode: status, contentType: ct, finalUrl: finalUrl)
        }

        var asset: DownloadedAsset
        do {
            asset = try await performFetch(primaryUrl, withBrowserUA: false)
            if asset.statusCode == 403 || asset.statusCode == 406 {
                asset = try await performFetch(primaryUrl, withBrowserUA: true)
            }
        } catch {
            if let mirror = PluginManifestValidator.jsdelivrMirrorUrl(for: normalized),
               let mirrorUrl = URL(string: mirror) {
                asset = try await performFetch(mirrorUrl, withBrowserUA: false)
            } else {
                throw error
            }
        }

        if !(200...299).contains(asset.statusCode) {
            if let mirror = PluginManifestValidator.jsdelivrMirrorUrl(for: normalized),
               let mirrorUrl = URL(string: mirror),
               let fallback = try? await performFetch(mirrorUrl, withBrowserUA: false),
               (200...299).contains(fallback.statusCode) {
                asset = fallback
            } else {
                throw HostCryptoError.invalidInput("HTTP \(asset.statusCode)（\(asset.finalUrl)）")
            }
        }

        // GitHub LFS 指针自动跳转 media.githubusercontent.com
        if asset.data.count < 512,
           let text = String(data: asset.data, encoding: .utf8),
           text.hasPrefix("version https://git-lfs.github.com/spec/v1"),
           let lfsUrlStr = PluginManifestValidator.lfsMediaUrl(for: normalized),
           let lfsUrl = URL(string: lfsUrlStr) {
            let lfsAsset = try await performFetch(lfsUrl, withBrowserUA: false)
            if (200...299).contains(lfsAsset.statusCode) {
                asset = lfsAsset
            }
        }

        return asset
    }

    /// 轻量音频探测（Range: bytes=0-41，短超时）：仅对明确 403/404/410/5xx、HTML/JSON 错误页或确认过小的试听文件拦截；
    /// 对超时、405 或不支持 Range 的服务器放行，避免误杀可用音源。
    func probeAudioStream(
        url: String,
        headers: [String: String] = [:],
        expectedDurationMs: Int64,
        timeoutSec: TimeInterval = 3.0
    ) async -> StreamValidationResult {
        let cleanUrl = ContentDecryption.stripFragmentUrl(url)
        guard let targetUrl = URL(string: cleanUrl),
              let scheme = targetUrl.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            return StreamValidationResult(isTrialOrIncomplete: true, reason: "音频链接格式无效")
        }
        var request = URLRequest(url: targetUrl)
        request.timeoutInterval = timeoutSec
        request.setValue("bytes=0-41", forHTTPHeaderField: "Range")
        var hasUA = false
        for (k, v) in headers {
            if k.lowercased() == "user-agent" { hasUA = true }
            request.setValue(v, forHTTPHeaderField: k)
        }
        if !hasUA {
            request.setValue(defaultBrowserUserAgent, forHTTPHeaderField: "User-Agent")
        }
        do {
            let (bytes, response) = try await session.bytes(for: request)
            defer { bytes.task.cancel() }
            guard let http = response as? HTTPURLResponse else { return .ok }
            let totalBytes = AudioStreamValidator.parseTotalBytes(
                contentRange: http.value(forHTTPHeaderField: "Content-Range"),
                contentLength: http.expectedContentLength > 0 ? http.expectedContentLength : nil,
                statusCode: http.statusCode
            )
            let check = AudioStreamValidator.evaluateRemoteProbe(
                statusCode: http.statusCode,
                contentType: http.mimeType,
                totalBytes: totalBytes,
                expectedDurationMs: expectedDurationMs
            )
            if check.isTrialOrIncomplete {
                return check
            }
            var detectedBadge: String? = nil
            if (200...299).contains(http.statusCode) {
                NeteaseCDNHost.markReachable(targetUrl)
                var header = Data()
                header.reserveCapacity(42)
                for try await b in bytes {
                    header.append(b)
                    if header.count == 42 { break }
                }
                if let flac = AudioStreamValidator.parseFlacHeader(header) {
                    detectedBadge = flac.badgeText
                }
            }
            return StreamValidationResult(isTrialOrIncomplete: false, reason: "", detectedFormatBadge: detectedBadge)
        } catch {
            // 超时或断流不直接误杀，交给后续播放器/CDN 容灾处理
            return .ok
        }
    }
}
