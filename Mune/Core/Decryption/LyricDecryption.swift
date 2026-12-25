import Foundation

struct LrcxWordTiming: Equatable, Sendable {
    let start: Int
    let duration: Int
}

struct LrcxParsedResult: Equatable, Sendable {
    let lrc: String
    let translation: String?
    let yrc: String?
    let noLyric: Bool
}

/// KRC（酷狗）、QRC（QQ 音乐魔改 3DES）与 LRCX（酷我/波点）歌词解密。
enum LyricDecryption {
    private static let krcMagic: [UInt8] = [0x6B, 0x72, 0x63, 0x31]
    private static let krcKey: [UInt8] = [
        0x40, 0x47, 0x61, 0x77, 0x5E, 0x32, 0x74, 0x47,
        0x51, 0x36, 0x31, 0x2D, 0xCE, 0xD2, 0x6E, 0x69
    ]

    private static let rotations: [Int] = [1, 1, 2, 2, 2, 2, 2, 2, 1, 2, 2, 2, 2, 2, 2, 1]
    private static let ip: [Int] = [
        58, 50, 42, 34, 26, 18, 10, 2, 60, 52, 44, 36, 28, 20, 12, 4,
        62, 54, 46, 38, 30, 22, 14, 6, 64, 56, 48, 40, 32, 24, 16, 8,
        57, 49, 41, 33, 25, 17, 9, 1, 59, 51, 43, 35, 27, 19, 11, 3,
        61, 53, 45, 37, 29, 21, 13, 5, 63, 55, 47, 39, 31, 23, 15, 7
    ]
    private static let fp: [Int] = [
        40, 8, 48, 16, 56, 24, 64, 32, 39, 7, 47, 15, 55, 23, 63, 31,
        38, 6, 46, 14, 54, 22, 62, 30, 37, 5, 45, 13, 53, 21, 61, 29,
        36, 4, 44, 12, 52, 20, 60, 28, 35, 3, 43, 11, 51, 19, 59, 27,
        34, 2, 42, 10, 50, 18, 58, 26, 33, 1, 41, 9, 49, 17, 57, 25
    ]
    private static let pc1: [Int] = [
        57, 49, 41, 33, 25, 17, 9, 1, 58, 50, 42, 34, 26, 18,
        10, 2, 59, 51, 43, 35, 27, 19, 11, 3, 60, 52, 44, 36,
        63, 55, 47, 39, 31, 23, 15, 7, 62, 54, 46, 38, 30, 22,
        14, 6, 61, 53, 45, 37, 29, 21, 13, 5, 28, 20, 12, 4
    ]
    private static let pc2: [Int] = [
        14, 17, 11, 24, 1, 5, 3, 28, 15, 6, 21, 10,
        23, 19, 12, 4, 26, 8, 16, 7, 27, 20, 13, 2,
        41, 52, 31, 37, 47, 55, 30, 40, 51, 45, 33, 48,
        44, 49, 39, 56, 34, 53, 46, 42, 50, 36, 29, 32
    ]
    private static let eTable: [Int] = [
        32, 1, 2, 3, 4, 5, 4, 5, 6, 7, 8, 9,
        8, 9, 10, 11, 12, 13, 12, 13, 14, 15, 16, 17,
        16, 17, 18, 19, 20, 21, 20, 21, 22, 23, 24, 25,
        24, 25, 26, 27, 28, 29, 28, 29, 30, 31, 32, 1
    ]
    private static let pTable: [Int] = [
        16, 7, 20, 21, 29, 12, 28, 17, 1, 15, 23, 26, 5, 18, 31, 10,
        2, 8, 24, 14, 32, 27, 3, 9, 19, 13, 30, 6, 22, 11, 4, 25
    ]
    private static let sBoxes: [[Int]] = [
        [14,4,13,1,2,15,11,8,3,10,6,12,5,9,0,7,0,15,7,4,14,2,13,1,10,6,12,11,9,5,3,8,4,1,14,8,13,6,2,11,15,12,9,7,3,10,5,0,15,12,8,2,4,9,1,7,5,11,3,14,10,0,6,13],
        [15,1,8,14,6,11,3,4,9,7,2,13,12,0,5,10,3,13,4,7,15,2,8,15,12,0,1,10,6,9,11,5,0,14,7,11,10,4,13,1,5,8,12,6,9,3,2,15,13,8,10,1,3,15,4,2,11,6,7,12,0,5,14,9],
        [10,0,9,14,6,3,15,5,1,13,12,7,11,4,2,8,13,7,0,9,3,4,6,10,2,8,5,14,12,11,15,1,13,6,4,9,8,15,3,0,11,1,2,12,5,10,14,7,1,10,13,0,6,9,8,7,4,15,14,3,11,5,2,12],
        [7,13,14,3,0,6,9,10,1,2,8,5,11,12,4,15,13,8,11,5,6,15,0,3,4,7,2,12,1,10,14,9,10,6,9,0,12,11,7,13,15,1,3,14,5,2,8,4,3,15,0,6,10,10,13,8,9,4,5,11,12,7,2,14],
        [2,12,4,1,7,10,11,6,8,5,3,15,13,0,14,9,14,11,2,12,4,7,13,1,5,0,15,10,3,9,8,6,4,2,1,11,10,13,7,8,15,9,12,5,6,3,0,14,11,8,12,7,1,14,2,13,6,15,0,9,10,4,5,3],
        [12,1,10,15,9,2,6,8,0,13,3,4,14,7,5,11,10,15,4,2,7,12,9,5,6,1,13,14,0,11,3,8,9,14,15,5,2,8,12,3,7,0,4,10,1,13,11,6,4,3,2,12,9,5,15,10,11,14,1,7,6,0,8,13],
        [4,11,2,14,15,0,8,13,3,12,9,7,5,10,6,1,13,0,11,7,4,9,1,10,14,3,5,12,2,15,8,6,1,4,11,13,12,3,7,14,10,15,6,8,0,5,9,2,6,11,13,8,1,4,10,7,9,5,0,15,14,2,3,12],
        [13,2,8,4,6,15,11,1,10,9,3,14,5,0,12,7,1,15,13,8,10,3,7,4,12,5,6,11,0,14,9,2,7,11,4,1,9,12,14,2,0,6,10,13,15,3,5,8,2,1,14,7,4,10,8,13,15,12,9,0,3,5,6,11]
    ]

