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
    /// 排除「仅用于匹配」后的前端浏览平台（供首页 / 推荐 / 搜索使用）
    private(set) var browsingPlatforms: [ScriptPlatform] = []
    private(set) var matchOnlySourceIds = Set<String>()
    private(set) var pluginSources: [String] = []
    private(set) var availableUpdates: [PluginUpdateInfo] = []
    private(set) var checkingUpdates: Bool = false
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
        self.pluginSources = prefs.pluginSources
        self.matchOnlySourceIds = Set(prefs.matchOnlySourceIds)
    }

    func isSourceMatchOnly(_ sourceId: String) -> Bool {
        matchOnlySourceIds.contains(sourceId)
    }

    @MainActor
    func setSourceMatchOnly(_ sourceId: String, matchOnly: Bool) {
        if matchOnly {
            matchOnlySourceIds.insert(sourceId)
        } else {
            matchOnlySourceIds.remove(sourceId)
        }
        prefs.matchOnlySourceIds = Array(matchOnlySourceIds).sorted()
        rebuildPlatforms()
    }

    var activePluginCount: Int { pluginRuntimes.values.filter(\.isActive).count }
    var activeLxCount: Int { lxRuntimes.values.filter(\.isReady).count }

    func platform(for sourceId: String) -> ScriptPlatform? {
        activePlatforms.first { $0.sourceId == sourceId }
    }

    func activeLxRuntimes() -> [LxRuntime] {
        lxRuntimes.values.filter(\.isReady)
    }

    func applyPriorityOrder() {
        rebuildPlatforms()
    }

    // MARK: - Plugin Sources & Selective Install

    @MainActor
    func addPluginSource(_ rawUrl: String) {
        let trimmed = rawUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !pluginSources.contains(trimmed) else { return }
        pluginSources.append(trimmed)
        prefs.pluginSources = pluginSources
    }

    @MainActor
    func removePluginSource(_ url: String) {
        pluginSources.removeAll { $0 == url }
        prefs.pluginSources = pluginSources
    }

    func fetchPluginIndex(from rawUrl: String) async throws -> [PluginSourceIndexItem] {
        let urlStr = PluginManifestValidator.resolveUrl(rawUrl)
        let asset = try await netProvider.downloadPluginAsset(url: urlStr, timeoutSec: 25)
        let text = Self.stripBom(String(decoding: asset.data, as: UTF8.self))
        let items = PluginManifestValidator.parsePluginIndex(text, baseUrl: asset.finalUrl)
        guard !items.isEmpty else {
            let preview = String(text.prefix(100)).replacingOccurrences(of: "\n", with: " ")
            onLog("plugin", "error", "插件源目录解析为空 [HTTP \(asset.statusCode), \(asset.contentType)] \(asset.finalUrl) 预览：\(preview)")
            throw HostCryptoError.invalidInput("未解析到有效插件目录（HTTP \(asset.statusCode)，\(asset.contentType.isEmpty ? "未知类型" : asset.contentType)）")
        }
        onLog("plugin", "info", "已拉取插件源目录（\(items.count) 项）：\(asset.finalUrl)")
        await MainActor.run {
            self.addPluginSource(urlStr)
        }
        return items
    }

    func installPluginFromUrl(_ rawUrl: String, sourceUrl: String = "", accounts: [AccountRecord] = []) async throws -> InstalledPluginRecord {
        let urlStr = PluginManifestValidator.resolveUrl(rawUrl, relativeTo: sourceUrl.isEmpty ? nil : sourceUrl)
        let asset = try await netProvider.downloadPluginAsset(url: urlStr, timeoutSec: 45)
        guard PluginManifestValidator.looksLikeZipArchive(asset.data) else {
            let preview = String(decoding: asset.data.prefix(100), as: UTF8.self)
                .replacingOccurrences(of: "\r", with: "")
                .replacingOccurrences(of: "\n", with: " ")
            let detail = "HTTP \(asset.statusCode) · \(asset.contentType.isEmpty ? "未知类型" : asset.contentType) · \(asset.data.count) B"
            onLog("plugin", "error", "插件包非有效 ZIP [\(detail)] \(asset.finalUrl) 预览：\(preview)")
            throw HostCryptoError.invalidInput("下载内容不是有效的 .codaplugin ZIP 包（\(detail)），请查看诊断日志")
        }
        return try await installPluginZipData(asset.data, sourceUrl: sourceUrl.isEmpty ? urlStr : sourceUrl, accounts: accounts)
    }

    // MARK: - Auto Update Check

    @discardableResult
    func checkForUpdates() async -> [PluginUpdateInfo] {
        let sources = await MainActor.run { self.pluginSources }
        let installed = await MainActor.run { self.installedPlugins }
        guard !sources.isEmpty, !installed.isEmpty else {
            await MainActor.run { self.availableUpdates = [] }
            return []
        }
        await MainActor.run { self.checkingUpdates = true }
        var catalog: [String: [PluginSourceIndexItem]] = [:]
        await withTaskGroup(of: (String, [PluginSourceIndexItem]?).self) { group in
            for src in sources {
                group.addTask { [weak self] in
                    guard let self = self else { return (src, nil) }
                    do {
                        let asset = try await self.netProvider.downloadPluginAsset(url: src, timeoutSec: 20)
                        let text = Self.stripBom(String(decoding: asset.data, as: UTF8.self))
                        return (src, PluginManifestValidator.parsePluginIndex(text, baseUrl: asset.finalUrl))
                    } catch {
                        return (src, nil)
                    }
                }
            }
            for await (src, list) in group {
                if let list = list, !list.isEmpty {
                    catalog[src] = list
                }
            }
        }
        let updates = PluginUpdateChecker.computePluginUpdates(installed: installed, catalogBySource: catalog)
        await MainActor.run {
            self.availableUpdates = updates
            self.checkingUpdates = false
        }
        return updates
    }

    func updatePlugin(_ info: PluginUpdateInfo, accounts: [AccountRecord]) async throws {
        _ = try await installPluginFromUrl(info.downloadUrl, sourceUrl: info.sourceUrl, accounts: accounts)
        await MainActor.run {
            self.availableUpdates.removeAll { $0.pluginId == info.pluginId }
        }
    }

    func updateAllPlugins(accounts: [AccountRecord]) async -> (succeeded: Int, failed: Int) {
        let snapshot = await MainActor.run { self.availableUpdates }
        var ok = 0
        var fail = 0
        for info in snapshot {
            do {
                try await updatePlugin(info, accounts: accounts)
                ok += 1
            } catch {
                fail += 1
                onLog("plugins", "error", "更新 \(info.pluginName) 失败：\(error.localizedDescription)")
            }
        }
        return (ok, fail)
    }

    // MARK: - Restore / Retry / Lifecycle

    func restoreAllAsync(accounts: [AccountRecord]) async {
        let plugins = await MainActor.run { self.installedPlugins }
        let lxs = await MainActor.run { self.installedLxScripts }
        await withTaskGroup(of: Void.self) { group in
            for record in plugins {
                if !record.enabled {
                    await updatePluginStatus(record.manifest.id, .disabled, "已停用")
                    continue
                }
                group.addTask { [weak self] in
                    await self?.startPlugin(record, accounts: accounts)
                }
            }
            for lx in lxs {
                if !lx.enabled {
                    await updateLxStatus(lx.id, .disabled, "已停用")
                    continue
                }
                group.addTask { [weak self] in
                    await self?.startLx(lx)
                }
            }
        }
        await MainActor.run { self.rebuildPlatforms() }
    }

    func retryPlugin(_ pluginId: String, accounts: [AccountRecord]) async {
        guard let record = await MainActor.run(body: { self.installedPlugins.first(where: { $0.manifest.id == pluginId }) }) else { return }
        await startPlugin(record, accounts: accounts)
        await MainActor.run { self.rebuildPlatforms() }
    }

    func retryLx(_ lxId: String) async {
        guard let record = await MainActor.run(body: { self.installedLxScripts.first(where: { $0.id == lxId }) }) else { return }
        await startLx(record)
        await MainActor.run { self.rebuildPlatforms() }
    }

    func setPluginEnabled(_ pluginId: String, enabled: Bool, accounts: [AccountRecord]) async {
        let target: InstalledPluginRecord? = await MainActor.run {
            guard let idx = self.installedPlugins.firstIndex(where: { $0.manifest.id == pluginId }) else { return nil }
            self.installedPlugins[idx].enabled = enabled
            self.prefs.savePlugins(self.installedPlugins)
            return self.installedPlugins[idx]
        }
        guard let rec = target else { return }
        if enabled {
            await startPlugin(rec, accounts: accounts)
        } else {
            pluginRuntimes.removeValue(forKey: pluginId)?.dispose()
            await updatePluginStatus(pluginId, .disabled, "已停用")
        }
        await MainActor.run { self.rebuildPlatforms() }
    }

    func setLxEnabled(_ lxId: String, enabled: Bool) async {
        let target: LxScriptRecord? = await MainActor.run {
            guard let idx = self.installedLxScripts.firstIndex(where: { $0.id == lxId }) else { return nil }
            self.installedLxScripts[idx].enabled = enabled
            self.prefs.saveLxScripts(self.installedLxScripts)
            return self.installedLxScripts[idx]
        }
        guard let rec = target else { return }
        if enabled {
            await startLx(rec)
        } else {
            lxRuntimes.removeValue(forKey: lxId)?.dispose()
            await updateLxStatus(lxId, .disabled, "已停用")
        }
        await MainActor.run { self.rebuildPlatforms() }
    }

    @MainActor
    func removePlugin(_ pluginId: String) {
        pluginRuntimes.removeValue(forKey: pluginId)?.dispose()
        if let idx = installedPlugins.firstIndex(where: { $0.manifest.id == pluginId }) {
            let rec = installedPlugins.remove(at: idx)
            try? FileManager.default.removeItem(atPath: rec.scriptPath)
            prefs.savePlugins(installedPlugins)
        }
        pluginStatuses.removeValue(forKey: pluginId)
        availableUpdates.removeAll { $0.pluginId == pluginId }
        rebuildPlatforms()
    }

    @MainActor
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

    // MARK: - Install

    func installPluginZipData(_ data: Data, sourceUrl: String = "", accounts: [AccountRecord] = []) async throws -> InstalledPluginRecord {
        let unpacked = try PluginManifestValidator.unpackCodaPlugin(data)
        guard PluginManifestValidator.isValidPluginId(unpacked.manifest.id) else {
            throw HostCryptoError.invalidInput("插件 id 不合法：\(unpacked.manifest.id)")
        }
        let dir = pluginsDir.appendingPathComponent(unpacked.manifest.id, isDirectory: true).standardizedFileURL
        let basePrefix = pluginsDir.standardizedFileURL.path + "/"
        guard dir.path.hasPrefix(basePrefix) else {
            throw HostCryptoError.invalidInput("插件目录越界：\(unpacked.manifest.id)")
        }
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
        await MainActor.run {
            self.installedPlugins.removeAll { $0.manifest.id == record.manifest.id }
            self.installedPlugins.append(record)
            self.prefs.savePlugins(self.installedPlugins)
        }
        await startPlugin(record, accounts: accounts)
        await MainActor.run { self.rebuildPlatforms() }
        return record
    }

    func installLxScriptSource(_ code: String, fallbackName: String = "自定义音源", sourceUrl: String = "") async throws -> LxScriptRecord {
        let trimmed = Self.stripBom(code).trimmingCharacters(in: .whitespacesAndNewlines)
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
        await MainActor.run {
            self.installedLxScripts.removeAll { $0.id == record.id }
            self.installedLxScripts.append(record)
            self.prefs.saveLxScripts(self.installedLxScripts)
        }
        await startLx(record)
        await MainActor.run { self.rebuildPlatforms() }
        return record
    }

    /// 识别 URL 类型：ZIP 直接安装、索引源仅订阅并拉取列表（不强行全装）、脚本按洛雪安装。
    func importFromUrl(_ rawUrl: String, accounts: [AccountRecord]) async throws -> (message: String, fetchedIndex: [PluginSourceIndexItem]?) {
        let urlStr = PluginManifestValidator.resolveUrl(rawUrl)
        let asset = try await netProvider.downloadPluginAsset(url: urlStr, timeoutSec: 35)
        if PluginManifestValidator.looksLikeZipArchive(asset.data) {
            let rec = try await installPluginZipData(asset.data, sourceUrl: urlStr, accounts: accounts)
            return ("已安装插件：\(rec.manifest.name) v\(rec.manifest.version)", nil)
        }
        let text = Self.stripBom(String(decoding: asset.data, as: UTF8.self))
        let indexItems = PluginManifestValidator.parsePluginIndex(text, baseUrl: asset.finalUrl)
        if !indexItems.isEmpty {
            await MainActor.run { self.addPluginSource(urlStr) }
            return ("已拉取插件源目录（共 \(indexItems.count) 个），请自行选择安装", indexItems)
        }
        let rec = try await installLxScriptSource(text, fallbackName: (URL(string: urlStr)?.lastPathComponent ?? "网络音源"), sourceUrl: urlStr)
        return ("已导入洛雪音源：\(rec.name)", nil)
    }

    func markLxResolveResult(_ lxId: String, ok: Bool, detail: String = "") {
        DispatchQueue.main.async {
            var st = self.lxStatuses[lxId] ?? PluginRuntimeStatus()
            st.lastResolveOk = ok
            if !detail.isEmpty { st.message = detail }
            st.updatedAt = Int64(Date().timeIntervalSince1970 * 1000)
            self.lxStatuses[lxId] = st
        }
    }

    static func stripBom(_ text: String) -> String {
        if text.hasPrefix("\u{FEFF}") {
            return String(text.dropFirst())
        }
        return text
    }

    // MARK: - Internal

    private func startPlugin(_ record: InstalledPluginRecord, accounts: [AccountRecord]) async {
        let pid = record.manifest.id
        pluginRuntimes.removeValue(forKey: pid)?.dispose()
        await updatePluginStatus(pid, .loading, "正在激活…")

        guard let script = try? String(contentsOfFile: record.scriptPath, encoding: .utf8) else {
            await updatePluginStatus(pid, .error, "找不到插件主脚本文件")
            return
        }
        let localesPath = (record.scriptPath as NSString).deletingLastPathComponent + "/locales.json"
        let localesJson = (try? String(contentsOfFile: localesPath, encoding: .utf8)) ?? "{}"

        let rt = PluginRuntime(
            manifest: record.manifest,
            scriptSource: Self.stripBom(script),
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
            await updatePluginStatus(pid, .active, "运行中 · \(ids.count) 个平台", sourceCount: ids.count)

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
            await updatePluginStatus(pid, .error, error.localizedDescription)
        }
    }

    private func startLx(_ record: LxScriptRecord) async {
        lxRuntimes.removeValue(forKey: record.id)?.dispose()
        await updateLxStatus(record.id, .loading, "正在初始化…")

        guard let code = try? String(contentsOfFile: record.scriptPath, encoding: .utf8) else {
            await updateLxStatus(record.id, .error, "找不到音源脚本文件")
            return
        }
        let rt = LxRuntime(id: record.id, code: Self.stripBom(code), sandboxHost: sandboxHost, netProvider: netProvider)
        do {
            try await rt.initialize(timeoutSec: 12)
            lxRuntimes[record.id] = rt
            let summary = rt.platformsSummary()
            await updateLxStatus(
                record.id,
                .active,
                summary.isEmpty ? "已就绪" : "已就绪",
                sourceCount: rt.getPlatforms().count,
                platformsSummary: summary
            )
        } catch {
            rt.dispose()
            await updateLxStatus(record.id, .error, error.localizedDescription)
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
        browsingPlatforms = list.filter { !matchOnlySourceIds.contains($0.sourceId) }
        revision += 1
    }

    @MainActor
    private func updatePluginStatus(_ id: String, _ state: RuntimeState, _ msg: String, sourceCount: Int = 0) {
        pluginStatuses[id] = PluginRuntimeStatus(
            state: state,
            message: msg,
            updatedAt: Int64(Date().timeIntervalSince1970 * 1000),
            sourceCount: sourceCount
        )
    }

    @MainActor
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
