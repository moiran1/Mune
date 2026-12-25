import Foundation

final class AudioCacheManager: @unchecked Sendable {
    static let shared = AudioCacheManager()

    let cacheDir: URL
    let downloadsDir: URL
    private let lock = NSLock()
    private var maxBytes: Int64 = 500 * 1024 * 1024

    init() {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
        self.cacheDir = caches.appendingPathComponent("MuneAudioCache", isDirectory: true)
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        self.downloadsDir = docs.appendingPathComponent("Downloads", isDirectory: true)
        try? FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: downloadsDir, withIntermediateDirectories: true)
    }

    func setLimitMb(_ mb: Int) {
        lock.lock()
        maxBytes = Int64(max(50, mb)) * 1024 * 1024
        lock.unlock()
        trimIfNeeded()
    }

    func cacheKey(for songKey: String, quality: String) -> String {
        let raw = Data("\(songKey)|\(quality)".utf8)
        let hex = (try? HostCrypto.hash(algorithm: "md5", data: raw)).map(HostCrypto.encodeHex) ?? String(abs(songKey.hashValue))
        return hex
    }

    func cachedFileUrl(forKey key: String) -> URL? {
        let fm = FileManager.default
        let exts = ["flac", "m4a", "mp3", "ogg", "wav", "aac", "bin"]
        for ext in exts {
            let url = cacheDir.appendingPathComponent("\(key).\(ext)")
            if fm.fileExists(atPath: url.path) {
                touch(url)
                return url
            }
        }
        return nil
    }

    @discardableResult
    func saveCachedAudio(_ data: Data, forKey key: String, suggestedExt: String? = nil) throws -> URL {
        let ext = AudioContainer.sniff(data) ?? suggestedExt ?? "mp3"
        let url = cacheDir.appendingPathComponent("\(key).\(ext)")
        try data.write(to: url, options: .atomic)
        trimIfNeeded()
        return url
    }

    func saveDownload(song: Song, data: Data, quality: String) throws -> DownloadedTrackRecord {
        let ext = AudioContainer.sniff(data) ?? "mp3"
        let safeTitle = sanitizeFilename("\(song.title) - \(song.artistText)")
        let url = downloadsDir.appendingPathComponent("\(safeTitle).\(ext)")
        try data.write(to: url, options: .atomic)
        return DownloadedTrackRecord(
            song: song,
            filePath: url.path,
            sizeBytes: Int64(data.count),
            quality: quality,
            downloadedAt: Int64(Date().timeIntervalSince1970 * 1000)
        )
    }

    func totalCacheBytes() -> Int64 {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(at: cacheDir, includingPropertiesForKeys: [.fileSizeKey]) else {
            return 0
        }
        return items.reduce(0) { sum, url in
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            return sum + Int64(size)
        }
    }

    func clearCache() {
        let fm = FileManager.default
        if let items = try? fm.contentsOfDirectory(at: cacheDir, includingPropertiesForKeys: nil) {
            for url in items { try? fm.removeItem(at: url) }
        }
    }

    func trimIfNeeded() {
        lock.lock()
        let limit = maxBytes
        lock.unlock()
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(at: cacheDir, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey]) else {
            return
        }
        var infos: [(url: URL, size: Int64, date: Date)] = items.compactMap { url in
            guard let rv = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]) else { return nil }
            return (url, Int64(rv.fileSize ?? 0), rv.contentModificationDate ?? .distantPast)
        }
        var total = infos.reduce(0) { $0 + $1.size }
        guard total > limit else { return }
        infos.sort { $0.date < $1.date }
        for item in infos where total > limit {
            try? fm.removeItem(at: item.url)
            total -= item.size
        }
    }

    private func touch(_ url: URL) {
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: url.path)
    }

    private func sanitizeFilename(_ raw: String) -> String {
        let invalid = CharacterSet(charactersIn: "/\\:*?\"<>|")
        let cleaned = raw.components(separatedBy: invalid).joined(separator: "_").trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "MuneTrack" : String(cleaned.prefix(80))
    }
}
