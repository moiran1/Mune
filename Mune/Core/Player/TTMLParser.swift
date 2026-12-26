import Foundation

/// AMLL / Apple Music TTML 逐字歌词解析器（纯 Foundation XMLParser，可直接纳入 macOS 单元测试）。
enum TTMLParser {
    static func parse(_ xmlString: String) -> [TimedLyricLine] {
        let trimmed = xmlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let data = trimmed.data(using: .utf8) else { return [] }
        let delegate = TTMLXMLDelegate()
        let parser = XMLParser(data: data)
        parser.shouldProcessNamespaces = false
        parser.delegate = delegate
        guard parser.parse() else { return [] }
        return delegate.lines.sorted { $0.startMs < $1.startMs }
    }

    /// 支持 `HH:MM:SS.mmm`、`MM:SS.mmm`、`SS.mmm`、`12.3s`、`12300ms`。
    static func parseTimeMs(_ raw: String) -> Int64? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        if s.hasSuffix("ms") {
            let num = s.dropLast(2).trimmingCharacters(in: .whitespaces)
            return Double(num).map { Int64($0.rounded()) }
        }
        if s.hasSuffix("s") {
            let num = s.dropLast(1).trimmingCharacters(in: .whitespaces)
            return Double(num).map { Int64(($0 * 1000.0).rounded()) }
        }
        let parts = s.split(separator: ":").map(String.init)
        switch parts.count {
        case 1:
            return Double(parts[0]).map { Int64(($0 * 1000.0).rounded()) }
        case 2:
            guard let m = Double(parts[0]), let sec = Double(parts[1]) else { return nil }
            return Int64(((m * 60.0 + sec) * 1000.0).rounded())
        case 3:
            guard let h = Double(parts[0]), let m = Double(parts[1]), let sec = Double(parts[2]) else { return nil }
            return Int64(((h * 3600.0 + m * 60.0 + sec) * 1000.0).rounded())
        default:
            return nil
        }
    }
}

private final class TTMLXMLDelegate: NSObject, XMLParserDelegate {
    var lines: [TimedLyricLine] = []

    private struct SpanState {
        let role: String
        let beginMs: Int64?
        let endMs: Int64?
        var text: String = ""
    }

    private var insideP = false
    private var pBeginMs: Int64 = 0
    private var pEndMs: Int64 = 0
    private var pIsOpposite = false
    private var pPlainText = ""
    private var pTranslation = ""
    private var pRomanization = ""
    private var pWords: [LyricWord] = []
    private var spanStack: [SpanState] = []

    private func localName(of elementName: String) -> String {
        if let idx = elementName.lastIndex(of: ":") {
            return String(elementName[elementName.index(after: idx)...]).lowercased()
        }
        return elementName.lowercased()
    }

    private func attr(_ dict: [String: String], _ keys: String...) -> String? {
        for k in keys {
            if let v = dict[k], !v.isEmpty { return v }
        }
        for (ek, ev) in dict {
            let local = localName(of: ek)
            if keys.contains(local), !ev.isEmpty { return ev }
        }
        return nil
    }

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        let tag = localName(of: elementName)
        if tag == "p" {
            insideP = true
            pBeginMs = attr(attributeDict, "begin").flatMap(TTMLParser.parseTimeMs) ?? 0
            pEndMs = attr(attributeDict, "end").flatMap(TTMLParser.parseTimeMs) ?? 0
            let agent = (attr(attributeDict, "ttm:agent", "agent") ?? "").lowercased()
            pIsOpposite = !agent.isEmpty && agent != "v1" && agent != "1"
            pPlainText = ""
            pTranslation = ""
            pRomanization = ""
            pWords = []
            spanStack = []
        } else if tag == "span" && insideP {
            let role = (attr(attributeDict, "ttm:role", "role") ?? "").lowercased()
            let begin = attr(attributeDict, "begin").flatMap(TTMLParser.parseTimeMs)
            let end = attr(attributeDict, "end").flatMap(TTMLParser.parseTimeMs)
            spanStack.append(SpanState(role: role, beginMs: begin, endMs: end))
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        guard insideP else { return }
        if !spanStack.isEmpty {
            spanStack[spanStack.count - 1].text.append(string)
        } else {
            pPlainText.append(string)
        }
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let tag = localName(of: elementName)
        if tag == "span" && insideP {
            guard let popped = spanStack.popLast() else { return }
            let role = popped.role
            if role == "x-translation" {
                let t = popped.text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !t.isEmpty {
                    pTranslation = pTranslation.isEmpty ? t : "\(pTranslation) \(t)"
                }
            } else if role == "x-roman" {
                let r = popped.text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !r.isEmpty {
                    pRomanization = pRomanization.isEmpty ? r : "\(pRomanization) \(r)"
                }
            } else if role == "x-bg" {
                let bg = popped.text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !bg.isEmpty {
                    if !spanStack.isEmpty {
                        spanStack[spanStack.count - 1].text.append(" (\(bg))")
                    } else {
                        pPlainText.append(" (\(bg))")
                    }
                }
            } else {
                // 逐字时间标签
                if let ws = popped.beginMs, !popped.text.isEmpty {
                    let dur: Int64 = popped.endMs.map { max(1, $0 - ws) } ?? 200
                    pWords.append(LyricWord(text: popped.text, startMs: ws, durationMs: dur))
                }
                if !spanStack.isEmpty {
                    spanStack[spanStack.count - 1].text.append(popped.text)
                } else {
                    pPlainText.append(popped.text)
                }
            }
        } else if tag == "p" && insideP {
            insideP = false
            let cleaned = pPlainText
                .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleaned.isEmpty else { return }
            let trans = pTranslation.trimmingCharacters(in: .whitespacesAndNewlines)
            let roma = pRomanization.trimmingCharacters(in: .whitespacesAndNewlines)
            let resolvedEnd = pEndMs > pBeginMs ? pEndMs : (pWords.last.map { $0.startMs + $0.durationMs } ?? (pBeginMs + 3000))
            lines.append(TimedLyricLine(
                startMs: pBeginMs,
                endMs: max(pBeginMs + 200, resolvedEnd),
                text: cleaned,
                translation: trans.isEmpty ? nil : trans,
                romanization: roma.isEmpty ? nil : roma,
                words: pWords.sorted { $0.startMs < $1.startMs },
                isOppositeAgent: pIsOpposite
            ))
        }
    }
}
