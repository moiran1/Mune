import Foundation
import Observation

@Observable
final class PluginManager {
    private let prefs: AppPreferences
    private let sandboxHost: JSCSandboxHost
    private let netProvider: NativeNetProvider
    private let onLog: (String, String, String) -> Void
    private let onToast: (String) -> Void
    private let onOpenWebSession: (WebSessionRequest) -> Void

    private(set) var installedPlugins: [InstalledPluginRecord] = []
    private(set) var installedLxScripts: [LxScriptRecord] = []
    private(set) var pluginStatuses: [String: PluginRuntimeStatus] = [:]
    private(set) var lxStatuses: [String: PluginRuntimeStatus] = [:]
    private(set) var activePlatforms: [ScriptPlatform] = []
    private(set) var revision: Int = 0

    private var pluginRuntimes: [String: PluginRuntime] = [:]
    private var lxRuntimes: [String: LxRuntime] = [:]

    private let pluginsDir: URL
    private let lxDir: URL

    init(
        prefs: AppPreferences,
        sandboxHost: JSCSandboxHost = .shared,
        netProvider: NativeNetProvider = .shared,
        onLog: @escaping (String, String, String) -> Void,
        onToast: @escaping (String) -> Void,
        onOpenWebSession: @escaping (WebSessionRequest) -> Void
    ) {
        self.prefs = prefs
        self.sandboxHost = sandboxHost
        self.netProvider = netProvider
        self.onLog = onLog
        self.onToast = onToast
        self.onOpenWebSession = onOpenWebSession

        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        self.pluginsDir = appSupport.appendingPathComponent("Mune/plugins", isDirectory: true)
        self.lxDir = appSupport.appendingPathComponent("Mune/lx", isDirectory: true)
        try? FileManager.default.createDirectory(at: pluginsDir, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: lxDir, withIntermediateDirectories: true)

        self.installedPlugins = prefs.loadPlugins()
        self.installedLxScripts = prefs.loadLxScripts()
    }

    var activePluginCount: Int { pluginRuntimes.values.filter(\.isActive).count }
    var activeLxCount: Int { lxRuntimes.values.filter(\.isReady).count }

    func platform(for sourceId: String) -> ScriptPlatform? {
        activePlatforms.first { $0.sourceId == sourceId }
    }

    func activeLxRuntimes() -> [LxRuntime] {
        lxRuntimes.values.filter(\.isReady)
    }

    func restoreAllAsync(accounts: [AccountRecord]) async {
        // 先启动所有已启用插件与洛雪音源
        await withTaskGroup(of: Void.self) { group in
            for record in installedPlugins {
                if !record.enabled {
                    updatePluginStatus(record.manifest.id, RuntimeState.disabled, "已停用")
                    continue
                }
                group.addTask { [weak self] in
                    await self?.startPlugin(record, accounts: accounts)
                }
            }
            for lx in installedLxScripts {
                if !lx.enabled {
                    updateLxStatus(lx.id, RuntimeState.disabled, "已停用")
                    continue
                }
                group.addTask { [weak self] in
                    await self?.startLx(lx)
                }
            }
        }
        rebuildPlatforms()
    }

    func retryPlugin(_ pluginId: String, accounts: [AccountRecord]) async {
        guard let record = installedPlugins.first(where: { $0.manifest.id == pluginId }) else { return }
        await startPlugin(record, accounts: accounts)
        rebuildPlatforms()
    }

    func retryLx(_ lxId: String) async {
        guard let record = installedLxScripts.first(where: { $0.id == lxId }) else { return }
        await startLx(record)
        rebuildPlatforms()
    }

    func setPluginEnabled(_ pluginId: String, enabled: Bool, accounts: [AccountRecord]) async {
        guard let idx = installedPlugins.firstIndex(where: { $0.manifest.id == pluginId }) else { return }
        installedPlugins[idx].enabled = enabled
        prefs.savePlugins(installedPlugins)
        if enabled {
            await startPlugin(installedPlugins[idx], accounts: accounts)
        } else {
            pluginRuntimes.removeValue(forKey: pluginId)?.dispose()
            updatePluginStatus(pluginId, .disabled, "已停用")
        }
        rebuildPlatforms()
    }

    func setLxEnabled(_ lxId: String, enabled: Bool) async {
        guard let idx = installedLxScripts.firstIndex(where: { $0.id == lxId }) else { return }
        installedLxScripts[idx].enabled = enabled
        prefs.saveLxScripts(installedLxScripts)
        if enabled {
            await startLx(installedLxScripts[idx])
        } else {
            lxRuntimes.removeValue(forKey: lxId)?.dispose()
            updateLxStatus(lxId, .disabled, "已停用")
        }
        rebuildPlatforms()
    }

