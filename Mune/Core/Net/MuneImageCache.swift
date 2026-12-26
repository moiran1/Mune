import Foundation
import UIKit
import ImageIO

/// 两级图片缓存（内存 NSCache + 磁盘 LRU）与请求合并器。
/// 使用 `ImageURLNormalizer` 注入防盗链 Referer / UA 并按候选链回退，彻底解决网易云等封面裂图与列表滚动取消闪烁。
final class MuneImageCache: @unchecked Sendable {
    static let shared = MuneImageCache()

    private let memory = NSCache<NSString, UIImage>()
    private let diskDir: URL
    private let maxDiskBytes: Int64 = 128 * 1024 * 1024
    private let session: URLSession
    private let lock = NSLock()
    private var inflight: [String: Task<UIImage?, Never>] = [:]

    init() {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
        self.diskDir = caches.appendingPathComponent("MuneImageCache", isDirectory: true)
        try? FileManager.default.createDirectory(at: diskDir, withIntermediateDirectories: true)

        memory.countLimit = 300
        memory.totalCostLimit = 64 * 1024 * 1024

        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 12
        cfg.timeoutIntervalForResource = 20
        cfg.httpMaximumConnectionsPerHost = 6
        self.session = URLSession(configuration: cfg)
    }

    func cachedMemoryImage(for raw: String?, targetPixelSize: Int? = nil) -> UIImage? {
        guard let key = cacheKey(for: raw, targetPixelSize: targetPixelSize) else { return nil }
        return memory.object(forKey: key as NSString)
    }

    func image(for raw: String?, targetPixelSize: Int? = nil) async -> UIImage? {
        let candidates = ImageURLNormalizer.fallbackURLs(for: raw, targetPixelSize: targetPixelSize)
        guard !candidates.isEmpty, let key = cacheKey(for: raw, targetPixelSize: targetPixelSize) else { return nil }

        if let mem = memory.object(forKey: key as NSString) {
            return mem
        }

        let task: Task<UIImage?, Never>
        lock.lock()
        if let existing = inflight[key] {
            task = existing
            lock.unlock()
        } else {
            let newTask = Task<UIImage?, Never> { [weak self] in
                guard let self = self else { return nil }
                return await self.loadUncached(key: key, candidates: candidates, targetPixelSize: targetPixelSize)
            }
            inflight[key] = newTask
            task = newTask
            lock.unlock()
        }

        let img = await task.value
        lock.lock()
        inflight.removeValue(forKey: key)
        lock.unlock()
        return img
    }

    func clearCache() {
        memory.removeAllObjects()
        let fm = FileManager.default
        if let items = try? fm.contentsOfDirectory(at: diskDir, includingPropertiesForKeys: nil) {
            for url in items { try? fm.removeItem(at: url) }
        }
    }

    private func cacheKey(for raw: String?, targetPixelSize: Int?) -> String? {
        guard let primary = ImageURLNormalizer.primaryURL(for: raw, targetPixelSize: targetPixelSize) else {
            return nil
        }
        return "\(primary.absoluteString)#\(targetPixelSize ?? 0)"
    }

    private func diskFileURL(for key: String) -> URL {
        let hash = (try? HostCrypto.hash(algorithm: "md5", data: Data(key.utf8))).map(HostCrypto.encodeHex)
            ?? String(abs(key.hashValue))
        return diskDir.appendingPathComponent(hash)
    }

    private func loadUncached(key: String, candidates: [URL], targetPixelSize: Int?) async -> UIImage? {
        let fileUrl = diskFileURL(for: key)
        if let data = try? Data(contentsOf: fileUrl),
           let decoded = Self.decodeImage(data: data, targetPixelSize: targetPixelSize) {
            touch(fileUrl)
            storeMemory(decoded, key: key)
            return decoded
        }

        for url in candidates {
            if Task.isCancelled { return nil }
            var req = URLRequest(url: url, cachePolicy: .returnCacheDataElseLoad, timeoutInterval: 12)
            for (k, v) in ImageURLNormalizer.headers(for: url) {
                req.setValue(v, forHTTPHeaderField: k)
            }
            guard let (data, resp) = try? await session.data(for: req),
                  let http = resp as? HTTPURLResponse,
                  (200...299).contains(http.statusCode),
                  data.count > 128,
                  let decoded = Self.decodeImage(data: data, targetPixelSize: targetPixelSize) else {
                continue
            }
            try? data.write(to: fileUrl, options: .atomic)
            trimDiskIfNeeded()
            storeMemory(decoded, key: key)
            return decoded
        }
        return nil
    }

    private func storeMemory(_ image: UIImage, key: String) {
        let cost = Int(image.size.width * image.size.height * image.scale * image.scale * 4)
        memory.setObject(image, forKey: key as NSString, cost: max(1, cost))
    }

    private func touch(_ url: URL) {
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: url.path)
    }

    private func trimDiskIfNeeded() {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(
            at: diskDir,
            includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey]
        ) else { return }
        var entries: [(url: URL, size: Int64, date: Date)] = items.compactMap { url in
            guard let rv = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey]),
                  rv.isRegularFile == true else { return nil }
            return (url, Int64(rv.fileSize ?? 0), rv.contentModificationDate ?? .distantPast)
        }
        var total = entries.reduce(Int64(0)) { $0 + $1.size }
        guard total > maxDiskBytes else { return }
        entries.sort { $0.date < $1.date }
        for e in entries where total > maxDiskBytes {
            try? fm.removeItem(at: e.url)
            total -= e.size
        }
    }

    private static func decodeImage(data: Data, targetPixelSize: Int?) -> UIImage? {
        if let maxPx = targetPixelSize, maxPx > 0, maxPx <= 1024,
           let src = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) {
            let opts: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPx
            ]
            if let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) {
                return UIImage(cgImage: cg)
            }
        }
        return UIImage(data: data)
    }
}
