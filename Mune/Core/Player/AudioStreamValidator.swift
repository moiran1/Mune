import Foundation

struct FlacHeaderInfo: Sendable, Equatable {
    let sampleRate: Int
    let bitDepth: Int
    let channels: Int

    var isHiRes: Bool {
        sampleRate > 48_000 || bitDepth > 16
    }

    var badgeText: String {
        let khz = sampleRate % 1000 == 0
            ? "\(sampleRate / 1000)kHz"
            : String(format: "%.1fkHz", Double(sampleRate) / 1000.0)
        return "\(bitDepth)bit/\(khz)"
    }
}

struct StreamValidationResult: Sendable, Equatable {
    let isTrialOrIncomplete: Bool
    let reason: String
    var detectedFormatBadge: String? = nil

    static let ok = StreamValidationResult(isTrialOrIncomplete: false, reason: "")
}

/// 融合 iOS 原版 Coda / 鸿蒙 / 安卓三端经验的音源完整性校验器（纯 Foundation，可直接纳入 macOS 单元测试）。
/// 职责：识别试听/残缺/受限/占位链接，提供 LX 音质降档链，以及版本修饰词（DJ/翻唱/伴奏/Live）防误配判断。
enum AudioStreamValidator {
    private static let trialUrlMarkers: [String] = [
        "/trial/",
        "free_trial",
        "freetrial",
        "audition",
        "preview=1",
        "preview=true",
        "/preview/"
    ]

    private static let versionMismatchTokens: [String] = [
        "dj",
        "remix",
        "伴奏",
        "instrumental",
        "karaoke",
        "ktv",
        "live",
        "现场",
        "翻唱",
        "cover",
        "片段",
        "铃声",
        "sped up",
        "0.8x",
        "降调",
        "变速"
    ]

    static func evaluateMetadata(
        url: String,
        isTrialFlag: Bool,
        durationMs: Int64,
        bitrate: Int,
        sizeBytes: Int64,
        expectedDurationMs: Int64
    ) -> StreamValidationResult {
        if isTrialFlag {
            return StreamValidationResult(isTrialOrIncomplete: true, reason: "服务端标记为试听片段")
        }
        let lowerUrl = url.lowercased()
        if trialUrlMarkers.contains(where: { lowerUrl.contains($0) }) {
            return StreamValidationResult(isTrialOrIncomplete: true, reason: "URL 命中试听片段特征")
        }
        let normalizedDurationMs: Int64 = (durationMs > 0 && durationMs < 1_000 && expectedDurationMs >= 30_000)
            ? durationMs * 1_000
            : durationMs
        if normalizedDurationMs > 0 && expectedDurationMs >= 60_000 {
            if normalizedDurationMs < Int64(Double(expectedDurationMs) * 0.65) {
                return StreamValidationResult(isTrialOrIncomplete: true, reason: "返回时长过短（\(normalizedDurationMs / 1000)s/\(expectedDurationMs / 1000)s）")
            }
            if expectedDurationMs >= 75_000 && normalizedDurationMs <= 46_000 {
                return StreamValidationResult(isTrialOrIncomplete: true, reason: "返回时长疑似试听（\(normalizedDurationMs / 1000)s）")
            }
        }
        let bitrateKbps = bitrate >= 10_000 ? (bitrate / 1000) : bitrate
        if bitrateKbps > 0 && bitrateKbps < 96 {
            return StreamValidationResult(isTrialOrIncomplete: true, reason: "码率过低（\(bitrateKbps)kbps）")
        }
        if sizeBytes > 0 && expectedDurationMs >= 60_000 && sizeBytes < 450_000 {
            return StreamValidationResult(isTrialOrIncomplete: true, reason: "文件体积过小（\(sizeBytes / 1024)KB）")
        }
        return .ok
    }

    /// 供 `AVPlayerItem.status == .readyToPlay` 阶段二次兜底，拦截服务端隐瞒的 30s/45s 试听片段。
    static func evaluateActualDuration(actualDurationMs: Int64, expectedDurationMs: Int64) -> Bool {
        guard expectedDurationMs >= 75_000, actualDurationMs > 1_000 else { return false }
        return actualDurationMs <= 48_000 && actualDurationMs < Int64(Double(expectedDurationMs) * 0.55)
    }

