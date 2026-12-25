import Foundation

enum QMCDecryptor {
    private static let v2Prefix = Array("QQMusic EncV2,Key:".utf8)
    private static let mixKey1: [UInt8] = [
        0x33, 0x38, 0x36, 0x5A, 0x4A, 0x59, 0x21, 0x40,
        0x23, 0x2A, 0x24, 0x25, 0x5E, 0x26, 0x29, 0x28
    ]
    private static let mixKey2: [UInt8] = [
        0x2A, 0x2A, 0x23, 0x21, 0x28, 0x23, 0x24, 0x25,
        0x26, 0x5E, 0x61, 0x31, 0x63, 0x5A, 0x2C, 0x54
    ]
    private static let firstSegment = 128
    private static let segmentSize = 5120

    static func simpleKey() -> [UInt8] {
        (0..<8).map { i in
            UInt8(Int(abs(tan(106.0 + Double(i) * 0.1)) * 100.0) & 0xFF)
        }
    }

    private static func readUInt32BE(_ b: [UInt8], _ offset: Int) -> UInt32 {
        (UInt32(b[offset]) << 24) |
            (UInt32(b[offset + 1]) << 16) |
            (UInt32(b[offset + 2]) << 8) |
            UInt32(b[offset + 3])
    }

    private static func teaBlockDecrypt(_ block: [UInt8], _ k: [UInt32]) -> [UInt8] {
        var v0 = readUInt32BE(block, 0)
        var v1 = readUInt32BE(block, 4)
        let delta: UInt32 = 0x9E3779B9
        var sum: UInt32 = delta &* 16
        for _ in 0..<16 {
            let t1 = ((v0 << 4) &+ k[2]) ^ (v0 &+ sum) ^ ((v0 >> 5) &+ k[3])
            v1 = v1 &- t1
            let t0 = ((v1 << 4) &+ k[0]) ^ (v1 &+ sum) ^ ((v1 >> 5) &+ k[1])
            v0 = v0 &- t0
            sum = sum &- delta
        }
        return [
            UInt8((v0 >> 24) & 0xFF),
            UInt8((v0 >> 16) & 0xFF),
            UInt8((v0 >> 8) & 0xFF),
            UInt8(v0 & 0xFF),
            UInt8((v1 >> 24) & 0xFF),
            UInt8((v1 >> 16) & 0xFF),
            UInt8((v1 >> 8) & 0xFF),
            UInt8(v1 & 0xFF)
        ]
    }

    static func teaDecrypt(_ input: [UInt8], key: [UInt8]) throws -> [UInt8] {
        guard input.count % 8 == 0, input.count >= 16, key.count == 16 else {
            throw HostCryptoError.invalidInput("加密文件的密钥无效")
        }
        let k = (0..<4).map { readUInt32BE(key, $0 * 4) }
        var dest = teaBlockDecrypt(Array(input[0..<8]), k)
        let padding = Int(dest[0] & 0x07)
        let outputCount = input.count - 1 - padding - 2 - 7
        guard outputCount >= 0 else {
            throw HostCryptoError.invalidInput("加密文件的密钥无效")
        }
        var output = [UInt8](repeating: 0, count: outputCount)
        var outIdx = 0
        var previous = [UInt8](repeating: 0, count: 8)
        var current = Array(input[0..<8])
        var position = 8
        var index = 1 + padding

        func advanceBlock() throws {
            guard position + 8 <= input.count else {
                throw HostCryptoError.invalidInput("加密文件的密钥无效")
            }
            previous = current
            current = Array(input[position..<(position + 8)])
            let xored = (0..<8).map { dest[$0] ^ current[$0] }
            dest = teaBlockDecrypt(xored, k)
            position += 8
            index = 0
        }

        var salt = 1
        while salt <= 2 {
            if index < 8 {
                index += 1
                salt += 1
            } else {
                try advanceBlock()
            }
        }
        while outIdx < outputCount {
            if index < 8 {
                output[outIdx] = dest[index] ^ previous[index]
                outIdx += 1
                index += 1
            } else {
                try advanceBlock()
            }
        }
        return output
    }

