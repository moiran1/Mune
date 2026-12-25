import Foundation

/// 汽水音乐 `play_auth`（`spade_a`）密钥派生与 MP4 AES-128-CTR 解密。
enum QishuiDecryptor {
    static func deriveKey(_ playAuth: String) throws -> Data {
        let data = [UInt8](HostCrypto.decodeBase64(playAuth.trimmingCharacters(in: .whitespacesAndNewlines)))
        guard data.count >= 3 else {
            throw HostCryptoError.invalidInput("汽水音频解密失败")
        }
        let padding = Int(data[0] ^ data[1] ^ data[2]) - 48
        guard padding >= 0, padding <= data.count - 2 else {
            throw HostCryptoError.invalidInput("汽水音频解密失败")
        }
        let encoded = Array(data[1..<(data.count - padding)])
        guard !encoded.isEmpty else {
            throw HostCryptoError.invalidInput("汽水音频解密失败")
        }
        var decoded = [UInt8](repeating: 0, count: encoded.count)
        for i in encoded.indices {
            let prev: UInt8
            if i == 0 {
                prev = 0xFA
            } else if i == 1 {
                prev = 0x55
            } else {
                prev = encoded[i - 2]
            }
            var v = Int(encoded[i] ^ prev) - i.nonzeroBitCount - 21
            if v < 0 { v += 255 }
            decoded[i] = UInt8(v & 0xFF)
        }
        let skipStr = String(UnicodeScalar(decoded[0]))
        guard let skip = Int(skipStr, radix: 36), decoded.count >= 33, decoded.count - skip == 33 else {
            throw HostCryptoError.invalidInput("汽水音频解密失败")
        }
        let hexStr = String(decoding: decoded[1..<33], as: UTF8.self)
        let key = HostCrypto.decodeHex(hexStr)
        guard key.count == 16 else {
            throw HostCryptoError.invalidInput("汽水音频解密失败")
        }
        return key
    }

    private struct Mp4Box {
        let type: String
        let start: Int
        let payloadStart: Int
        let end: Int
    }

    private static func readU32(_ b: [UInt8], _ off: Int) -> UInt64 {
        (UInt64(b[off]) << 24) |
            (UInt64(b[off + 1]) << 16) |
            (UInt64(b[off + 2]) << 8) |
            UInt64(b[off + 3])
    }

    private static func parseBoxes(_ bytes: [UInt8], start: Int, end: Int) -> [Mp4Box] {
        var out: [Mp4Box] = []
        var cursor = start
        while cursor < end {
            let rem = end - cursor
            if rem < 8 || out.count >= 8192 { break }
            var size = readU32(bytes, cursor)
            let headerLen = size == 1 ? 16 : 8
            if size == 1 && rem >= 16 {
                size = (readU32(bytes, cursor + 8) << 32) | readU32(bytes, cursor + 12)
            } else if size == 0 {
                size = UInt64(rem)
            }
            if size < UInt64(headerLen) || size > UInt64(rem) { break }
            let boxEnd = cursor + Int(size)
            let type = String(decoding: bytes[(cursor + 4)..<(cursor + 8)], as: UTF8.self)
            out.append(Mp4Box(type: type, start: cursor, payloadStart: cursor + headerLen, end: boxEnd))
            cursor = boxEnd
        }
        return out
    }

    static func decrypt(_ data: Data, playAuth: String) throws -> Data {
        let key = try deriveKey(playAuth)
        var out = [UInt8](data)
        let top = parseBoxes(out, start: 0, end: out.count)
        guard let mdat = top.first(where: { $0.type == "mdat" }),
              let moov = top.first(where: { $0.type == "moov" }),
              let trak = parseBoxes(out, start: moov.payloadStart, end: moov.end).first(where: { $0.type == "trak" }),
              let mdia = parseBoxes(out, start: trak.payloadStart, end: trak.end).first(where: { $0.type == "mdia" }),
              let minf = parseBoxes(out, start: mdia.payloadStart, end: mdia.end).first(where: { $0.type == "minf" }),
              let stbl = parseBoxes(out, start: minf.payloadStart, end: minf.end).first(where: { $0.type == "stbl" }) else {
            return data
        }
        let stblKids = parseBoxes(out, start: stbl.payloadStart, end: stbl.end)
        guard let senc = stblKids.first(where: { $0.type == "senc" }),
              let stsz = stblKids.first(where: { $0.type == "stsz" }) else {
            return data
        }
        let sampleSizes = parseStsz(out, box: stsz)
        guard !sampleSizes.isEmpty else { return data }
        let ivs = parseSenc(out, box: senc, expectedCount: sampleSizes.count)

        var offset = mdat.payloadStart
        for (i, len) in sampleSizes.enumerated() {
            if offset + len > mdat.end { break }
            var iv = Data(count: 16)
            if i < ivs.count {
                let src = ivs[i]
                iv.replaceSubrange(0..<min(src.count, 8), with: src.prefix(8))
            }
            let enc = Data(out[offset..<(offset + len)])
            let dec = try HostCrypto.cipher(algorithm: "aes", mode: "ctr", encrypt: false, data: enc, key: key, iv: iv, padding: false)
            out.replaceSubrange(offset..<(offset + dec.count), with: dec)
            offset += len
        }
        return Data(out)
    }

    private static func parseStsz(_ bytes: [UInt8], box: Mp4Box) -> [Int] {
        let p = box.payloadStart
        guard p + 12 <= box.end else { return [] }
        let defaultSize = Int(readU32(bytes, p + 4))
        let count = Int(readU32(bytes, p + 8))
        guard count > 0 else { return [] }
        if defaultSize > 0 { return Array(repeating: defaultSize, count: count) }
        var out: [Int] = []
        out.reserveCapacity(count)
        for i in 0..<count {
            let off = p + 12 + i * 4
            if off + 4 > box.end { break }
            out.append(Int(readU32(bytes, off)))
        }
        return out
    }

    private static func parseSenc(_ bytes: [UInt8], box: Mp4Box, expectedCount: Int) -> [[UInt8]] {
        let p = box.payloadStart
        guard p + 8 <= box.end else { return [] }
        let flags = (Int(bytes[p + 1]) << 16) | (Int(bytes[p + 2]) << 8) | Int(bytes[p + 3])
        let hasSubsamples = (flags & 0x02) != 0
        let count = min(Int(readU32(bytes, p + 4)), expectedCount)
        var cursor = p + 8
        var list: [[UInt8]] = []
        list.reserveCapacity(count)
        for _ in 0..<count {
            if cursor + 8 > box.end { break }
            list.append(Array(bytes[cursor..<(cursor + 8)]))
            cursor += 8
            if hasSubsamples && cursor + 2 <= box.end {
                let subCount = (Int(bytes[cursor]) << 8) | Int(bytes[cursor + 1])
                cursor += 2 + subCount * 6
            }
        }
        return list
    }
}