    static func evaluateRemoteProbe(
        statusCode: Int,
        contentType: String?,
        totalBytes: Int64?,
        expectedDurationMs: Int64
    ) -> StreamValidationResult {
        if statusCode == 403 || statusCode == 404 || statusCode == 410 || statusCode >= 500 {
            return StreamValidationResult(isTrialOrIncomplete: true, reason: "HTTP 状态异常（\(statusCode)）")
        }
        if let ct = contentType?.lowercased(), !ct.isEmpty {
            if ct.contains("text/html") || ct.contains("application/json") || ct.contains("text/plain") {
                return StreamValidationResult(isTrialOrIncomplete: true, reason: "返回非音频内容（\(ct)）")
            }
        }
        if let bytes = totalBytes, bytes > 0, expectedDurationMs >= 60_000, bytes < 350_000 {
            return StreamValidationResult(isTrialOrIncomplete: true, reason: "探测文件过小（\(bytes / 1024)KB）")
        }
        return .ok
    }

    static func parseTotalBytes(contentRange: String?, contentLength: Int64?, statusCode: Int) -> Int64? {
        if let range = contentRange, let slash = range.lastIndex(of: "/") {
            let tail = range[range.index(after: slash)...].trimmingCharacters(in: .whitespaces)
            if let total = Int64(tail), total > 0 { return total }
        }
        if statusCode == 200, let len = contentLength, len > 0 {
            return len
        }
        return nil
    }

    static func qualityFallbackChainForLx(_ desired: AudioQuality) -> [String] {
        switch desired {
        case .jymaster, .hires:
            return ["hires", "flac24bit", "flac", "320k", "128k"]
        case .lossless:
            return ["flac", "320k", "128k"]
        case .exhigh:
            return ["320k", "192k", "128k"]
        case .higher:
            return ["192k", "320k", "128k"]
        case .standard:
            return ["128k", "320k"]
        }
    }

    /// 候选标题包含 DJ/伴奏/Live/翻唱 等修饰词而原曲不包含时返回 true，防止误配错误版本。
    static func isVersionMismatch(originalTitle: String, candidateTitle: String) -> Bool {
        let orig = originalTitle.lowercased()
        let cand = candidateTitle.lowercased()
        guard !orig.isEmpty, !cand.isEmpty else { return false }
        for token in versionMismatchTokens {
            let inCand = containsVersionToken(in: cand, token: token)
            let inOrig = containsVersionToken(in: orig, token: token)
            if inCand && !inOrig {
                return true
            }
        }
        return false
    }

    private static func containsVersionToken(in text: String, token: String) -> Bool {
        let isAscii = token.unicodeScalars.allSatisfy { $0.isASCII }
        if !isAscii {
            return text.contains(token)
        }
        let escaped = NSRegularExpression.escapedPattern(for: token)
        guard let regex = try? NSRegularExpression(pattern: "(?<![a-z0-9])\(escaped)(?![a-z0-9])", options: [.caseInsensitive]) else {
            return text.contains(token)
        }
        let range = NSRange(text.startIndex..., in: text)
        return regex.firstMatch(in: text, range: range) != nil
    }

    /// 解析 FLAC 文件前 42 字节 STREAMINFO 头，返回真实采样率、位深与声道数（移植自原版 Coda `AudioQualityCheck.flacTier`）。
    static func parseFlacHeader(_ header: Data) -> FlacHeaderInfo? {
        let bytes = Array(header.prefix(42))
        guard bytes.count == 42,
              bytes[0] == 0x66, bytes[1] == 0x4C, bytes[2] == 0x61, bytes[3] == 0x43, // "fLaC"
              (bytes[4] & 0x7F) == 0,
              bytes[5] == 0, bytes[6] == 0, bytes[7] == 34 else {
            return nil
        }
        let info = bytes[18..<26].reduce(UInt64(0)) { ($0 << 8) | UInt64($1) }
        let sampleRate = Int(info >> 44)
        let channels = Int((info >> 41) & 0x07) + 1
        let bitDepth = Int((info >> 36) & 0x1F) + 1
        guard sampleRate > 0, bitDepth > 0 else { return nil }
        return FlacHeaderInfo(sampleRate: sampleRate, bitDepth: bitDepth, channels: channels)
    }
}
