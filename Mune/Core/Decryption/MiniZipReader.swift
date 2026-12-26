import Foundation

/// 轻量纯 Swift ZIP 解析器，专用于解压 `.codaplugin` 插件包（支持 STORE 与 DEFLATE）。
enum MiniZipReader {
    static let maxEntries = 200
    static let maxTotalUncompressedBytes = 50 * 1024 * 1024

    enum ZipError: LocalizedError {
        case invalidArchive(String)
        case unsupportedCompression(UInt16)

        var errorDescription: String? {
            switch self {
            case .invalidArchive(let msg): return "无效的 ZIP 包：\(msg)"
            case .unsupportedCompression(let method): return "不支持的 ZIP 压缩方式：\(method)"
            }
        }
    }

    static func readAllEntries(_ data: Data) throws -> [String: Data] {
        let bytes = [UInt8](data)
        guard bytes.count >= 22 else {
            throw ZipError.invalidArchive("文件过小")
        }

        // 查找 End of Central Directory (0x06054b50)
        var eocdOffset = -1
        let minOffset = max(0, bytes.count - 65557)
        var i = bytes.count - 22
        while i >= minOffset {
            if bytes[i] == 0x50 && bytes[i + 1] == 0x4B && bytes[i + 2] == 0x05 && bytes[i + 3] == 0x06 {
                eocdOffset = i
                break
            }
            i -= 1
        }
        guard eocdOffset >= 0 else {
            throw ZipError.invalidArchive("找不到 EOCD 目录尾")
        }

        let entryCount = Int(readU16(bytes, eocdOffset + 10))
        guard entryCount <= Self.maxEntries else {
            throw ZipError.invalidArchive("压缩包条目过多（\(entryCount) > \(Self.maxEntries)）")
        }
        let cdOffset = Int(readU32(bytes, eocdOffset + 16))
        var cursor = cdOffset
        var result: [String: Data] = [:]
        var totalUncompressedBytes = 0

        for _ in 0..<entryCount {
            guard cursor + 46 <= bytes.count,
                  bytes[cursor] == 0x50, bytes[cursor + 1] == 0x4B,
                  bytes[cursor + 2] == 0x01, bytes[cursor + 3] == 0x02 else {
                break
            }
            let method = readU16(bytes, cursor + 10)
            let compressedSize = Int(readU32(bytes, cursor + 20))
            let uncompressedSize = Int(readU32(bytes, cursor + 24))
            if uncompressedSize > Self.maxTotalUncompressedBytes {
                throw ZipError.invalidArchive("单个条目解压体积超出上限")
            }
            let nameLen = Int(readU16(bytes, cursor + 28))
            let extraLen = Int(readU16(bytes, cursor + 30))
            let commentLen = Int(readU16(bytes, cursor + 32))
            let localHeaderOffset = Int(readU32(bytes, cursor + 42))
            guard cursor + 46 + nameLen <= bytes.count else { break }
            let name = String(decoding: bytes[(cursor + 46)..<(cursor + 46 + nameLen)], as: UTF8.self)
            cursor += 46 + nameLen + extraLen + commentLen

            // 跳过目录条目和 __MACOSX
            if name.hasSuffix("/") || name.contains("__MACOSX/") { continue }
            guard localHeaderOffset + 30 <= bytes.count,
                  bytes[localHeaderOffset] == 0x50, bytes[localHeaderOffset + 1] == 0x4B,
                  bytes[localHeaderOffset + 2] == 0x03, bytes[localHeaderOffset + 3] == 0x04 else {
                continue
            }
            let localNameLen = Int(readU16(bytes, localHeaderOffset + 26))
            let localExtraLen = Int(readU16(bytes, localHeaderOffset + 28))
            let dataStart = localHeaderOffset + 30 + localNameLen + localExtraLen
            guard dataStart + compressedSize <= bytes.count else { continue }
            let payload = Data(bytes[dataStart..<(dataStart + compressedSize)])

            let extracted: Data
            switch method {
            case 0: // STORE
                extracted = payload
            case 8: // DEFLATE (raw)
                extracted = try HostCrypto.inflate(payload, format: "raw")
            default:
                throw ZipError.unsupportedCompression(method)
            }
            totalUncompressedBytes += extracted.count
            guard totalUncompressedBytes <= Self.maxTotalUncompressedBytes else {
                throw ZipError.invalidArchive("压缩包总解压体积超出 50MB 上限")
            }
            result[name] = extracted
        }
        return result
    }