    static func deriveKey(_ ekey: String) throws -> [UInt8] {
        let trimmed = ekey.trimmingCharacters(in: .whitespacesAndNewlines)
        var raw = [UInt8](HostCrypto.decodeBase64(trimmed))
        if raw.count >= v2Prefix.count && Array(raw.prefix(v2Prefix.count)) == v2Prefix {
            var inner = Array(raw.dropFirst(v2Prefix.count))
            inner = try teaDecrypt(inner, key: mixKey1)
            inner = try teaDecrypt(inner, key: mixKey2)
            raw = [UInt8](HostCrypto.decodeBase64(String(decoding: inner, as: UTF8.self)))
        }
        guard raw.count >= 16 else {
            throw HostCryptoError.invalidInput("加密文件的密钥无效")
        }
        let simple = simpleKey()
        var teaKey = [UInt8](repeating: 0, count: 16)
        for i in 0..<8 {
            teaKey[i << 1] = simple[i]
            teaKey[(i << 1) + 1] = raw[i]
        }
        let tail = try teaDecrypt(Array(raw[8..<raw.count]), key: teaKey)
        return Array(raw[0..<8]) + tail
    }

    static func decrypt(_ data: Data, ekey: String) throws -> Data {
        let key = try deriveKey(ekey)
        var out = [UInt8](data)
        if key.count > 300 {
            rc4Decrypt(&out, key: key)
        } else {
            mapDecrypt(&out, key: key)
        }
        return Data(out)
    }

    private static func mapDecrypt(_ bytes: inout [UInt8], key: [UInt8]) {
        let n = key.count
        guard n > 0 else { return }
        for i in bytes.indices {
            var position = i
            if position > 0x7FFF { position %= 0x7FFF }
            let index = Int((Int64(position) * Int64(position) + 71214) % Int64(n))
            let value = key[index]
            let rotate = ((index & 0x07) + 4) % 8
            let rotated = UInt8(((UInt16(value) << rotate) | (UInt16(value) >> rotate)) & 0xFF)
            bytes[i] ^= rotated
        }
    }

    private static func rc4Decrypt(_ bytes: inout [UInt8], key: [UInt8]) {
        let n = key.count
        guard n > 0 else { return }
        var box = (0..<n).map { UInt8($0 & 0xFF) }
        var j = 0
        for i in 0..<n {
            j = (j + Int(box[i]) + Int(key[i % n])) % n
            box.swapAt(i, j)
        }
        var hash: UInt64 = 1
        for i in 0..<n {
            let v = UInt64(key[i])
            if v == 0 { continue }
            let next = (hash &* v) & 0xFFFFFFFF
            if next == 0 || next <= hash { break }
            hash = next
        }

        func segmentKey(_ id: Int) -> Int {
            let seed = Int(key[id % n])
            if seed == 0 { return 0 }
            let idx = Int64((Double(hash) / (Double(id + 1) * Double(seed))) * 100.0)
            return Int(idx % Int64(n))
        }

        var offset = 0
        var remaining = bytes.count
        if offset < firstSegment {
            let count = min(remaining, firstSegment - offset)
            for i in 0..<count {
                bytes[offset + i] ^= key[segmentKey(offset + i)]
            }
            offset += count
            remaining -= count
        }

        var scratch = [UInt8](repeating: 0, count: n)
        while remaining > 0 {
            let count = min(remaining, segmentSize - (offset % segmentSize))
            scratch = box
            var sJ = 0
            var sK = 0
            let skip = (offset % segmentSize) + segmentKey(offset / segmentSize)
            for i in (-skip)..<count {
                sJ += 1
                if sJ == n { sJ = 0 }
                sK += Int(scratch[sJ])
                if sK >= n { sK %= n }
                scratch.swapAt(sJ, sK)
                if i >= 0 {
                    var sum = Int(scratch[sJ]) + Int(scratch[sK])
                    if sum >= n { sum %= n }
                    bytes[offset + i] ^= scratch[sum]
                }
            }
            offset += count
            remaining -= count
        }
    }
}