    func removePlugin(_ pluginId: String) {
        pluginRuntimes.removeValue(forKey: pluginId)?.dispose()
        if let idx = installedPlugins.firstIndex(where: { $0.manifest.id == pluginId }) {
            let rec = installedPlugins.remove(at: idx)
            try? FileManager.default.removeItem(atPath: rec.scriptPath)
            prefs.savePlugins(installedPlugins)
        }
        pluginStatuses.removeValue(forKey: pluginId)
        rebuildPlatforms()
    }

    func removeLx(_ lxId: String) {
        lxRuntimes.removeValue(forKey: lxId)?.dispose()
        if let idx = installedLxScripts.firstIndex(where: { $0.id == lxId }) {
            let rec = installedLxScripts.remove(at: idx)
            try? FileManager.default.removeItem(atPath: rec.scriptPath)
            prefs.saveLxScripts(installedLxScripts)
        }
        lxStatuses.removeValue(forKey: lxId)
        rebuildPlatforms()
    }

    func installPluginZipData(_ data: Data, sourceUrl: String = "", accounts: [AccountRecord] = []) async throws -> InstalledPluginRecord {
        let unpacked = try PluginManifestValidator.unpackCodaPlugin(data)
        let dir = pluginsDir.appendingPathComponent(unpacked.manifest.id, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let scriptFile = dir.appendingPathComponent("main.js")
        let localesFile = dir.appendingPathComponent("locales.json")
        try Data(unpacked.scriptSource.utf8).write(to: scriptFile, options: .atomic)
        try Data(unpacked.localesJson.utf8).write(to: localesFile, options: .atomic)

        let record = InstalledPluginRecord(
            manifest: unpacked.manifest,
            scriptPath: scriptFile.path,
            enabled: true,
            approved: true,
            sourceUrl: sourceUrl,
            installedAt: Int64(Date().timeIntervalSince1970 * 1000)
        )
        installedPlugins.removeAll { $0.manifest.id == record.manifest.id }
        installedPlugins.append(record)
        prefs.savePlugins(installedPlugins)

        await startPlugin(record, accounts: accounts)
        rebuildPlatforms()
        return record
    }

    func installLxScriptSource(_ code: String, fallbackName: String = "自定义音源", sourceUrl: String = "") async throws -> LxScriptRecord {
        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > 20 else {
            throw HostCryptoError.invalidInput("洛雪音源脚本内容过短或为空")
        }
        let meta = LxRuntime.parseMetadata(trimmed)
        let name = meta.name.isEmpty ? fallbackName : meta.name
        let id = "lx_\(HostCrypto.encodeHex(try HostCrypto.hash(algorithm: "md5", data: Data((name + sourceUrl).utf8))).prefix(10))"
        let scriptFile = lxDir.appendingPathComponent("\(id).js")
        try Data(trimmed.utf8).write(to: scriptFile, options: .atomic)

        let record = LxScriptRecord(
            id: id,
            name: name,
            version: meta.version,
            author: meta.author,
            description: meta.description,
            scriptPath: scriptFile.path,
            enabled: true,
            sourceUrl: sourceUrl,
            installedAt: Int64(Date().timeIntervalSince1970 * 1000)
        )
        installedLxScripts.removeAll { $0.id == record.id }
        installedLxScripts.append(record)
        prefs.saveLxScripts(installedLxScripts)

        await startLx(record)
        rebuildPlatforms()
        return record
    }

    func importFromUrl(_ rawUrl: String, accounts: [AccountRecord]) async throws -> String {
        let urlStr = rawUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        let (data, _) = try await netProvider.downloadData(url: urlStr)
        // 检查是否为 ZIP (.codaplugin)
        if data.count >= 4 && data[0] == 0x50 && data[1] == 0x4B {
            let rec = try await installPluginZipData(data, sourceUrl: urlStr, accounts: accounts)
            return "已安装插件：\(rec.manifest.name) v\(rec.manifest.version)"
        }
        let text = String(decoding: data, as: UTF8.self)
        // 检查是否为插件源索引 JSON
        let indexItems = PluginManifestValidator.parsePluginIndex(text)
        if !indexItems.isEmpty {
            var count = 0
            for item in indexItems {
                if let (pkgData, _) = try? await netProvider.downloadData(url: item.url),
                   pkgData.count >= 4 && pkgData[0] == 0x50 && pkgData[1] == 0x4B {
                    if (try? await installPluginZipData(pkgData, sourceUrl: item.url, accounts: accounts)) != nil {
                        count += 1
                    }
                }
            }
            if count > 0 { return "已从索引源安装 \(count) 个插件" }
        }
        // 否则按洛雪音源脚本导入
        let rec = try await installLxScriptSource(text, fallbackName: (URL(string: urlStr)?.lastPathComponent ?? "网络音源"), sourceUrl: urlStr)
        return "已导入洛雪音源：\(rec.name)"
    }

    func markLxResolveResult(_ lxId: String, ok: Bool, detail: String = "") {
        var st = lxStatuses[lxId] ?? PluginRuntimeStatus()
        st.lastResolveOk = ok
        if !detail.isEmpty { st.message = detail }
        st.updatedAt = Int64(Date().timeIntervalSince1970 * 1000)
        lxStatuses[lxId] = st
    }

    // MARK: - Internal

    private func startPlugin(_ record: InstalledPluginRecord, accounts: [AccountRecord]) async {
        let pid = record.manifest.id
        pluginRuntimes.removeValue(forKey: pid)?.dispose()
        updatePluginStatus(pid, .loading, "正在激活…")

        guard let script = try? String(contentsOfFile: record.scriptPath, encoding: .utf8) else {
            updatePluginStatus(pid, .error, "找不到插件主脚本文件")
            return
        }
        let localesPath = (record.scriptPath as NSString).deletingLastPathComponent + "/locales.json"
        let localesJson = (try? String(contentsOfFile: localesPath, encoding: .utf8)) ?? "{}"

        let rt = PluginRuntime(
            manifest: record.manifest,
            scriptSource: script,
            localesJson: localesJson,
            sandboxHost: sandboxHost,
            netProvider: netProvider,
            onLog: onLog,
            onToast: onToast,
            onOpenWebSession: onOpenWebSession
        )
        do {
            try await rt.activate(timeoutSec: 15)
            pluginRuntimes[pid] = rt
            let ids = rt.listSourceIds()
            updatePluginStatus(pid, .active, "运行中 · \(ids.count) 个平台", sourceCount: ids.count)

            // 后台异步恢复账号会话，不阻塞首页上屏
            for sid in ids {
                if let acc = accounts.first(where: { $0.provider == sid }),
                   !acc.credentialsJson.isEmpty,
                   let data = acc.credentialsJson.data(using: .utf8),
                   let creds = try? JSONSerialization.jsonObject(with: data) as? [String: String] {
                    let plat = ScriptPlatform(sourceId: sid, displayName: PlatformBrandHelper.displayName(for: sid), runtime: rt)
                    Task { await plat.restoreSession(credentials: creds) }
                }
            }
        } catch {
            rt.dispose()
            updatePluginStatus(pid, .error, error.localizedDescription)
        }
    }

    private func startLx(_ record: LxScriptRecord) async {
        lxRuntimes.removeValue(forKey: record.id)?.dispose()
        updateLxStatus(record.id, .loading, "正在初始化…")

        guard let code = try? String(contentsOfFile: record.scriptPath, encoding: .utf8) else {
            updateLxStatus(record.id, .error, "找不到音源脚本文件")
            return
        }
        let rt = LxRuntime(id: record.id, code: code, sandboxHost: sandboxHost, netProvider: netProvider)
        do {
            try await rt.initialize(timeoutSec: 10)
            lxRuntimes[record.id] = rt
            let summary = rt.platformsSummary()
            updateLxStatus(
                record.id,
                .active,
                summary.isEmpty ? "已就绪" : "已就绪",
                sourceCount: rt.getPlatforms().count,
                platformsSummary: summary
            )
        } catch {
            rt.dispose()
            updateLxStatus(record.id, .error, error.localizedDescription)
        }
    }

    private func rebuildPlatforms() {
        var list: [ScriptPlatform] = []
        for (_, rt) in pluginRuntimes where rt.isActive {
            for sid in rt.listSourceIds() {
                let decl = rt.manifest.sources.first { $0.id == sid }
                let label = (decl?.name.isEmpty == false) ? decl!.name : PlatformBrandHelper.displayName(for: sid)
                list.append(ScriptPlatform(sourceId: sid, displayName: label, runtime: rt))
            }
        }
        let order = prefs.priorityOrder
        list.sort { a, b in
            let ia = order.firstIndex(of: a.sourceId) ?? Int.max
            let ib = order.firstIndex(of: b.sourceId) ?? Int.max
            if ia != ib { return ia < ib }
            return a.sourceId < b.sourceId
        }
        activePlatforms = list
        revision += 1
    }

    private func updatePluginStatus(_ id: String, _ state: RuntimeState, _ msg: String, sourceCount: Int = 0) {
        pluginStatuses[id] = PluginRuntimeStatus(
            state: state,
            message: msg,
            updatedAt: Int64(Date().timeIntervalSince1970 * 1000),
            sourceCount: sourceCount
        )
    }

    private func updateLxStatus(_ id: String, _ state: RuntimeState, _ msg: String, sourceCount: Int = 0, platformsSummary: String = "") {
        lxStatuses[id] = PluginRuntimeStatus(
            state: state,
            message: msg,
            updatedAt: Int64(Date().timeIntervalSince1970 * 1000),
            sourceCount: sourceCount,
            platformsSummary: platformsSummary
        )
    }
}