    private static let decryptSchedules: [[UInt64]] = [
        makeRoundKeys(bytesToUInt64(wordReversed(Array("!@#)(NHL".utf8)))).reversed(),
        makeRoundKeys(bytesToUInt64(wordReversed(Array("123ZXC!@".utf8)))),
        makeRoundKeys(bytesToUInt64(wordReversed(Array("!@#)(*$%".utf8)))).reversed()
    ]

    private static func permuteBits(_ value: UInt64, inputWidth: Int, table: [Int]) -> UInt64 {
        var result: UInt64 = 0
        for idx in table {
            result = (result << 1) | ((value >> (inputWidth - idx)) & 1)
        }
        return result
    }

    private static func rotate28(_ v: UInt32, _ amount: Int) -> UInt32 {
        ((v << amount) | (v >> (28 - amount))) & 0x0FFFFFFF
    }

    private static func compressedKey(_ left: UInt32, _ right: UInt32) -> UInt64 {
        var result: UInt64 = 0
        for (i, element) in pc2.enumerated() {
            result <<= 1
            if i < 24 {
                result |= UInt64((left >> (28 - element)) & 1)
            } else {
                let pos = element - 27
                if pos <= 28 {
                    result |= UInt64((right >> (28 - pos)) & 1)
                }
            }
        }
        return result
    }

    private static func makeRoundKeys(_ key: UInt64) -> [UInt64] {
        let selected = permuteBits(key, inputWidth: 64, table: pc1)
        var left = UInt32((selected >> 28) & 0x0FFFFFFF)
        var right = UInt32(selected & 0x0FFFFFFF)
        return rotations.map { rot in
            left = rotate28(left, rot)
            right = rotate28(right, rot)
            return compressedKey(left, right)
        }
    }

