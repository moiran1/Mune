import Foundation
import AVFoundation
import UniformTypeIdentifiers

/// 自定义 AVAssetResourceLoaderDelegate：
/// 1. 注入插件返回的 Referer / Cookie / User-Agent 请求头；
/// 2. 在 `streamCacheEnabled == true` 时对完整顺序流进行轻量边播边缓（LRU 落盘）。
final class MuneResourceLoader: NSObject, AVAssetResourceLoaderDelegate, URLSessionDataDelegate {
    static let customScheme = "mune-stream"

    private let originalUrl: URL
    private let headers: [String: String]
    private let cacheKey: String?
    private let cacheEnabled: Bool
    private let queue = DispatchQueue(label: "com.moiran.mune.resourceloader")

    private var activeTasks: [ObjectIdentifier: RequestContext] = [:]
    private var session: URLSession!

    private final class RequestContext {
        let loadingRequest: AVAssetResourceLoadingRequest
        var receivedBytes = 0
        var isFullStream: Bool
        var buffer: Data?

        init(loadingRequest: AVAssetResourceLoadingRequest, isFullStream: Bool) {
            self.loadingRequest = loadingRequest
            self.isFullStream = isFullStream
            self.buffer = isFullStream ? Data() : nil
        }
    }

    init(originalUrl: URL, headers: [String: String], cacheKey: String?, cacheEnabled: Bool) {
        self.originalUrl = originalUrl
        self.headers = headers
        self.cacheKey = cacheKey
        self.cacheEnabled = cacheEnabled
        super.init()
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 20
        self.session = URLSession(configuration: cfg, delegate: self, delegateQueue: nil)
    }

    static func rewriteUrl(_ url: URL) -> URL? {
        guard var comps = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        comps.scheme = customScheme
        return comps.url
    }

    func invalidate() {
        queue.async { [weak self] in
            self?.session.invalidateAndCancel()
            self?.activeTasks.removeAll()
        }
    }

    func resourceLoader(
        _ resourceLoader: AVAssetResourceLoader,
        shouldWaitForLoadingOfRequestedResource loadingRequest: AVAssetResourceLoadingRequest
    ) -> Bool {
        var req = URLRequest(url: originalUrl)
        var hasUA = false
        for (k, v) in headers {
            if k.lowercased() == "user-agent" { hasUA = true }
            req.setValue(v, forHTTPHeaderField: k)
        }
        if !hasUA {
            req.setValue(defaultBrowserUserAgent, forHTTPHeaderField: "User-Agent")
        }

        var isFullStream = false
        if let dataReq = loadingRequest.dataRequest {
            let start = dataReq.requestedOffset
            let len = dataReq.requestedLength
            if dataReq.requestsAllDataToEndOfResource {
                if start > 0 {
                    req.setValue("bytes=\(start)-", forHTTPHeaderField: "Range")
                } else {
                    isFullStream = cacheEnabled && cacheKey != nil
                }
            } else {
                let end = start + Int64(len) - 1
                req.setValue("bytes=\(start)-\(end)", forHTTPHeaderField: "Range")
            }
        }

        let task = session.dataTask(with: req)
        let ctx = RequestContext(loadingRequest: loadingRequest, isFullStream: isFullStream)
        queue.async { [weak self] in
            self?.activeTasks[ObjectIdentifier(task)] = ctx
            task.resume()
        }
        return true
    }

    func resourceLoader(
        _ resourceLoader: AVAssetResourceLoader,
        didCancel loadingRequest: AVAssetResourceLoadingRequest
    ) {
        queue.async { [weak self] in
            guard let self = self else { return }
            if let key = self.activeTasks.first(where: { $0.value.loadingRequest === loadingRequest })?.key {
                self.activeTasks.removeValue(forKey: key)
            }
        }
    }

    // MARK: - URLSessionDataDelegate

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        queue.async { [weak self] in
            guard let self = self, let ctx = self.activeTasks[ObjectIdentifier(dataTask)] else {
                completionHandler(.cancel)
                return
            }
            if let info = ctx.loadingRequest.contentInformationRequest,
               let http = response as? HTTPURLResponse {
                if let contentRange = http.value(forHTTPHeaderField: "Content-Range"),
                   let totalStr = contentRange.split(separator: "/").last,
                   let total = Int64(totalStr) {
                    info.contentLength = total
                } else if http.expectedContentLength > 0 {
                    info.contentLength = http.expectedContentLength
                }
                info.isByteRangeAccessSupported = true
                let mime = http.mimeType ?? "audio/mpeg"
                if let ut = UTType(mimeType: mime) {
                    info.contentType = ut.identifier
                } else {
                    info.contentType = UTType.mp3.identifier
                }
            }
            completionHandler(.allow)
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        queue.async { [weak self] in
            guard let self = self, let ctx = self.activeTasks[ObjectIdentifier(dataTask)] else { return }
            ctx.loadingRequest.dataRequest?.respond(with: data)
            ctx.receivedBytes += data.count
            if ctx.isFullStream {
                // 控制单文件缓存上限 <= 120MB，防止 OOM
                if (ctx.buffer?.count ?? 0) + data.count <= 120 * 1024 * 1024 {
                    ctx.buffer?.append(data)
                } else {
                    ctx.isFullStream = false
                    ctx.buffer = nil
                }
            }
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        queue.async { [weak self] in
            guard let self = self, let ctx = self.activeTasks.removeValue(forKey: ObjectIdentifier(task)) else { return }
            if let error = error {
                ctx.loadingRequest.finishLoading(with: error)
            } else {
                ctx.loadingRequest.finishLoading()
                if ctx.isFullStream, let key = self.cacheKey, let data = ctx.buffer, data.count > 16_384 {
                    _ = try? AudioCacheManager.shared.saveCachedAudio(data, forKey: key)
                }
            }
        }
    }
}
