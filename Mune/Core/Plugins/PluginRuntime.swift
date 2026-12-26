import Foundation

struct RegisteredSourceInfo: Sendable {
    let id: String
    let capabilities: [String: Set<String>]
    let valuesJsonMap: [String: String]
}

final class PluginRuntime: SandboxBridge, @unchecked Sendable {
    let manifest: PluginManifest
    private let scriptSource: String
    private let localesJson: String
    private let sandboxHost: JSCSandboxHost
    private let netProvider: NativeNetProvider
    private let onLog: (String, String, String) -> Void
    private let onToast: (String) -> Void
    private let onOpenWebSession: (WebSessionRequest) -> Void

    let cookieJar: CookieJar
    private let storageKey: String
    private let secretKey: String
    private let defaults: UserDefaults

    private let lock = NSLock()
    private var registeredSources: [String: RegisteredSourceInfo] = [:]
    private var pendingCalls: [Int: CheckedContinuation<String, Error>] = [:]
    private var nextCallId = 1
    private var sandbox: JsSandbox?
    private(set) var isActive = false

    init(
        manifest: PluginManifest,
        scriptSource: String,
        localesJson: String = "{}",
        sandboxHost: JSCSandboxHost = .shared,
        netProvider: NativeNetProvider = .shared,
        defaults: UserDefaults = .standard,
        onLog: @escaping (_ pluginId: String, _ level: String, _ message: String) -> Void = { _, _, _ in },
        onToast: @escaping (String) -> Void = { _ in },
        onOpenWebSession: @escaping (WebSessionRequest) -> Void = { req in req.onDone([], req.url, true) }
    ) {
        self.manifest = manifest
        self.scriptSource = scriptSource
        self.localesJson = localesJson
        self.sandboxHost = sandboxHost
        self.netProvider = netProvider
        self.defaults = defaults
        self.cookieJar = CookieJar(storageKey: "mune_plugin_cookies_\(manifest.id)", defaults: defaults)
        self.storageKey = "mune_plugin_storage_\(manifest.id)"
        self.secretKey = "mune_plugin_secrets_\(manifest.id)"
        self.onLog = onLog
        self.onToast = onToast
        self.onOpenWebSession = onOpenWebSession
    }

    func getRegisteredSource(_ sourceId: String) -> RegisteredSourceInfo? {
        lock.lock()
        defer { lock.unlock() }
        return registeredSources[sourceId]
    }

    func listSourceIds() -> [String] {
        lock.lock()
        defer { lock.unlock() }
        return Array(registeredSources.keys)
    }

    func activate(timeoutSec: TimeInterval = 15) async throws {
        if isActive { return }
        let sb = sandboxHost.createPluginSandbox(prefix: "pl-\(manifest.id)")
        self.sandbox = sb

        var sourcesDict: [String: Any] = [:]
        for s in manifest.sources {
            sourcesDict[s.id] = ["requires": s.requires]
        }
        let localesObj = (try? JSONSerialization.jsonObject(with: Data(localesJson.utf8))) ?? [:]
        let setupDict: [String: Any] = [
            "hostVersion": "0.1.7",
            "pluginID": manifest.id,
            "pluginVersion": manifest.version,
            "language": "zh-Hans",
            "locales": localesObj,
            "sources": sourcesDict,
            "device": [
                "platform": "ios",
                "osVersion": "17.0",
                "appVersion": "0.1.0",
                "language": "zh-Hans",
                "deviceId": "ios-\(String(abs(manifest.id.hashValue), radix: 16))"
            ]
        ]
        let setupJson = Self.toJsonString(setupDict)

        try await sb.initialize(bridge: self, setupJson: setupJson)
        try await sb.evaluate(script: scriptSource)

        isActive = true
        do {
            _ = try await invokeWithTimeout(sourceId: "", capability: "", member: "__coda_activate__", argsJson: "[]", timeoutSec: timeoutSec)
        } catch {
            isActive = false
            onLog(manifest.id, "error", "激活失败：\(error.localizedDescription)")
            throw error
        }
    }