    private static func wordReversed(_ bytes: [UInt8]) -> [UInt8] {
        var out = [UInt8](repeating: 0, count: bytes.count)
        var offset = 0
        while offset < bytes.count {
            let end = min(offset + 4, bytes.count)
            for i in 0..<(end - offset) {
                out[offset + i] = bytes[end - 1 - i]
            }
            offset += 4
        }
        return out
    }

    private static func bytesToUInt64(_ bytes: [UInt8]) -> UInt64 {
        var res: UInt64 = 0
        for i in 0..<8 {
            res = (res << 8) | UInt64(bytes[i])
        }
        return res
    }

    private static func uint64ToBytes(_ v: UInt64) -> [UInt8] {
        (0..<8).map { i in UInt8((v >> ((7 - i) * 8)) & 0xFF) }
    }

    private static func feistel(_ value: UInt32, _ roundKey: UInt64) -> UInt32 {
        let expanded = permuteBits(UInt64(value), inputWidth: 32, table: eTable) ^ roundKey
        var substituted: UInt32 = 0
        for box in 0..<8 {
            let six = Int((expanded >> (42 - box * 6)) & 0x3F)
            let row = ((six & 0x20) >> 4) | (six & 1)
            let col = (six >> 1) & 0x0F
            substituted = (substituted << 4) | UInt32(sBoxes[box][row * 16 + col])
        }
        return UInt32(permuteBits(UInt64(substituted), inputWidth: 32, table: pTable))
    }

    private static func cryptBlock(_ input: UInt64, keys: [UInt64]) -> UInt64 {
        let initial = permuteBits(input, inputWidth: 64, table: ip)
        var left = UInt32((initial >> 32) & 0xFFFFFFFF)
        var right = UInt32(initial & 0xFFFFFFFF)
        for k in keys {
            let prev = right
            right = left ^ feistel(right, k)
            left = prev
        }
        let swapped = (UInt64(right) << 32) | UInt64(left)
        return permuteBits(swapped, inputWidth: 64, table: fp)
    }

    static func decryptKrc(_ base64Payload: String, inflateFn: (Data) throws -> Data = { try HostCrypto.inflate($0, format: "zlib") }) -> String? {
        let data = [UInt8](HostCrypto.decodeBase64(base64Payload))
        guard data.count >= 4, Array(data.prefix(4)) == krcMagic else { return nil }
        var compressed = Data(count: data.count - 4)
        for i in 0..<(data.count - 4) {
            compressed[i] = data[i + 4] ^ krcKey[i % krcKey.count]
        }
        guard let inflated = try? inflateFn(compressed) else { return nil }
        return String(data: inflated, encoding: .utf8) ?? String(decoding: inflated, as: UTF8.self)
    }

    static func decryptQrc(_ hexPayload: String, inflateFn: (Data) throws -> Data = { try HostCrypto.inflate($0, format: "zlib") }) -> String? {
        let trimmed = hexPayload.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let encrypted = [UInt8](HostCrypto.decodeHex(trimmed))
        guard !encrypted.isEmpty, encrypted.count % 8 == 0 else { return nil }
        var decrypted = Data(count: encrypted.count)
        var offset = 0
        while offset < encrypted.count {
            let block = wordReversed(Array(encrypted[offset..<(offset + 8)]))
            var v = bytesToUInt64(block)
            v = cryptBlock(v, keys: decryptSchedules[0])
            v = cryptBlock(v, keys: decryptSchedules[1])
            v = cryptBlock(v, keys: decryptSchedules[2])
            let outBlock = wordReversed(uint64ToBytes(v))
            decrypted.replaceSubrange(offset..<(offset + 8), with: outBlock)
            offset += 8
        }
        guard let inflated = try? inflateFn(decrypted) else { return nil }
        let source = String(data: inflated, encoding: .utf8) ?? String(decoding: inflated, as: UTF8.self)
        if let content = extractQrcContent(source, type: "1") ?? extractQrcContent(source, type: "0") {
            return decodeXmlEntities(content)
        }
        return source.hasPrefix("[") ? source : nil
    }

