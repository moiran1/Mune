import Foundation
import CommonCrypto
import CryptoKit
import Security
import zlib

enum HostCryptoError: LocalizedError {
    case invalidInput(String)
    case cryptoFailure(String)

    var errorDescription: String? {
        switch self {
        case .invalidInput(let msg): return msg
        case .cryptoFailure(let msg): return msg
        }
    }
}

/// 原生加密、摘要、编码与 Zlib 压缩工具（基于 CryptoKit / CommonCrypto / Security / libz）。
enum HostCrypto {
    // MARK: - Base64 & Hex

    static func encodeBase64(_ data: Data, urlSafe: Bool = false) -> String {
        var encoded = data.base64EncodedString()
        if urlSafe {
            encoded = encoded
                .replacingOccurrences(of: "+", with: "-")
                .replacingOccurrences(of: "/", with: "_")
                .replacingOccurrences(of: "=", with: "")
        }
        return encoded
    }

    static func decodeBase64(_ text: String) -> Data {
        var cleaned = text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\r", with: "")
            .replacingOccurrences(of: "\n", with: "")
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        guard !cleaned.isEmpty else { return Data() }
        let rem = cleaned.count % 4
        if rem == 2 {
            cleaned.append("==")
        } else if rem == 3 {
            cleaned.append("=")
        }
        return Data(base64Encoded: cleaned) ?? Data()
    }

    static func encodeHex(_ data: Data) -> String {
        let chars: [Character] = Array("0123456789abcdef")
        var out = String()
        out.reserveCapacity(data.count * 2)
        for byte in data {
            out.append(chars[Int(byte >> 4)])
            out.append(chars[Int(byte & 0x0F)])
        }
        return out
    }

    static func decodeHex(_ text: String) -> Data {
        let bytes = Array(text.utf8.filter { $0 != 0x20 && $0 != 0x09 && $0 != 0x0A && $0 != 0x0D })
        let count = bytes.count / 2
        guard count > 0 else { return Data() }
        var out = Data(capacity: count)
        for i in 0..<count {
            let hi = hexNibble(bytes[i * 2])
            let lo = hexNibble(bytes[i * 2 + 1])
            guard hi >= 0, lo >= 0 else { break }
            out.append(UInt8((hi << 4) | lo))
        }
        return out
    }

    private static func hexNibble(_ c: UInt8) -> Int {
        switch c {
        case 48...57: return Int(c - 48)
        case 65...70: return Int(c - 55)
        case 97...102: return Int(c - 87)
        default: return -1
        }
    }

    // MARK: - Text Encoding