    /// 供单元测试构建迷你 `.codaplugin` 测试包使用（STORE 模式）。
    static func makeStoredZip(_ files: [String: Data]) -> Data {
        var out = Data()
        var central = Data()
        var entriesCount: UInt16 = 0

        for (name, content) in files.sorted(by: { $0.key < $1.key }) {
            let nameBytes = Data(name.utf8)
            let localOffset = UInt32(out.count)
            let crc = crc32(content)
            let size = UInt32(content.count)

            // Local file header
            appendU32(&out, 0x04034b50)
            appendU16(&out, 20) // version needed
            appendU16(&out, 0)  // flags
            appendU16(&out, 0)  // method STORE
            appendU16(&out, 0)  // mod time
            appendU16(&out, 0)  // mod date
            appendU32(&out, crc)
            appendU32(&out, size)
            appendU32(&out, size)
            appendU16(&out, UInt16(nameBytes.count))
            appendU16(&out, 0)  // extra len
            out.append(nameBytes)
            out.append(content)

            // Central directory header
            appendU32(&central, 0x02014b50)
            appendU16(&central, 20) // version made by
            appendU16(&central, 20) // version needed
            appendU16(&central, 0)  // flags
            appendU16(&central, 0)  // method
            appendU16(&central, 0)  // mod time
            appendU16(&central, 0)  // mod date
            appendU32(&central, crc)
            appendU32(&central, size)
            appendU32(&central, size)
            appendU16(&central, UInt16(nameBytes.count))
            appendU16(&central, 0) // extra
            appendU16(&central, 0) // comment
            appendU16(&central, 0) // disk
            appendU16(&central, 0) // internal attrs
            appendU32(&central, 0) // external attrs
            appendU32(&central, localOffset)
            central.append(nameBytes)

            entriesCount += 1
        }

        let cdOffset = UInt32(out.count)
        let cdSize = UInt32(central.count)
        out.append(central)

        // End of central directory
        appendU32(&out, 0x06054b50)
        appendU16(&out, 0) // disk
        appendU16(&out, 0) // cd disk
        appendU16(&out, entriesCount)
        appendU16(&out, entriesCount)
        appendU32(&out, cdSize)
        appendU32(&out, cdOffset)
        appendU16(&out, 0) // comment len
        return out
    }

    private static func readU16(_ b: [UInt8], _ o: Int) -> UInt16 {
        UInt16(b[o]) | (UInt16(b[o + 1]) << 8)
    }

    private static func readU32(_ b: [UInt8], _ o: Int) -> UInt32 {
        UInt32(b[o]) | (UInt32(b[o + 1]) << 8) | (UInt32(b[o + 2]) << 16) | (UInt32(b[o + 3]) << 24)
    }

    private static func appendU16(_ data: inout Data, _ v: UInt16) {
        data.append(UInt8(v & 0xFF))
        data.append(UInt8((v >> 8) & 0xFF))
    }

    private static func appendU32(_ data: inout Data, _ v: UInt32) {
        data.append(UInt8(v & 0xFF))
        data.append(UInt8((v >> 8) & 0xFF))
        data.append(UInt8((v >> 16) & 0xFF))
        data.append(UInt8((v >> 24) & 0xFF))
    }

    private static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFFFFFF
        for byte in data {
            crc ^= UInt32(byte)
            for _ in 0..<8 {
                let mask = UInt32(bitPattern: -Int32(crc & 1))
                crc = (crc >> 1) ^ (0xEDB88320 & mask)
            }
        }
        return ~crc
    }
}
