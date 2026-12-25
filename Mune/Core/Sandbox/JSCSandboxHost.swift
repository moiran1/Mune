import Foundation
import JavaScriptCore

protocol SandboxBridge: AnyObject {
    func onSync(name: String, argsJson: String) -> String
    func onAsync(name: String, callId: Int, argsJson: String)
    func onSettle(callId: Int, ok: Bool, payloadJson: String)
}

protocol JsSandbox: AnyObject {
    func initialize(bridge: SandboxBridge, setupJson: String) async throws
    func evaluate(script: String) async throws
    func invoke(callId: Int, sourceId: String, capability: String, member: String, argsJson: String)
    func settleAsync(callId: Int, ok: Bool, valueJson: String)
    func fireTimer(timerId: Int)
    func deactivate()
    func dispose()
}

/// 原生 JavaScriptCore 多槽隔离沙箱：
/// 每个槽位拥有独立的 JSVirtualMachine + JSContext + 串行 DispatchQueue，
/// 原生支持同步 syncJson，避免 WKWebView 内存开销与跨进程异步限制。
final class JSCSandbox: JsSandbox, @unchecked Sendable {
    private let slotId: String
    private let queue: DispatchQueue
    private let polyfillScript: String
    private let preloadScript: String
    private let onConsoleLog: (String, String) -> Void

    private var vm: JSVirtualMachine?
    private var context: JSContext?
    private weak var bridge: SandboxBridge?
    private var disposed = false

    init(
        slotId: String,
        polyfillScript: String,
        preloadScript: String,
        onConsoleLog: @escaping (String, String) -> Void
    ) {
        self.slotId = slotId
        self.queue = DispatchQueue(label: "com.moiran.mune.jsc.\(slotId)", qos: .userInitiated)
        self.polyfillScript = polyfillScript
        self.preloadScript = preloadScript
        self.onConsoleLog = onConsoleLog
    }