    static func decodeText(_ data: Data, charset: String) -> String {
        let lower = charset.lowercased().replacingOccurrences(of: "_", with: "-")
        switch lower {
        case "latin1", "iso-8859-1":
            return String(data: data, encoding: .isoLatin1) ?? ""
        case "gbk", "gb2312", "gb18030":
            let cfEnc = CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)
            let nsEnc = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cfEnc))
            return String(data: data, encoding: nsEnc) ?? String(decoding: data, as: UTF8.self)
        case "ascii", "us-ascii":
            return String(data: data, encoding: .ascii) ?? String(decoding: data, as: UTF8.self)
        case "utf16", "utf-16", "utf-16le":
            return String(data: data, encoding: .utf16LittleEndian) ?? String(decoding: data, as: UTF8.self)
        case "utf-16be":
            return String(data: data, encoding: .utf16BigEndian) ?? String(decoding: data, as: UTF8.self)
        default:
            return String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
        }
    }

    // MARK: - Hash & HMAC

    static func hash(algorithm: String, data: Data) throws -> Data {
        switch algorithm.lowercased().replacingOccurrences(of: "-", with: "") {
        case "md5":
            return Data(Insecure.MD5.hash(data: data))
        case "sha1":
            return Data(Insecure.SHA1.hash(data: data))
        case "sha256":
            return Data(SHA256.hash(data: data))
        case "sha384":
            return Data(SHA384.hash(data: data))
        case "sha512":
            return Data(SHA512.hash(data: data))
        default:
            throw HostCryptoError.invalidInput("不支持的哈希算法：\(algorithm)")
        }
    }

    static func hmac(algorithm: String, key: Data, data: Data) throws -> Data {
        let symKey = SymmetricKey(data: key)
        switch algorithm.lowercased().replacingOccurrences(of: "-", with: "") {
        case "md5":
            return Data(HMAC<Insecure.MD5>.authenticationCode(for: data, using: symKey))
        case "sha1":
            return Data(HMAC<Insecure.SHA1>.authenticationCode(for: data, using: symKey))
        case "sha256":
            return Data(HMAC<SHA256>.authenticationCode(for: data, using: symKey))
        case "sha384":
            return Data(HMAC<SHA384>.authenticationCode(for: data, using: symKey))
        case "sha512":
            return Data(HMAC<SHA512>.authenticationCode(for: data, using: symKey))
        default:
            throw HostCryptoError.invalidInput("不支持的 HMAC 算法：\(algorithm)")
        }
    }

    // MARK: - Symmetric Cipher (AES / DES / 3DES)

    static func cipher(
        algorithm: String,
        mode: String,
        encrypt: Bool,
        data: Data,
        key: Data,
        iv: Data = Data(),
        padding: Bool = true,
        aad: Data = Data(),
        tag: Data = Data()
    ) throws -> Data {
        let lowerAlg = algorithm.lowercased()
        let upperMode = mode.uppercased()

        if upperMode == "GCM" {
            let symKey = SymmetricKey(data: key)
            let nonce = try AES.GCM.Nonce(data: iv)
            if encrypt {
                let sealed = try AES.GCM.seal(data, using: symKey, nonce: nonce, authenticating: aad)
                return sealed.ciphertext + sealed.tag
            } else {
                let actualCipher: Data
                let actualTag: Data
                if !tag.isEmpty {
                    actualCipher = data
                    actualTag = tag
                } else if data.count >= 16 {
                    actualCipher = data.prefix(data.count - 16)
                    actualTag = data.suffix(16)
                } else {
                    throw HostCryptoError.invalidInput("GCM 密文长度无效")
                }
                let box = try AES.GCM.SealedBox(nonce: nonce, ciphertext: actualCipher, tag: actualTag)
                return try AES.GCM.open(box, using: symKey, authenticating: aad)
            }
        }

        let ccAlg: CCAlgorithm
        let blockSize: Int
        switch lowerAlg {
        case "des":
            ccAlg = CCAlgorithm(kCCAlgorithmDES)
            blockSize = kCCBlockSizeDES
        case "des3", "3des", "desede":
            ccAlg = CCAlgorithm(kCCAlgorithm3DES)
            blockSize = kCCBlockSize3DES
        default:
            ccAlg = CCAlgorithm(kCCAlgorithmAES)
            blockSize = kCCBlockSizeAES128
        }

        let ccOp: CCOperation = encrypt ? CCOperation(kCCEncrypt) : CCOperation(kCCDecrypt)

        if upperMode == "CTR" {
            var cryptorRef: CCCryptorRef?
            let ivBytes = [UInt8](iv.prefix(blockSize)) + Array(repeating: 0, count: max(0, blockSize - iv.count))
            let createStatus = key.withUnsafeBytes { keyBuf in
                ivBytes.withUnsafeBytes { ivBuf in
                    CCCryptorCreateWithMode(
                        ccOp,
                        CCMode(kCCModeCTR),
                        ccAlg,
                        CCPadding(ccNoPadding),
                        ivBuf.baseAddress,
                        keyBuf.baseAddress,
                        key.count,
                        nil,
                        0,
                        0,
                        CCModeOptions(kCCModeOptionCTR_BE),
                        &cryptorRef
                    )
                }
            }
            guard createStatus == kCCSuccess, let cryptor = cryptorRef else {
                throw HostCryptoError.cryptoFailure("CCCryptor CTR 初始化失败：\(createStatus)")
            }
            defer { CCCryptorRelease(cryptor) }
            var outData = Data(count: data.count + blockSize)
            var outLen = 0
            let updateStatus = outData.withUnsafeMutableBytes { outBuf in
                data.withUnsafeBytes { inBuf in
                    CCCryptorUpdate(cryptor, inBuf.baseAddress, data.count, outBuf.baseAddress, outBuf.count, &outLen)
                }
            }
            guard updateStatus == kCCSuccess else {
                throw HostCryptoError.cryptoFailure("CCCryptor CTR 执行失败：\(updateStatus)")
            }
            outData.count = outLen
            return outData
        }

        var options: CCOptions = 0
        if upperMode == "ECB" {
            options |= CCOptions(kCCOptionECBMode)
        }
        if padding {
            options |= CCOptions(kCCOptionPKCS7Padding)
        }

        let outCapacity = data.count + blockSize
        var outData = Data(count: outCapacity)
        var outLength = 0
        let paddedIv = upperMode == "ECB" ? Data() : (iv.prefix(blockSize) + Data(repeating: 0, count: max(0, blockSize - iv.count)))

        let status = outData.withUnsafeMutableBytes { outBuf in
            data.withUnsafeBytes { inBuf in
                key.withUnsafeBytes { keyBuf in
                    paddedIv.withUnsafeBytes { ivBuf in
                        CCCrypt(
                            ccOp,
                            ccAlg,
                            options,
                            keyBuf.baseAddress,
                            key.count,
                            upperMode == "ECB" ? nil : ivBuf.baseAddress,
                            inBuf.baseAddress,
                            data.count,
                            outBuf.baseAddress,
                            outCapacity,
                            &outLength
                        )
                    }
                }
            }
        }
        guard status == kCCSuccess else {
            throw HostCryptoError.cryptoFailure("CCCrypt 失败：\(status)")
        }
        outData.count = outLength
        return outData
    }

    // MARK: - RSA Public Key Encryption

    static func rsaEncrypt(data: Data, publicKeyPem: String, padding: String) throws -> Data {
        let b64 = publicKeyPem
            .replacingOccurrences(of: "-----BEGIN PUBLIC KEY-----", with: "")
            .replacingOccurrences(of: "-----END PUBLIC KEY-----", with: "")
            .replacingOccurrences(of: "-----BEGIN RSA PUBLIC KEY-----", with: "")
            .replacingOccurrences(of: "-----END RSA PUBLIC KEY-----", with: "")
            .components(separatedBy: .whitespacesAndNewlines)
            .joined()
        let der = decodeBase64(b64)
        guard !der.isEmpty else {
            throw HostCryptoError.invalidInput("RSA 公钥为空或格式无效")
        }
        let pkcs1 = stripX509SubjectPublicKeyInfoHeader(der)
        let attrs: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
            kSecAttrKeyClass as String: kSecAttrKeyClassPublic
        ]
        var cfError: Unmanaged<CFError>?
        let key: SecKey
        if let k = SecKeyCreateWithData(pkcs1 as CFData, attrs as CFDictionary, &cfError) {
            key = k
        } else if let k = SecKeyCreateWithData(der as CFData, attrs as CFDictionary, &cfError) {
            key = k
        } else {
            throw HostCryptoError.cryptoFailure("RSA 公钥加载失败：\(cfError?.takeRetainedValue().localizedDescription ?? "unknown")")
        }

        let secAlg: SecKeyAlgorithm
        var input = data
        switch padding.lowercased() {
        case "none", "nopadding", "raw":
            secAlg = .rsaEncryptionRaw
            let blockSize = SecKeyGetBlockSize(key)
            if input.count < blockSize {
                input = Data(repeating: 0, count: blockSize - input.count) + input
            }
        case "oaep":
            secAlg = .rsaEncryptionOAEPSHA1
        default:
            secAlg = .rsaEncryptionPKCS1
        }
        guard let encrypted = SecKeyCreateEncryptedData(key, secAlg, input as CFData, &cfError) as Data? else {
            throw HostCryptoError.cryptoFailure("RSA 加密失败：\(cfError?.takeRetainedValue().localizedDescription ?? "unknown")")
        }
        return encrypted
    }

    /// 如果 DER 为 X.509 SubjectPublicKeyInfo，剥离外层头保留 PKCS#1 RSAPublicKey。
    private static func stripX509SubjectPublicKeyInfoHeader(_ der: Data) -> Data {
        let bytes = [UInt8](der)
        guard bytes.count > 22, bytes[0] == 0x30 else { return der }
        var idx = 1
        guard readAsn1Length(bytes, &idx) != nil else { return der }
        // 寻找 rsaEncryption OID: 06 09 2A 86 48 86 F7 0D 01 01 01
        let oid: [UInt8] = [0x06, 0x09, 0x2A, 0x86, 0x48, 0x86, 0xF7, 0x0D, 0x01, 0x01, 0x01]
        guard idx < bytes.count, bytes[idx] == 0x30 else { return der }
        idx += 1
        guard let algLen = readAsn1Length(bytes, &idx) else { return der }
        guard idx + algLen <= bytes.count else { return der }
        let algSlice = Array(bytes[idx..<(idx + algLen)])
        guard algSlice.count >= oid.count, Array(algSlice.prefix(oid.count)) == oid else { return der }
        idx += algLen
        guard idx < bytes.count, bytes[idx] == 0x03 else { return der }
        idx += 1
        guard let bitLen = readAsn1Length(bytes, &idx), bitLen > 1, idx + bitLen <= bytes.count else { return der }
        // 跳过 unused bits 字节 (0x00)
        return Data(bytes[(idx + 1)..<(idx + bitLen)])
    }

    private static func readAsn1Length(_ bytes: [UInt8], _ idx: inout Int) -> Int? {
        guard idx < bytes.count else { return nil }
        let first = bytes[idx]
        idx += 1
        if first < 0x80 {
            return Int(first)
        }
        let numBytes = Int(first & 0x7F)
        guard numBytes > 0, numBytes <= 4, idx + numBytes <= bytes.count else { return nil }
        var value = 0
        for _ in 0..<numBytes {
            value = (value << 8) | Int(bytes[idx])
            idx += 1
        }
        return value
    }

    // MARK: - Zlib (libz)

    static func inflate(_ data: Data, format: String = "zlib") throws -> Data {
        guard !data.isEmpty else { return Data() }
        let windowBits: Int32
        switch format.lowercased() {
        case "gzip": windowBits = 15 + 16
        case "raw", "deflateraw": windowBits = -15
        default: windowBits = 15
        }
        return try zlibInflate(data, windowBits: windowBits)
    }

    static func deflate(_ data: Data, format: String = "zlib") throws -> Data {
        let windowBits: Int32
        switch format.lowercased() {
        case "gzip": windowBits = 15 + 16
        case "raw", "deflateraw": windowBits = -15
        default: windowBits = 15
        }
        return try zlibDeflate(data, windowBits: windowBits)
    }

    private static func zlibInflate(_ data: Data, windowBits: Int32) throws -> Data {
        var stream = z_stream()
        let initStatus = inflateInit2_(&stream, windowBits, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size))
        guard initStatus == Z_OK else {
            throw HostCryptoError.cryptoFailure("inflateInit2 失败：\(initStatus)")
        }
        defer { inflateEnd(&stream) }

        var output = Data()
        let chunkSize = max(4096, data.count * 2)
        var buffer = [UInt8](repeating: 0, count: chunkSize)

        let rc: Int32 = data.withUnsafeBytes { inPtr in
            guard let base = inPtr.bindMemory(to: Bytef.self).baseAddress else { return Z_OK }
            stream.next_in = UnsafeMutablePointer(mutating: base)
            stream.avail_in = uInt(data.count)
            var status: Int32 = Z_OK
            repeat {
                buffer.withUnsafeMutableBytes { outPtr in
                    stream.next_out = outPtr.bindMemory(to: Bytef.self).baseAddress
                    stream.avail_out = uInt(chunkSize)
                    status = zlib.inflate(&stream, Z_NO_FLUSH)
                }
                let produced = chunkSize - Int(stream.avail_out)
                if produced > 0 {
                    output.append(contentsOf: buffer[0..<produced])
                }
            } while status == Z_OK && stream.avail_in > 0 || (status == Z_OK && producedWasFull(stream.avail_out))
            return status
        }

        if rc != Z_STREAM_END && rc != Z_OK {
            throw HostCryptoError.cryptoFailure("zlib inflate 失败：\(rc)")
        }
        return output
    }

    private static func producedWasFull(_ availOut: uInt) -> Bool {
        availOut == 0
    }

    private static func zlibDeflate(_ data: Data, windowBits: Int32) throws -> Data {
        var stream = z_stream()
        let initStatus = deflateInit2_(
            &stream,
            Z_DEFAULT_COMPRESSION,
            Z_DEFLATED,
            windowBits,
            8,
            Z_DEFAULT_STRATEGY,
            ZLIB_VERSION,
            Int32(MemoryLayout<z_stream>.size)
        )
        guard initStatus == Z_OK else {
            throw HostCryptoError.cryptoFailure("deflateInit2 失败：\(initStatus)")
        }
        defer { deflateEnd(&stream) }

        var output = Data()
        let chunkSize = max(4096, data.count + 64)
        var buffer = [UInt8](repeating: 0, count: chunkSize)

        let rc: Int32 = data.withUnsafeBytes { inPtr in
            if let base = inPtr.bindMemory(to: Bytef.self).baseAddress {
                stream.next_in = UnsafeMutablePointer(mutating: base)
                stream.avail_in = uInt(data.count)
            } else {
                stream.next_in = nil
                stream.avail_in = 0
            }
            var status: Int32 = Z_OK
            repeat {
                buffer.withUnsafeMutableBytes { outPtr in
                    stream.next_out = outPtr.bindMemory(to: Bytef.self).baseAddress
                    stream.avail_out = uInt(chunkSize)
                    status = zlib.deflate(&stream, Z_FINISH)
                }
                let produced = chunkSize - Int(stream.avail_out)
                if produced > 0 {
                    output.append(contentsOf: buffer[0..<produced])
                }
            } while status == Z_OK
            return status
        }

        guard rc == Z_STREAM_END else {
            throw HostCryptoError.cryptoFailure("zlib deflate 失败：\(rc)")
        }
        return output
    }

    // MARK: - Random & UUID

    static func randomBytes(_ count: Int) -> Data {
        let clamped = max(0, min(count, 4096))
        guard clamped > 0 else { return Data() }
        var bytes = [UInt8](repeating: 0, count: clamped)
        let rc = SecRandomCopyBytes(kSecRandomDefault, clamped, &bytes)
        guard rc == errSecSuccess else {
            preconditionFailure("SecRandomCopyBytes 失败：\(rc)")
        }
        return Data(bytes)
    }

    static func uuid() -> String {
        UUID().uuidString.lowercased()
    }
}