    private static func extractQrcContent(_ source: String, type: String) -> String? {
        let pattern = "<Lyric_1\\s+LyricType=\"\(type)\"\\s+LyricContent=\"([\\s\\S]*?)\"\\s*/>"
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: source, range: NSRange(source.startIndex..., in: source)),
              let range = Range(match.range(at: 1), in: source) else {
            return nil
        }
        return String(source[range])
    }

    private static func decodeXmlEntities(_ src: String) -> String {
        src.replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&amp;", with: "&")
    }

    static func extractLrcxFactors(_ content: String) -> Int {
        guard let regex = try? NSRegularExpression(pattern: "\\[kuwo:([0-7]+)]"),
              let match = regex.firstMatch(in: content, range: NSRange(content.startIndex..., in: content)),
              let range = Range(match.range(at: 1), in: content),
              let value = Int(content[range], radix: 8) else {
            return 11
        }
        return value
    }

    static func decodeLrcxWordTiming(a: Int, b: Int, factors: Int) -> LrcxWordTiming? {
        let sf = factors / 10
        let df = factors % 10
        guard sf != 0, df != 0 else { return nil }
        return LrcxWordTiming(
            start: abs((a + b) / (2 * sf)),
            duration: abs((a - b) / (2 * df))
        )
    }

    static func parseLrcx(_ content: String) -> LrcxParsedResult {
        let factors = extractLrcxFactors(content)
        var lrcLines: [String] = []
        var transLines: [String] = []
        var yrcLines: [String] = []
        var seenTimes = Set<Int64>()

        let headRegex = try? NSRegularExpression(pattern: "^\\[(\\d+):(\\d+(?:\\.\\d+)?)]")
        let wordRegex = try? NSRegularExpression(pattern: "<(-?\\d+),(-?\\d+)>([^<]*)")

        for raw in content.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            let nsLine = line as NSString
            guard let head = headRegex?.firstMatch(in: line, range: NSRange(location: 0, length: nsLine.length)),
                  let min = Int64(nsLine.substring(with: head.range(at: 1))),
                  let sec = Double(nsLine.substring(with: head.range(at: 2))) else {
                continue
            }
            let startMs = min * 60_000 + Int64((sec * 1000.0).rounded())
            let stamp = nsLine.substring(with: head.range)
            let body = nsLine.substring(from: head.range.upperBound)
            let nsBody = body as NSString
            let matches = wordRegex?.matches(in: body, range: NSRange(location: 0, length: nsBody.length)) ?? []
            if matches.isEmpty {
                if seenTimes.contains(startMs) {
                    transLines.append("\(stamp)\(body)")
                } else {
                    seenTimes.insert(startMs)
                    lrcLines.append("\(stamp)\(body)")
                }
            } else {
                var plain = ""
                var yrcParts = ""
                var maxEnd = 0
                for wm in matches {
                    let a = Int(nsBody.substring(with: wm.range(at: 1))) ?? 0
                    let b = Int(nsBody.substring(with: wm.range(at: 2))) ?? 0
                    let txt = nsBody.substring(with: wm.range(at: 3))
                    plain.append(txt)
                    if let timing = decodeLrcxWordTiming(a: a, b: b, factors: factors) {
                        yrcParts.append("(\(startMs + Int64(timing.start)),\(timing.duration),0)\(txt)")
                        maxEnd = max(maxEnd, timing.start + timing.duration)
                    }
                }
                seenTimes.insert(startMs)
                lrcLines.append("\(stamp)\(plain)")
                if !yrcParts.isEmpty {
                    yrcLines.append("[\(startMs),\(maxEnd)]\(yrcParts)")
                }
            }
        }
        return LrcxParsedResult(
            lrc: lrcLines.joined(separator: "\n"),
            translation: transLines.isEmpty ? nil : transLines.joined(separator: "\n"),
            yrc: yrcLines.isEmpty ? nil : yrcLines.joined(separator: "\n"),
            noLyric: lrcLines.isEmpty
        )
    }
}