    func invokeMember(
        sourceId: String,
        capability: String,
        member: String,
        args: [Any],
        timeoutSec: TimeInterval = 20
    ) async throws -> String {
        guard isActive, sandbox != nil else {
            throw HostCryptoError.cryptoFailure("插件未激活：\(manifest.id)")
        }
        let argsJson = Self.toJsonString(args)
        return try await invokeWithTimeout(sourceId: sourceId, capability: capability, member: member, argsJson: argsJson, timeoutSec: timeoutSec)
    }

    private func invokeWithTimeout(sourceId: String, capability: String, member: String, argsJson: String, timeoutSec: TimeInterval) async throws -> String {
        let callId = allocateCallId()
        guard let sb = sandbox else {
            throw HostCryptoError.cryptoFailure("沙箱未就绪")
        }
        return try await withCheckedThrowingContinuation { (cont: CheckedContinuation<String, Error>) in
            lock.lock()
            pendingCalls[callId] = cont
            lock.unlock()

            sb.invoke(callId: callId, sourceId: sourceId, capability: capability, member: member, argsJson: argsJson)

            DispatchQueue.global().asyncAfter(deadline: .now() + timeoutSec) { [weak self] in
                guard let self = self else { return }
                self.lock.lock()
                let timedOut = self.pendingCalls.removeValue(forKey: callId)
                self.lock.unlock()
                timedOut?.resume(throwing: HostCryptoError.cryptoFailure("插件调用超时：\(member)"))
            }
        }
    }

    func dispose() {
        isActive = false
        sandbox?.deactivate()
        sandbox?.dispose()
        sandbox = nil
        lock.lock()
        registeredSources.removeAll()
        let pending = pendingCalls.values
        pendingCalls.removeAll()
        lock.unlock()
        for cont in pending {
            cont.resume(throwing: HostCryptoError.cryptoFailure("插件已卸载"))
        }
    }

    // MARK: - SandboxBridge

    func onSync(name: String, argsJson: String) -> String {
        let args = (try? JSONSerialization.jsonObject(with: Data(argsJson.utf8)) as? [Any]) ?? []
        do {
            let value = try dispatchSync(name: name, args: args)
            let obj: [String: Any] = ["ok": true, "value": value ?? NSNull()]
            return Self.toJsonString(obj)
        } catch {
            let obj: [String: Any] = [
                "ok": false,
                "error": ["code": "script", "message": error.localizedDescription]
            ]
            return Self.toJsonString(obj)
        }
    }

    func onAsync(name: String, callId: Int, argsJson: String) {
        let args = (try? JSONSerialization.jsonObject(with: Data(argsJson.utf8)) as? [Any]) ?? []
        switch name {
        case "net.fetch":
            handleNetFetch(callId: callId, args: args)
        case "ui.webSession", "ui.openPage":
            handleWebSession(callId: callId, args: args)
        default:
            let err = Self.toJsonString(["code": "unsupported", "message": "暂不支持：\(name)"])
            sandbox?.settleAsync(callId: callId, ok: false, valueJson: err)
        }
    }

    func onSettle(callId: Int, ok: Bool, payloadJson: String) {
        lock.lock()
        let cont = pendingCalls.removeValue(forKey: callId)
        lock.unlock()
        guard let cont = cont else { return }
        if ok {
            cont.resume(returning: payloadJson)
        } else {
            var msg = payloadJson
            if let data = payloadJson.data(using: .utf8),
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let m = obj["message"] as? String, !m.isEmpty {
                msg = m
            }
            cont.resume(throwing: HostCryptoError.cryptoFailure(msg))
        }
    }

    // MARK: - Sync Dispatch

    private func packBytes(_ data: Data) -> [String: Any] {
        ["__codaBytes": HostCrypto.encodeBase64(data)]
    }

    private func unpackBytes(_ raw: Any?) -> Data {
        guard let raw = raw else { return Data() }
        if let s = raw as? String { return Data(s.utf8) }
        if let dict = raw as? [String: Any] {
            if let b64 = dict["__codaBytes"] as? String { return HostCrypto.decodeBase64(b64) }
            if let b64 = dict["base64"] as? String { return HostCrypto.decodeBase64(b64) }
            if let hex = dict["hex"] as? String { return HostCrypto.decodeHex(hex) }
        }
        if let arr = raw as? [NSNumber] {
            return Data(arr.map { UInt8(truncatingIfNeeded: $0.intValue) })
        }
        return Data()
    }

