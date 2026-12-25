import Foundation

struct LxScriptMetadata: Sendable {
    var name: String = ""
    var description: String = ""
    var version: String = ""
    var author: String = ""
    var homepage: String = ""
}

struct LxSourceDecl: Sendable {
    var platform: String
    var name: String
    var qualities: [String]
}

final class LxRuntime: SandboxBridge, @unchecked Sendable {
    let id: String
    let metadata: LxScriptMetadata
    private let code: String
    private let sandboxHost: JSCSandboxHost
    private let netProvider: NativeNetProvider

    private let lock = NSLock()
    private var sources: [String: LxSourceDecl] = [:]
    private var pendingCalls: [Int: CheckedContinuation<String, Error>] = [:]
    private var initContinuation: CheckedContinuation<Void, Error>?
    private var nextCallId = 1
    private var sandbox: JsSandbox?
    private(set) var isReady = false

    init(
        id: String,
        code: String,
        sandboxHost: JSCSandboxHost = .shared,
        netProvider: NativeNetProvider = .shared
    ) {
        self.id = id
        self.code = code
        self.metadata = Self.parseMetadata(code)
        self.sandboxHost = sandboxHost
        self.netProvider = netProvider
    }

    func getPlatforms() -> [LxSourceDecl] {
        lock.lock()
        defer { lock.unlock() }
        return Array(sources.values)
    }

    func supportsPlatform(_ platform: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return sources[platform] != nil
    }

    func platformsSummary() -> String {
        let plats = getPlatforms().sorted { $0.platform < $1.platform }
        guard !plats.isEmpty else { return "" }
        return plats.map { p in
            let name = PlatformBrandHelper.displayName(for: p.platform)
            if let best = p.qualities.last, !best.isEmpty {
                return "\(name)(\(best))"
            }
            return name
        }.joined(separator: " · ")
    }

