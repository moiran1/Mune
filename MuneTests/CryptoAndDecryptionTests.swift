import XCTest
@testable import Mune

final class CryptoAndDecryptionTests: XCTestCase {
    func testHashAndHmac() throws {
        let md5 = try HostCrypto.hash(algorithm: "md5", data: Data("mune".utf8))
        XCTAssertEqual(HostCrypto.encodeHex(md5).count, 32)
        let sha = try HostCrypto.hash(algorithm: "sha256", data: Data("mune".utf8))
        XCTAssertEqual(sha.count, 32)
        let mac = try HostCrypto.hmac(algorithm: "sha256", key: Data("secret".utf8), data: Data("hello".utf8))
        XCTAssertEqual(mac.count, 32)
    }

    func testAesCbcAndCtrRoundTrip() throws {
        let key = Data("0123456789abcdef".utf8)
        let iv = Data("abcdef0123456789".utf8)
        let plain = Data("Mune 無然 · 大音希声".utf8)

        let cbcEnc = try HostCrypto.cipher(algorithm: "aes", mode: "cbc", encrypt: true, data: plain, key: key, iv: iv, padding: true)
        let cbcDec = try HostCrypto.cipher(algorithm: "aes", mode: "cbc", encrypt: false, data: cbcEnc, key: key, iv: iv, padding: true)
        XCTAssertEqual(cbcDec, plain)

        let ctrEnc = try HostCrypto.cipher(algorithm: "aes", mode: "ctr", encrypt: true, data: plain, key: key, iv: iv, padding: false)
        let ctrDec = try HostCrypto.cipher(algorithm: "aes", mode: "ctr", encrypt: false, data: ctrEnc, key: key, iv: iv, padding: false)
        XCTAssertEqual(ctrDec, plain)
    }

    func testAesGcmRoundTrip() throws {
        let key = Data("0123456789abcdef".utf8)
        let iv = Data("123456789012".utf8)
        let plain = Data("GCM payload".utf8)
        let aad = Data("header".utf8)
        let sealed = try HostCrypto.cipher(algorithm: "aes", mode: "gcm", encrypt: true, data: plain, key: key, iv: iv, aad: aad)
        let opened = try HostCrypto.cipher(algorithm: "aes", mode: "gcm", encrypt: false, data: sealed, key: key, iv: iv, aad: aad)
        XCTAssertEqual(opened, plain)
    }

    func testZlibAllFormatsRoundTrip() throws {
        let plain = Data(repeating: 0x41, count: 1024) + Data("Mune zlib check".utf8)
        for fmt in ["zlib", "gzip", "raw"] {
            let compressed = try HostCrypto.deflate(plain, format: fmt)
            let inflated = try HostCrypto.inflate(compressed, format: fmt)
            XCTAssertEqual(inflated, plain, "format=\(fmt) 往返失败")
        }
    }

    func testAudioContainerSniff() {
        XCTAssertEqual(AudioContainer.sniff(Data("fLaC0000".utf8)), "flac")
        XCTAssertEqual(AudioContainer.sniff(Data("OggS0000".utf8)), "ogg")
        XCTAssertEqual(AudioContainer.sniff(Data([0x52, 0x49, 0x46, 0x46, 0, 0, 0, 0, 0x57, 0x41, 0x56, 0x45])), "wav")
        XCTAssertEqual(AudioContainer.sniff(Data([0, 0, 0, 24, 0x66, 0x74, 0x79, 0x70])), "m4a")
        XCTAssertEqual(AudioContainer.sniff(Data([0xFF, 0xFB, 0x90, 0x64])), "mp3")
    }

    func testMiniZipReaderAndPluginUnpack() throws {
        let manifest = """
        {
          "id": "demo.mune",
          "name": { "zh-Hans": "示例插件" },
          "version": "1.2.3",
          "main": "main.js",
          "hosts": ["api.example.com"],
          "sources": [{ "id": "demo", "name": "演示源", "requires": [] }]
        }
        """
        let zip = MiniZipReader.makeStoredZip([
            "plugin.json": Data(manifest.utf8),
            "main.js": Data("console.log('ok');".utf8),
            "locales/zh-Hans.json": Data("{\"hello\":\"你好\"}".utf8)
        ])
        let unpacked = try PluginManifestValidator.unpackCodaPlugin(zip)
        XCTAssertEqual(unpacked.manifest.id, "demo.mune")
        XCTAssertEqual(unpacked.manifest.name, "示例插件")
        XCTAssertEqual(unpacked.scriptSource, "console.log('ok');")
        XCTAssertTrue(PluginManifestValidator.manifestAllowsHost(unpacked.manifest, host: "api.example.com"))
        XCTAssertFalse(PluginManifestValidator.manifestAllowsHost(unpacked.manifest, host: "evil.com"))
    }

    func testKrcAndLrcxDecryption() throws {
        let plain = "[0,1000]<0,500,0>你<500,500,0>好"
        let compressed = try HostCrypto.deflate(Data(plain.utf8), format: "zlib")
        let krcKey: [UInt8] = [0x40, 0x47, 0x61, 0x77, 0x5E, 0x32, 0x74, 0x47, 0x51, 0x36, 0x31, 0x2D, 0xCE, 0xD2, 0x6E, 0x69]
        var payload = Data([0x6B, 0x72, 0x63, 0x31])
        for (i, b) in compressed.enumerated() {
            payload.append(b ^ krcKey[i % krcKey.count])
        }
        let decoded = LyricDecryption.decryptKrc(HostCrypto.encodeBase64(payload))
        XCTAssertEqual(decoded, plain)

        let lrcx = "[kuwo:13]\n[00:01.00]<200,0>你<600,200>好"
        let parsed = LyricDecryption.parseLrcx(lrcx)
        XCTAssertTrue(parsed.lrc.contains("你好"))
    }
}
