import Foundation

enum LyricParser {
    private static let placeholderTokens: Set<String> = ["", "//", "...", "…", "-", "—", "♪", "♫"]

    static func parseLyricsData(_ data: LyricsData) -> [TimedLyricLine] {
        var lines: [TimedLyricLine] = []
        if !data.ttml.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            lines = TTMLParser.parse(data.ttml)
        }
        if lines.isEmpty && !data.yrc.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            lines = parseYrcOrQrc(data.yrc)
        } else if lines.isEmpty && !data.qrc.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            lines = parseYrcOrQrc(data.qrc)
        } else if lines.isEmpty && !data.krc.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            lines = parseKrc(data.krc)
        }
        if lines.isEmpty && !data.lrc.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            lines = parseLrc(data.lrc)
        }
        guard !lines.isEmpty else { return [] }

        // 补全每行 endMs（基于原始全量时间轴计算，避免过滤作词/作曲噪音后错位）
        for i in 0..<lines.count where lines[i].endMs <= lines[i].startMs {
            if i + 1 < lines.count {
                lines[i].endMs = max(lines[i].startMs + 200, lines[i + 1].startMs)
            } else {
                lines[i].endMs = lines[i].startMs + 5000
            }
        }
        normalizeLineEndings(&lines)

        // 两阶段对齐翻译与罗马音
        if !data.tlyric.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let trans = parseLrc(data.tlyric).filter { !isPlaceholder($0.text) }
            mergeSecondary(into: &lines, secondary: trans, isTranslation: true)
        }
        if !data.romalrc.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let roma = parseLrc(data.romalrc).filter { !isPlaceholder($0.text) }
            mergeSecondary(into: &lines, secondary: roma, isTranslation: false)
        }

        return filterNoiseLines(lines)
    }

    private static let maxWordDurationMs: Int64 = 6_000
    private static let longGapThresholdMs: Int64 = 8_000
    private static let minEstimatedLineMs: Int64 = 2_500
    private static let maxEstimatedLineMs: Int64 = 8_000
    private static let msPerCharEstimate: Int64 = 320

    /// 归一化行结束时间：
    /// 1) 逐字歌词钳制异常超长单字（>6s），按末字结束修正行 endMs（不超过下一行 startMs）；
    /// 2) 纯 LRC 遇到长尾奏/间奏（gap > 8s）时按字数估算软结束时间，避免高亮长时间死锁。
    static func normalizeLineEndings(_ lines: inout [TimedLyricLine]) {
        for i in lines.indices {
            let nextStart: Int64? = i + 1 < lines.count ? lines[i + 1].startMs : nil
            if !lines[i].words.isEmpty {
                var lastEnd = lines[i].startMs
                for w in lines[i].words.indices {
                    if lines[i].words[w].durationMs < 0 {
                        lines[i].words[w].durationMs = 0
                    } else if lines[i].words[w].durationMs > maxWordDurationMs {
                        lines[i].words[w].durationMs = maxWordDurationMs
                    }
                    let wordEnd = lines[i].words[w].startMs + lines[i].words[w].durationMs
                    if wordEnd > lastEnd { lastEnd = wordEnd }
                }
                if lastEnd > lines[i].startMs {
                    lines[i].endMs = nextStart.map { min(lastEnd, $0) } ?? lastEnd
                }
            } else {
                let gap = nextStart.map { $0 - lines[i].startMs } ?? (lines[i].endMs - lines[i].startMs)
                if gap > longGapThresholdMs || (nextStart == nil && (lines[i].endMs <= lines[i].startMs || gap > longGapThresholdMs)) {
                    let est = min(
                        maxEstimatedLineMs,
                        max(minEstimatedLineMs, Int64(lines[i].text.trimmingCharacters(in: .whitespacesAndNewlines).count) * msPerCharEstimate)
                    )
                    let dur = nextStart.map { min(est, max(0, $0 - lines[i].startMs)) } ?? est
                    lines[i].endMs = lines[i].startMs + dur
                }
            }
        }
    }

    static func parseLrc(_ text: String) -> [TimedLyricLine] {
        let stampRegex = try? NSRegularExpression(pattern: "\\[(\\d+):(\\d+(?:[.:]\\d+)?)]")
        var result: [TimedLyricLine] = []

        for raw in text.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            let ns = line as NSString
            let matches = stampRegex?.matches(in: line, range: NSRange(location: 0, length: ns.length)) ?? []
            guard !matches.isEmpty else { continue }
            let lastEnd = matches.last!.range.upperBound
            let lyricText = ns.substring(from: lastEnd).trimmingCharacters(in: .whitespaces)
            if lyricText.isEmpty { continue }

            for m in matches {
                let minStr = ns.substring(with: m.range(at: 1))
                let secStr = ns.substring(with: m.range(at: 2)).replacingOccurrences(of: ":", with: ".")
                guard let min = Int64(minStr), let sec = Double(secStr) else { continue }
                let ms = min * 60_000 + Int64((sec * 1000.0).rounded())
                result.append(TimedLyricLine(startMs: ms, text: lyricText))
            }
        }
        return result.sorted { $0.startMs < $1.startMs }
    }

    static func parseYrcOrQrc(_ text: String) -> [TimedLyricLine] {
        let lineRegex = try? NSRegularExpression(pattern: "^\\[(\\d+),(\\d+)](.*)$")
        let yrcWordRegex = try? NSRegularExpression(pattern: "\\((\\d+),(\\d+)(?:,\\d+)?\\)([^\\(]*)")
        let qrcWordRegex = try? NSRegularExpression(pattern: "([^\\(]+)\\((\\d+),(\\d+)\\)")
        var out: [TimedLyricLine] = []

        for raw in text.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            let ns = line as NSString
            guard let lm = lineRegex?.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)),
                  let startMs = Int64(ns.substring(with: lm.range(at: 1))),
                  let durMs = Int64(ns.substring(with: lm.range(at: 2))) else { continue }
            let body = ns.substring(with: lm.range(at: 3))
            let nsBody = body as NSString
            var words: [LyricWord] = []

            if let yMatches = yrcWordRegex?.matches(in: body, range: NSRange(location: 0, length: nsBody.length)), !yMatches.isEmpty, body.hasPrefix("(") {
                for wm in yMatches {
                    let ws = Int64(nsBody.substring(with: wm.range(at: 1))) ?? startMs
                    let wd = Int64(nsBody.substring(with: wm.range(at: 2))) ?? 0
                    let wt = nsBody.substring(with: wm.range(at: 3))
                    words.append(LyricWord(text: wt, startMs: ws, durationMs: wd))
                }
            } else if let qMatches = qrcWordRegex?.matches(in: body, range: NSRange(location: 0, length: nsBody.length)), !qMatches.isEmpty {
                for wm in qMatches {
                    let wt = nsBody.substring(with: wm.range(at: 1))
                    let ws = Int64(nsBody.substring(with: wm.range(at: 2))) ?? startMs
                    let wd = Int64(nsBody.substring(with: wm.range(at: 3))) ?? 0
                    words.append(LyricWord(text: wt, startMs: ws, durationMs: wd))
                }
            }

            let plain = words.isEmpty ? body.trimmingCharacters(in: .whitespaces) : words.map(\.text).joined()
            if !plain.trimmingCharacters(in: .whitespaces).isEmpty {
                out.append(TimedLyricLine(startMs: startMs, endMs: startMs + max(durMs, 200), text: plain, words: words))
            }
        }
        return out.sorted { $0.startMs < $1.startMs }
    }

    static func parseKrc(_ text: String) -> [TimedLyricLine] {
        let lineRegex = try? NSRegularExpression(pattern: "^\\[(\\d+),(\\d+)](.*)$")
        let wordRegex = try? NSRegularExpression(pattern: "<(\\d+),(\\d+),\\d+>([^<]*)")
        var out: [TimedLyricLine] = []

        for raw in text.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            let ns = line as NSString
            guard let lm = lineRegex?.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)),
                  let startMs = Int64(ns.substring(with: lm.range(at: 1))),
                  let durMs = Int64(ns.substring(with: lm.range(at: 2))) else { continue }
            let body = ns.substring(with: lm.range(at: 3))
            let nsBody = body as NSString
            let matches = wordRegex?.matches(in: body, range: NSRange(location: 0, length: nsBody.length)) ?? []
            var words: [LyricWord] = []
            for wm in matches {
                let off = Int64(nsBody.substring(with: wm.range(at: 1))) ?? 0
                let wd = Int64(nsBody.substring(with: wm.range(at: 2))) ?? 0
                let wt = nsBody.substring(with: wm.range(at: 3))
                words.append(LyricWord(text: wt, startMs: startMs + off, durationMs: wd))
            }
            let plain = words.isEmpty ? body.trimmingCharacters(in: .whitespaces) : words.map(\.text).joined()
            if !plain.trimmingCharacters(in: .whitespaces).isEmpty {
                out.append(TimedLyricLine(startMs: startMs, endMs: startMs + max(durMs, 200), text: plain, words: words))
            }
        }
        return out.sorted { $0.startMs < $1.startMs }
    }

    static func mergeSecondary(into lines: inout [TimedLyricLine], secondary: [TimedLyricLine], isTranslation: Bool) {
        guard !secondary.isEmpty else { return }
        var used = Set<Int>()
        // 阶段 1：严格容差匹配（±350ms）
        for i in lines.indices {
            let start = lines[i].startMs
            var bestIdx: Int?
            var bestDiff: Int64 = 351
            for (j, sec) in secondary.enumerated() where !used.contains(j) {
                let diff = abs(sec.startMs - start)
                if diff < bestDiff {
                    bestDiff = diff
                    bestIdx = j
                }
            }
            if let hit = bestIdx {
                used.insert(hit)
                if isTranslation { lines[i].translation = secondary[hit].text }
                else { lines[i].romanization = secondary[hit].text }
            }
        }
        // 阶段 2：按行区间兜底匹配
        for i in lines.indices {
            if isTranslation && lines[i].translation != nil { continue }
            if !isTranslation && lines[i].romanization != nil { continue }
            let lo = lines[i].startMs - 500
            let hi = lines[i].endMs
            if let hit = secondary.enumerated().first(where: { !used.contains($0.offset) && $0.element.startMs >= lo && $0.element.startMs < hi }) {
                used.insert(hit.offset)
                if isTranslation { lines[i].translation = hit.element.text }
                else { lines[i].romanization = hit.element.text }
            }
        }
    }

    static func isPlaceholder(_ text: String) -> Bool {
        placeholderTokens.contains(text.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private static let noiseLineRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: "^\\s*(作词|作曲|编曲|词|曲|制作人|制作|监制|混音|母带|录音|和声|配唱|发行|出品|企划|宣传|统筹|版权|版权声明|OP|SP|Lyricist|Composer|Arranger|Producer|Mixed by|Mastered by)\\s*[:：]",
        options: [.caseInsensitive]
    )

    static func isMetadataNoiseLine(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return true }
        let lower = trimmed.lowercased()
        if lower.contains("版权声明") || lower.contains("未经许可") || lower.contains("不得翻唱") || lower.contains("文/曲") {
            return true
        }
        guard let re = noiseLineRegex else { return false }
        let range = NSRange(trimmed.startIndex..., in: trimmed)
        return re.firstMatch(in: trimmed, range: range) != nil
    }

    /// 过滤作词/作曲/版权声明等非正文行；仅当过滤后仍保留 >= 3 行正文时生效，避免误删整首歌。
    static func filterNoiseLines(_ lines: [TimedLyricLine]) -> [TimedLyricLine] {
        let filtered = lines.filter { !isMetadataNoiseLine($0.text) }
        return filtered.count >= 3 ? filtered : lines
    }

    /// 若歌曲主体以中文为主，则不强制等待外文译文
    static func isLikelyChineseText(_ text: String) -> Bool {
        var cjk = 0
        var kanaOrHangul = 0
        var latin = 0
        for scalar in text.unicodeScalars {
            let v = scalar.value
            if (0x3040...0x30FF).contains(v) || (0xAC00...0xD7AF).contains(v) {
                kanaOrHangul += 1
            } else if (0x4E00...0x9FFF).contains(v) {
                cjk += 1
            } else if (0x0041...0x007A).contains(v) {
                latin += 1
            }
        }
        if kanaOrHangul >= 3 { return false }
        let total = cjk + latin
        guard total > 0 else { return true }
        return Double(cjk) / Double(total) >= 0.45
    }
}