    func initialize(timeoutSec: TimeInterval = 10) async throws {
        if isReady { return }
        let sb = sandboxHost.createLxSandbox(prefix: "lx-\(id)")
        self.sandbox = sb

        let infoJson = PluginRuntime.toJsonString([
            "name": metadata.name,
            "description": metadata.description,
            "version": metadata.version,
            "author": metadata.author,
            "homepage": metadata.homepage,
            "rawScript": code
        ])

        try await sb.initialize(bridge: self, setupJson: infoJson)

        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            lock.lock()
            initContinuation = cont
            lock.unlock()

            Task {
                do {
                    try await sb.evaluate(script: self.code)
                } catch {
                    self.finishInit(throwing: error)
                }
            }

            DispatchQueue.global().asyncAfter(deadline: .now() + timeoutSec) { [weak self] in
                self?.finishInit(throwing: HostCryptoError.cryptoFailure("洛雪音源初始化超时"))
            }
        }
    }

    private func finishInit(throwing error: Error? = nil) {
        lock.lock()
        let cont = initContinuation
        initContinuation = nil
        lock.unlock()
        guard let cont = cont else { return }
        if let error = error {
            cont.resume(throwing: error)
        } else {
            cont.resume()
        }
    }

    func getMusicUrl(
        lxPlatform: String,
        quality: String,
        songId: String,
        title: String,
        artist: String,
        albumName: String = "",
        timeoutSec: TimeInterval = 15
    ) async throws -> String {
        guard isReady, let sb = sandbox else {
            throw HostCryptoError.cryptoFailure("洛雪音源未就绪")
        }
        let callId = allocateCallId()
        var musicInfo: [String: Any] = [
            "songmid": songId,
            "name": title,
            "singer": artist
        ]
        if !albumName.isEmpty { musicInfo["albumName"] = albumName }
        let payloadJson = PluginRuntime.toJsonString([
            "source": lxPlatform,
            "action": "musicUrl",
            "info": [
                "type": quality,
                "musicInfo": musicInfo
            ]
        ])

        return try await withCheckedThrowingContinuation { (cont: CheckedContinuation<String, Error>) in
            lock.lock()
            pendingCalls[callId] = cont
            lock.unlock()

            sb.invoke(callId: callId, sourceId: "", capability: "", member: "", argsJson: payloadJson)

            DispatchQueue.global().asyncAfter(deadline: .now() + timeoutSec) { [weak self] in
                guard let self = self else { return }
                self.lock.lock()
                let timedOut = self.pendingCalls.removeValue(forKey: callId)
                self.lock.unlock()
                timedOut?.resume(throwing: HostCryptoError.cryptoFailure("洛雪音源取链超时"))
            }
        }
    }

    func dispose() {
        isReady = false
        finishInit(throwing: HostCryptoError.cryptoFailure("洛雪音源已停用"))
        lock.lock()
        let pending = pendingCalls.values
        pendingCalls.removeAll()
        sources.removeAll()
        lock.unlock()
        for cont in pending {
            cont.resume(throwing: HostCryptoError.cryptoFailure("洛雪音源已停用"))
        }
        sandbox?.dispose()
        sandbox = nil
    }

    // MARK: - SandboxBridge

    func onSync(name: String, argsJson: String) -> String {
        let args = (try? JSONSerialization.jsonObject(with: Data(argsJson.utf8)) as? [Any]) ?? []
        do {
            let value: Any?
            switch name {
            case "timer":
                let timerId = (args.first as? NSNumber)?.intValue ?? 0
                let delayMs = max(0, (args.count > 1 ? (args[1] as? NSNumber)?.doubleValue : 0) ?? 0)
                DispatchQueue.global().asyncAfter(deadline: .now() + delayMs / 1000.0) { [weak self] in
                    self?.sandbox?.fireTimer(timerId: timerId)
                }
                value = nil
            case "lx.md5":
                let s = args.first as? String ?? ""
                value = HostCrypto.encodeHex(try HostCrypto.hash(algorithm: "md5", data: Data(s.utf8)))
            case "lx.aesEncrypt":
                let data = HostCrypto.decodeBase64(args.first as? String ?? "")
                let key = HostCrypto.decodeBase64(args.count > 1 ? (args[1] as? String ?? "") : "")
                let ivStr = args.count > 2 ? (args[2] as? String ?? "") : ""
                let iv = ivStr.isEmpty ? Data() : HostCrypto.decodeBase64(ivStr)
                let rawMode = (args.count > 3 ? (args[3] as? String ?? "aes-128-cbc") : "aes-128-cbc").lowercased()
                let mode = rawMode.contains("ecb") ? "ecb" : (rawMode.contains("ctr") ? "ctr" : "cbc")
                let padding = mode != "ctr" && !rawMode.contains("nopadding")
                value = HostCrypto.encodeBase64(try HostCrypto.cipher(algorithm: "aes", mode: mode, encrypt: true, data: data, key: key, iv: iv, padding: padding))
            case "lx.rsaEncrypt":
                let data = HostCrypto.decodeBase64(args.first as? String ?? "")
                let pubKey = args.count > 1 ? (args[1] as? String ?? "") : ""
                value = HostCrypto.encodeBase64(try HostCrypto.rsaEncrypt(data: data, publicKeyPem: pubKey, padding: "none"))
            default:
                throw HostCryptoError.invalidInput("不支持的 LX 同步调用：\(name)")
            }
            return PluginRuntime.toJsonString(["ok": true, "value": value ?? NSNull()])
        } catch {
            return PluginRuntime.toJsonString(["ok": false, "error": ["message": error.localizedDescription]])
        }
    }

    func onAsync(name: String, callId: Int, argsJson: String) {
        let args = (try? JSONSerialization.jsonObject(with: Data(argsJson.utf8)) as? [Any]) ?? []
        let payload = args.first as? [String: Any] ?? [:]

        if name == "lx.inited" {
            var next: [String: LxSourceDecl] = [:]
            if let srcMap = payload["sources"] as? [String: Any] {
                for (k, rawS) in srcMap {
                    guard let s = rawS as? [String: Any] else { continue }
                    let qs = (s["qualitys"] as? [String]) ?? []
                    next[k] = LxSourceDecl(platform: k, name: s["name"] as? String ?? k, qualities: qs)
                }
            }
            lock.lock()
            sources = next
            lock.unlock()
            isReady = true
            finishInit()
            return
        }

        if name == "lx.request" {
            let reqId = payload["id"] as? String ?? ""
            let url = payload["url"] as? String ?? ""
            let method = payload["method"] as? String ?? "GET"
            var headers: [String: String] = [:]
            if let h = payload["headers"] as? [String: Any] {
                for (k, v) in h { headers[k] = String(describing: v) }
            }
            if !headers.keys.contains(where: { $0.lowercased() == "user-agent" }) {
                headers["User-Agent"] = defaultBrowserUserAgent
            }
            var bodyText: String?
            if let rawStr = payload["body"] as? String {
                bodyText = rawStr
            } else if let rawObj = payload["body"] as? [String: Any] {
                bodyText = PluginRuntime.toJsonString(rawObj)
                if !headers.keys.contains(where: { $0.lowercased() == "content-type" }) {
                    headers["Content-Type"] = "application/json"
                }
            }
            if let form = payload["form"] as? [String: Any] {
                let pairs = form.map { k, v in
                    let ek = k.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? k
                    let ev = String(describing: v).addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
                    return "\(ek)=\(ev)"
                }
                bodyText = pairs.joined(separator: "&")
                if !headers.keys.contains(where: { $0.lowercased() == "content-type" }) {
                    headers["Content-Type"] = "application/x-www-form-urlencoded"
                }
            }
            let binary = payload["binary"] as? Bool ?? false
            let rawTimeout = (payload["timeout"] as? NSNumber)?.int64Value ?? 0
            let timeoutMs: Int64 = rawTimeout > 0 ? max(3_000, min(rawTimeout, 30_000)) : 15_000
            let req = NetRequest(url: url, method: method, headers: headers, bodyText: bodyText, timeoutMs: timeoutMs)

            Task { [weak self] in
                guard let self = self else { return }
                do {
                    let res = try await self.netProvider.fetch(req)
                    var respObj: [String: Any] = [
                        "statusCode": res.status,
                        "statusMessage": res.statusText,
                        "headers": res.headers
                    ]
                    if binary {
                        let b64 = res.bodyBase64.isEmpty ? HostCrypto.encodeBase64(Data((res.bodyText ?? "").utf8)) : res.bodyBase64
                        respObj["bodyBase64"] = b64
                    } else {
                        let text = res.bodyText ?? String(decoding: HostCrypto.decodeBase64(res.bodyBase64), as: UTF8.self)
                        respObj["body"] = text
                    }
                    self.sandbox?.settleAsync(callId: 0, ok: true, valueJson: PluginRuntime.toJsonString(["id": reqId, "response": respObj]))
                } catch {
                    self.sandbox?.settleAsync(callId: 0, ok: false, valueJson: PluginRuntime.toJsonString(["id": reqId, "error": error.localizedDescription]))
                }
            }
        }
    }

    func onSettle(callId: Int, ok: Bool, payloadJson: String) {
        lock.lock()
        let cont = pendingCalls.removeValue(forKey: callId)
        lock.unlock()
        guard let cont = cont else { return }
        let obj = (try? JSONSerialization.jsonObject(with: Data(payloadJson.utf8)) as? [String: Any])
        if ok {
            let url = obj?["url"] as? String ?? ""
            if !url.isEmpty {
                cont.resume(returning: url)
            } else {
                cont.resume(throwing: HostCryptoError.cryptoFailure("洛雪音源未返回有效 URL"))
            }
        } else {
            cont.resume(throwing: HostCryptoError.cryptoFailure(obj?["message"] as? String ?? "洛雪音源调用失败"))
        }
    }

    private func allocateCallId() -> Int {
        lock.lock()
        defer { lock.unlock() }
        let id = nextCallId
        nextCallId += 1
        return id
    }

    static func parseMetadata(_ code: String) -> LxScriptMetadata {
        let head = String(code.prefix(4096))
        let block: String
        if let r = try? NSRegularExpression(pattern: "/\\*[\\s\\S]*?\\*/"),
           let m = r.firstMatch(in: head, range: NSRange(head.startIndex..., in: head)),
           let range = Range(m.range, in: head) {
            block = String(head[range])
        } else {
            block = String(code.prefix(2048))
        }
        var meta = LxScriptMetadata()
        let tagRegex = try? NSRegularExpression(pattern: "@([a-zA-Z]+)\\s+(.+)$")
        for raw in block.split(whereSeparator: \.isNewline) {
            let line = String(raw)
            let ns = line as NSString
            guard let m = tagRegex?.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) else { continue }
            let key = ns.substring(with: m.range(at: 1)).lowercased()
            let val = ns.substring(with: m.range(at: 2))
                .replacingOccurrences(of: "*/", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            switch key {
            case "name": if meta.name.isEmpty { meta.name = val }
            case "description": if meta.description.isEmpty { meta.description = val }
            case "version": if meta.version.isEmpty { meta.version = val }
            case "author": if meta.author.isEmpty { meta.author = val }
            case "homepage": if meta.homepage.isEmpty { meta.homepage = val }
            default: break
            }
        }
        return meta
    }
}