    func initialize(bridge: SandboxBridge, setupJson: String) async throws {
        self.bridge = bridge
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            queue.async { [weak self] in
                guard let self = self, !self.disposed else {
                    cont.resume(throwing: HostCryptoError.cryptoFailure("沙箱已销毁"))
                    return
                }
                let vm = JSVirtualMachine()
                guard let ctx = JSContext(virtualMachine: vm) else {
                    cont.resume(throwing: HostCryptoError.cryptoFailure("创建 JSContext 失败"))
                    return
                }
                self.vm = vm
                self.context = ctx

                ctx.exceptionHandler = { [weak self] _, exception in
                    guard let self = self else { return }
                    let msg = exception?.toString() ?? "未知 JS 异常"
                    self.onConsoleLog("error", "[\(self.slotId)] \(msg)")
                }

                // 挂载随机字节与日志原生函数
                let randomBlock: @convention(block) (Int) -> String = { count in
                    HostCrypto.encodeBase64(HostCrypto.randomBytes(count))
                }
                ctx.setObject(randomBlock, forKeyedSubscript: "__mune_random_bytes__" as NSString)

                let consoleBlock: @convention(block) (String, String) -> Void = { [weak self] level, msg in
                    self?.onConsoleLog(level, msg)
                }
                ctx.setObject(consoleBlock, forKeyedSubscript: "__mune_console__" as NSString)

                // 挂载 __coda_native__ 协议桥（使用 weak 避免强引用环）
                let syncBlock: @convention(block) (String, String) -> String = { [weak self] name, argsJson in
                    guard let b = self?.bridge else {
                        return "{\"ok\":false,\"error\":{\"message\":\"bridge disposed\"}}"
                    }
                    return b.onSync(name: name, argsJson: argsJson)
                }
                let asyncBlock: @convention(block) (String, Int, String) -> Void = { [weak self] name, callId, argsJson in
                    self?.bridge?.onAsync(name: name, callId: callId, argsJson: argsJson)
                }
                let settleBlock: @convention(block) (Int, Bool, String) -> Void = { [weak self] callId, ok, payloadJson in
                    self?.bridge?.onSettle(callId: callId, ok: ok, payloadJson: payloadJson)
                }

                let nativeDict: [String: Any] = [
                    "syncJson": syncBlock,
                    "asyncJson": asyncBlock,
                    "settleJson": settleBlock
                ]
                ctx.setObject(nativeDict, forKeyedSubscript: "__coda_native__" as NSString)
                ctx.setObject(setupJson, forKeyedSubscript: "__coda_setup_json__" as NSString)

                if !self.polyfillScript.isEmpty {
                    ctx.evaluateScript(self.polyfillScript, withSourceURL: URL(string: "mune://sandbox/jsc_polyfills.js"))
                }
                ctx.exception = nil
                if !self.preloadScript.isEmpty {
                    ctx.evaluateScript(self.preloadScript, withSourceURL: URL(string: "mune://sandbox/preload.js"))
                    if let ex = ctx.exception {
                        let msg = ex.toString() ?? "preload 执行异常"
                        ctx.exception = nil
                        cont.resume(throwing: HostCryptoError.cryptoFailure("预加载脚本失败：\(msg)"))
                        return
                    }
                }
                cont.resume()
            }
        }
    }

    func evaluate(script: String) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            queue.async { [weak self] in
                guard let self = self, !self.disposed, let ctx = self.context else {
                    cont.resume(throwing: HostCryptoError.cryptoFailure("沙箱未初始化或已销毁"))
                    return
                }
                ctx.exception = nil
                ctx.evaluateScript(script, withSourceURL: URL(string: "mune://sandbox/\(self.slotId).js"))
                if let ex = ctx.exception {
                    let msg = ex.toString() ?? "脚本执行异常"
                    ctx.exception = nil
                    cont.resume(throwing: HostCryptoError.cryptoFailure(msg))
                    return
                }
                cont.resume()
            }
        }
    }

    func invoke(callId: Int, sourceId: String, capability: String, member: String, argsJson: String) {
        queue.async { [weak self] in
            guard let self = self, !self.disposed, let ctx = self.context else { return }
            if member == "__coda_activate__" {
                if let fn = ctx.objectForKeyedSubscript("__coda_activate__"), !fn.isUndefined {
                    fn.call(withArguments: [callId])
                } else {
                    self.bridge?.onSettle(
                        callId: callId,
                        ok: false,
                        payloadJson: "{\"code\":\"script\",\"message\":\"preload 未初始化 __coda_activate__\"}"
                    )
                }
            } else {
                if let fn = ctx.objectForKeyedSubscript("__coda_invoke__"), !fn.isUndefined {
                    fn.call(withArguments: [callId, sourceId, capability, member, argsJson])
                } else {
                    self.bridge?.onSettle(
                        callId: callId,
                        ok: false,
                        payloadJson: "{\"code\":\"script\",\"message\":\"preload 未初始化 __coda_invoke__\"}"
                    )
                }
            }
        }
    }

    func settleAsync(callId: Int, ok: Bool, valueJson: String) {
        queue.async { [weak self] in
            guard let self = self, !self.disposed, let ctx = self.context else { return }
            if let fn = ctx.objectForKeyedSubscript("__coda_settle__"), !fn.isUndefined {
                fn.call(withArguments: [callId, ok, valueJson])
            }
        }
    }

    func fireTimer(timerId: Int) {
        queue.async { [weak self] in
            guard let self = self, !self.disposed, let ctx = self.context else { return }
            if let fn = ctx.objectForKeyedSubscript("__coda_timer__"), !fn.isUndefined {
                fn.call(withArguments: [timerId])
            }
        }
    }

    func deactivate() {
        queue.async { [weak self] in
            guard let self = self, !self.disposed, let ctx = self.context else { return }
            if let fn = ctx.objectForKeyedSubscript("__coda_deactivate__"), !fn.isUndefined {
                fn.call(withArguments: [])
            }
        }
    }

    func dispose() {
        queue.async { [weak self] in
            guard let self = self else { return }
            self.disposed = true
            self.bridge = nil
            self.context?.exceptionHandler = nil
            self.context = nil
            self.vm = nil
        }
    }
}

final class JSCSandboxHost: @unchecked Sendable {
    static let shared = JSCSandboxHost()

    private let bundle: Bundle
    private var counter = 0
    private let lock = NSLock()
    var onDiagnosticLog: ((String, String) -> Void)?

    lazy var polyfillScript: String = loadResource("jsc_polyfills", ext: "js")
    lazy var pluginPreloadScript: String = loadResource("plugin_preload", ext: "js")
    lazy var lxPreloadScript: String = loadResource("lx_preload", ext: "js")

    init(bundle: Bundle = .main) {
        self.bundle = bundle
    }

    private func loadResource(_ name: String, ext: String) -> String {
        if let url = bundle.url(forResource: name, withExtension: ext) ??
            bundle.url(forResource: name, withExtension: ext, subdirectory: "Sandbox") {
            return (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        }
        return ""
    }

    func createPluginSandbox(prefix: String) -> JsSandbox {
        let id = nextId(prefix)
        return JSCSandbox(
            slotId: id,
            polyfillScript: polyfillScript,
            preloadScript: pluginPreloadScript
        ) { [weak self] level, msg in
            self?.onDiagnosticLog?(level, msg)
        }
    }

    func createLxSandbox(prefix: String) -> JsSandbox {
        let id = nextId(prefix)
        return JSCSandbox(
            slotId: id,
            polyfillScript: polyfillScript,
            preloadScript: lxPreloadScript
        ) { [weak self] level, msg in
            self?.onDiagnosticLog?(level, msg)
        }
    }

    private func nextId(_ prefix: String) -> String {
        lock.lock()
        defer { lock.unlock() }
        counter += 1
        return "\(prefix)-\(counter)"
    }
}