    private func dispatchSync(name: String, args: [Any]) throws -> Any? {
        switch name {
        case "log":
            let level = args.first as? String ?? "info"
            let msg = args.count > 1 ? String(describing: args[1]) : ""
            onLog(manifest.id, level, msg)
            return nil

        case "timer":
            let timerId = (args.first as? NSNumber)?.intValue ?? 0
            let delayMs = max(0, (args.count > 1 ? (args[1] as? NSNumber)?.doubleValue : 0) ?? 0)
            DispatchQueue.global().asyncAfter(deadline: .now() + delayMs / 1000.0) { [weak self] in
                guard let self = self, self.isActive else { return }
                self.sandbox?.fireTimer(timerId: timerId)
            }
            return nil

        case "sources.register":
            guard let sourceId = args.first as? String,
                  args.count > 1,
                  let desc = args[1] as? [String: Any] else {
                throw HostCryptoError.invalidInput("无效音源描述")
            }
            let capsObj = desc["capabilities"] as? [String: Any] ?? [:]
            var capsMap: [String: Set<String>] = [:]
            var valuesMap: [String: String] = [:]
            for (capKey, rawInfo) in capsObj {
                guard let info = rawInfo as? [String: Any] else { continue }
                let members = (info["members"] as? [String]) ?? []
                capsMap[capKey] = Set(members)
                if let vals = info["values"] {
                    valuesMap[capKey] = Self.toJsonString(vals)
                }
            }
            lock.lock()
            registeredSources[sourceId] = RegisteredSourceInfo(id: sourceId, capabilities: capsMap, valuesJsonMap: valuesMap)
            lock.unlock()
            return nil

        case "utf8.encode":
            return packBytes(Data((args.first as? String ?? "").utf8))
        case "latin1.encode":
            let s = args.first as? String ?? ""
            return packBytes(s.data(using: .isoLatin1) ?? Data(s.utf8))
        case "text.decode":
            let bytes = unpackBytes(args.first)
            let label = (args.count > 1 ? args[1] as? String : nil) ?? "utf-8"
            return HostCrypto.decodeText(bytes, charset: label)
        case "base64.encode":
            let urlSafe = (args.count > 1 ? args[1] as? Bool : nil) ?? false
            return HostCrypto.encodeBase64(unpackBytes(args.first), urlSafe: urlSafe)
        case "base64.decode":
            return packBytes(HostCrypto.decodeBase64(args.first as? String ?? ""))
        case "atob":
            let data = HostCrypto.decodeBase64(args.first as? String ?? "")
            return String(data: data, encoding: .isoLatin1) ?? ""
        case "btoa":
            let s = args.first as? String ?? ""
            return HostCrypto.encodeBase64(s.data(using: .isoLatin1) ?? Data(s.utf8))
        case "hex.encode":
            return HostCrypto.encodeHex(unpackBytes(args.first))
        case "hex.decode":
            return packBytes(HostCrypto.decodeHex(args.first as? String ?? ""))
        case "zlib.inflate":
            let fmt = (args.count > 1 ? args[1] as? String : nil) ?? "zlib"
            return packBytes(try HostCrypto.inflate(unpackBytes(args.first), format: fmt))
        case "zlib.deflate":
            let fmt = (args.count > 1 ? args[1] as? String : nil) ?? "zlib"
            return packBytes(try HostCrypto.deflate(unpackBytes(args.first), format: fmt))
        case "bytes.concat":
            let parts = args.first as? [Any] ?? []
            var merged = Data()
            for p in parts { merged.append(unpackBytes(p)) }
            return packBytes(merged)
        case "hash":
            let alg = args.first as? String ?? "sha256"
            let data = args.count > 1 ? unpackBytes(args[1]) : Data()
            return packBytes(try HostCrypto.hash(algorithm: alg, data: data))
        case "hmac":
            let alg = args.first as? String ?? "sha256"
            let key = args.count > 1 ? unpackBytes(args[1]) : Data()
            let data = args.count > 2 ? unpackBytes(args[2]) : Data()
            return packBytes(try HostCrypto.hmac(algorithm: alg, key: key, data: data))
        case "cipher":
            guard let spec = args.first as? [String: Any] else {
                throw HostCryptoError.invalidInput("无效加解密参数")
            }
            let out = try HostCrypto.cipher(
                algorithm: spec["algorithm"] as? String ?? "aes",
                mode: spec["mode"] as? String ?? "cbc",
                encrypt: spec["encrypt"] as? Bool ?? true,
                data: unpackBytes(spec["data"]),
                key: unpackBytes(spec["key"]),
                iv: unpackBytes(spec["iv"]),
                padding: spec["padding"] as? Bool ?? true,
                aad: unpackBytes(spec["aad"]),
                tag: unpackBytes(spec["tag"])
            )
            return packBytes(out)
        case "rsa":
            let data = unpackBytes(args.first)
            let pem = args.count > 1 ? (args[1] as? String ?? "") : ""
            let pad = args.count > 2 ? (args[2] as? String ?? "pkcs1") : "pkcs1"
            return packBytes(try HostCrypto.rsaEncrypt(data: data, publicKeyPem: pem, padding: pad))
        case "random":
            let count = (args.first as? NSNumber)?.intValue ?? 0
            return packBytes(HostCrypto.randomBytes(count))
        case "uuid":
            return HostCrypto.uuid()
        case "decrypt.schemes":
            return ["audio": ["qmc", "qishui"], "lyrics": ["qrc", "krc", "lrcx"]]
        case "decrypt.lyrics":
            let scheme = args.first as? String ?? ""
            let payload = args.count > 1 ? (args[1] as? String ?? "") : ""
            return try ContentDecryption.decryptLyrics(scheme: scheme, payload: payload)
        case "decrypt.lrcxFactors":
            return LyricDecryption.extractLrcxFactors(args.first as? String ?? "")
        case "decrypt.lrcxTiming":
            let a = (args.first as? NSNumber)?.intValue ?? 0
            let b = (args.count > 1 ? (args[1] as? NSNumber)?.intValue : 0) ?? 0
            let f = (args.count > 2 ? (args[2] as? NSNumber)?.intValue : 11) ?? 11
            guard let t = LyricDecryption.decodeLrcxWordTiming(a: a, b: b, factors: f) else { return nil }
            return ["start": t.start, "duration": t.duration]
        case "cookies.list":
            let domain = (args.first as? String)?.trimmingCharacters(in: .whitespaces)
            return cookieJar.list(domain: (domain?.isEmpty == true) ? nil : domain).map {
                ["name": $0.name, "value": $0.value, "domain": $0.domain, "path": $0.path]
            }
        case "cookies.set":
            if let obj = args.first as? [String: Any], let cName = obj["name"] as? String {
                let exp = (obj["expires"] as? NSNumber)?.int64Value
                cookieJar.set(CookieEntry(
                    name: cName,
                    value: obj["value"] as? String ?? "",
                    domain: obj["domain"] as? String ?? "",
                    path: obj["path"] as? String ?? "/",
                    expires: exp
                ))
            }
            return nil
        case "cookies.remove":
            let cName = (args.first as? String).flatMap { $0.isEmpty ? nil : $0 }
            let dom = args.count > 1 ? (args[1] as? String).flatMap { $0.isEmpty ? nil : $0 } : nil
            cookieJar.remove(name: cName, domain: dom)
            return nil
        case "storage.get":
            let key = args.first as? String ?? ""
            let map = loadDict(forKey: storageKey)
            guard let raw = map[key] else { return nil }
            if let data = "{\"v\":\(raw)}".data(using: .utf8),
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                return obj["v"]
            }
            return raw
        case "storage.set":
            let key = args.first as? String ?? ""
            var map = loadDict(forKey: storageKey)
            if args.count < 2 || args[1] is NSNull {
                map.removeValue(forKey: key)
            } else if let s = args[1] as? String {
                map[key] = s
            } else {
                map[key] = Self.toJsonString(args[1])
            }
            saveDict(map, forKey: storageKey)
            return nil
        case "storage.keys":
            return Array(loadDict(forKey: storageKey).keys)
        case "secrets.get":
            let key = args.first as? String ?? ""
            return loadDict(forKey: secretKey)[key]
        case "secrets.set":
            let key = args.first as? String ?? ""
            var map = loadDict(forKey: secretKey)
            if args.count < 2 || args[1] is NSNull {
                map.removeValue(forKey: key)
            } else {
                map[key] = String(describing: args[1])
            }
            saveDict(map, forKey: secretKey)
            return nil
        case "ui.toast":
            let msg = args.first as? String ?? ""
            onToast(msg)
            return nil
        default:
            throw HostCryptoError.invalidInput("未知的同步宿主方法：\(name)")
        }
    }

    // MARK: - Async Dispatch

    static func parseWebSessionOptions(_ opts: [String: Any], defaultTitle: String) -> (
        title: String,
        url: String,
        cookieDomains: [String],
        finishCookies: [String],
        finishUrlPrefixes: [String],
        finishButton: String?,
        initialCookies: [[String: String]],
        userAgent: String?
    ) {
        let url = opts["url"] as? String ?? ""
        let title = (opts["title"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? defaultTitle
        let domains = readStringOrListStatic(opts, keys: ["cookieDomains"])
        var finishCookies = readStringOrListStatic(opts, keys: ["finishCookies", "targetCookies"])
        var finishPrefixes = readStringOrListStatic(opts, keys: ["finishUrlPrefixes", "finishUrlPrefix", "closeOnUrlContains"])
        var finishButton = (opts["finishButton"] as? String).flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }

        if let finish = opts["finish"] as? [String: Any] {
            finishCookies.append(contentsOf: readStringOrListStatic(finish, keys: ["cookie", "cookies"]))
            finishPrefixes.append(contentsOf: readStringOrListStatic(finish, keys: ["urlPrefix", "urlPrefixes"]))
            if finishButton == nil, let btn = finish["button"] as? String {
                let trimmed = btn.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { finishButton = trimmed }
            }
        }
        finishCookies = Array(NSOrderedSet(array: finishCookies)) as? [String] ?? finishCookies
        finishPrefixes = Array(NSOrderedSet(array: finishPrefixes)) as? [String] ?? finishPrefixes

        var initialCookies: [[String: String]] = []
        if let rawCookies = opts["cookies"] as? [[String: Any]] {
            for item in rawCookies {
                var strMap: [String: String] = [:]
                for (k, v) in item { strMap[k] = String(describing: v) }
                if !strMap.isEmpty { initialCookies.append(strMap) }
            }
        }
        let ua = (opts["userAgent"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        return (title, url, domains, finishCookies, finishPrefixes, finishButton, initialCookies, ua)
    }

    private func handleWebSession(callId: Int, args: [Any]) {
        let opts = args.first as? [String: Any] ?? [:]
        let parsed = Self.parseWebSessionOptions(opts, defaultTitle: manifest.name)

        onOpenWebSession(WebSessionRequest(
            title: parsed.title,
            url: parsed.url,
            cookieDomains: parsed.cookieDomains,
            finishCookies: parsed.finishCookies,
            finishUrlPrefixes: parsed.finishUrlPrefixes,
            finishButton: parsed.finishButton,
            initialCookies: parsed.initialCookies,
            userAgent: parsed.userAgent
        ) { [weak self] cookies, finalUrl, cancelled in
            guard let self = self else { return }
            if cancelled {
                self.sandbox?.settleAsync(
                    callId: callId,
                    ok: false,
                    valueJson: Self.toJsonString(["code": "cancelled", "message": "用户已取消"])
                )
            } else {
                let arr = cookies.map { ["name": $0.name, "value": $0.value, "domain": $0.domain] }
                self.sandbox?.settleAsync(
                    callId: callId,
                    ok: true,
                    valueJson: Self.toJsonString(["url": finalUrl, "cookies": arr])
                )
            }
        })
    }

    private func handleNetFetch(callId: Int, args: [Any]) {
        guard let opts = args.first as? [String: Any] else {
            sandbox?.settleAsync(callId: callId, ok: false, valueJson: Self.toJsonString(["code": "network", "message": "无效请求"]))
            return
        }
        let url = opts["url"] as? String ?? ""
        guard let host = PluginManifestValidator.extractUrlHost(url),
              PluginManifestValidator.manifestAllowsHost(manifest, host: host) else {
            sandbox?.settleAsync(
                callId: callId,
                ok: false,
                valueJson: Self.toJsonString(["code": "host-denied", "message": "域名未授权：\(url)"])
            )
            return
        }
        var headers: [String: String] = [:]
        if let rawHeaders = opts["headers"] as? [String: Any] {
            for (k, v) in rawHeaders { headers[k] = String(describing: v) }
        }
        if let ua = opts["userAgent"] as? String, !ua.isEmpty {
            headers["User-Agent"] = ua
        }
        let useCookies = opts["cookies"] as? Bool ?? true
        if useCookies && !headers.keys.contains(where: { $0.lowercased() == "cookie" }) {
            let cHeader = cookieJar.buildCookieHeader(url: url)
            if !cHeader.isEmpty { headers["Cookie"] = cHeader }
        }

        var bodyText: String?
        var bodyBase64: String?
        if args.count > 1 && !(args[1] is NSNull) {
            if let s = args[1] as? String {
                bodyText = s
            } else {
                bodyBase64 = HostCrypto.encodeBase64(unpackBytes(args[1]))
            }
        }
        let rawTimeout = (opts["timeout"] as? NSNumber)?.int64Value ?? 0
        let timeoutMs: Int64 = rawTimeout > 0 ? max(3_000, min(rawTimeout, 60_000)) : 20_000
        let followRedirect = (opts["redirect"] as? String ?? "follow") == "follow"

        let req = NetRequest(
            url: url,
            method: opts["method"] as? String ?? "GET",
            headers: headers,
            bodyText: bodyText,
            bodyBase64: bodyBase64,
            timeoutMs: timeoutMs,
            followRedirect: followRedirect
        )

        Task { [weak self] in
            guard let self = self else { return }
            do {
                let res = try await self.netProvider.fetch(req)
                if useCookies && !res.setCookies.isEmpty {
                    self.cookieJar.applySetCookieHeaders(url: res.url.isEmpty ? url : res.url, headers: res.setCookies)
                }
                var resDict: [String: Any] = [
                    "url": res.url,
                    "status": res.status,
                    "statusText": res.statusText,
                    "headers": res.headers,
                    "setCookies": res.setCookies,
                    "bodyBase64": res.bodyBase64
                ]
                if let text = res.bodyText {
                    resDict["bodyText"] = text
                }
                self.sandbox?.settleAsync(callId: callId, ok: true, valueJson: Self.toJsonString(resDict))
            } catch {
                self.sandbox?.settleAsync(
                    callId: callId,
                    ok: false,
                    valueJson: Self.toJsonString(["code": "network", "message": error.localizedDescription])
                )
            }
        }
    }

    // MARK: - Helpers

    private func readStringOrList(_ opts: [String: Any], keys: [String]) -> [String] {
        Self.readStringOrListStatic(opts, keys: keys)
    }

    static func readStringOrListStatic(_ opts: [String: Any], keys: [String]) -> [String] {
        var out: [String] = []
        for k in keys {
            if let s = opts[k] as? String, !s.isEmpty { out.append(s) }
            else if let arr = opts[k] as? [String] { out.append(contentsOf: arr.filter { !$0.isEmpty }) }
        }
        return Array(NSOrderedSet(array: out)) as? [String] ?? out
    }

    private func allocateCallId() -> Int {
        lock.lock()
        defer { lock.unlock() }
        let id = nextCallId
        nextCallId += 1
        return id
    }

    private func loadDict(forKey key: String) -> [String: String] {
        (defaults.dictionary(forKey: key) as? [String: String]) ?? [:]
    }

    private func saveDict(_ dict: [String: String], forKey key: String) {
        defaults.set(dict, forKey: key)
    }

    static func toJsonString(_ obj: Any) -> String {
        guard JSONSerialization.isValidJSONObject(obj),
              let data = try? JSONSerialization.data(withJSONObject: obj),
              let str = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return str
    }
}
