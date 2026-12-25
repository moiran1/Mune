import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    let app: AppRuntime
    let bottomPadding: CGFloat

    @State private var showFileImporter = false
    @State private var showUrlImport = false
    @State private var importUrlText = ""
    @State private var showPasteScript = false
    @State private var pasteScriptText = ""
    @State private var webDavUrl = ""
    @State private var webDavUser = ""
    @State private var webDavPassword = ""
    @State private var showNavSort = false
    @State private var showPrioritySort = false
    @State private var priorityDraft: [String] = []
    @State private var showLogs = false
    @State private var cacheBytes: Int64 = 0
    @Environment(\.munePalette) private var palette

    var body: some View {
        let pm: PluginManager = app.pluginManager
        NavigationStack {
            List {
                // 插件与自定义音源
                Section("插件与自定义音源（运行中：插件 \(pm.activePluginCount) · 音源 \(pm.activeLxCount)）") {
                    HStack(spacing: 8) {
                        Button { showFileImporter = true } label: {
                            Label("文件导入", systemImage: "doc.badge.plus")
                        }
                        .buttonStyle(.bordered)

                        Button { importFromClipboard() } label: {
                            Label("剪贴板", systemImage: "doc.on.clipboard")
                        }
                        .buttonStyle(.bordered)

                        Button { showPasteScript = true } label: {
                            Label("粘贴源码", systemImage: "square.and.pencil")
                        }
                        .buttonStyle(.bordered)
                    }
                    .font(.caption)

                    Button {
                        showUrlImport = true
                    } label: {
                        Label("从 URL 导入插件 / 插件源索引 / 洛雪脚本", systemImage: "link.badge.plus")
                    }

                    if pm.installedPlugins.isEmpty && pm.installedLxScripts.isEmpty {
                        Text("尚未导入任何插件或音源脚本").foregroundStyle(.secondary).font(.footnote)
                    }

                    ForEach(pm.installedPlugins) { rec in
                        let st = pm.pluginStatuses[rec.manifest.id] ?? PluginRuntimeStatus()
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(rec.manifest.name) v\(rec.manifest.version)").font(.subheadline.weight(.semibold))
                                    statusBadge(st)
                                }
                                Spacer()
                                if st.state == .error {
                                    Button("重试") {
                                        Task { await pm.retryPlugin(rec.manifest.id, accounts: app.accounts) }
                                    }
                                    .font(.caption)
                                    .buttonStyle(.bordered)
                                }
                                Toggle("", isOn: Binding(
                                    get: { rec.enabled },
                                    set: { val in Task { await pm.setPluginEnabled(rec.manifest.id, enabled: val, accounts: app.accounts) } }
                                ))
                                .labelsHidden()
                            }
                            if !st.message.isEmpty && st.state == .error {
                                Text(st.message).font(.caption2).foregroundStyle(.red)
                            }
                        }
                        .swipeActions {
                            Button("删除", role: .destructive) { pm.removePlugin(rec.manifest.id) }
                        }
                    }

                    ForEach(pm.installedLxScripts) { lx in
                        let st = pm.lxStatuses[lx.id] ?? PluginRuntimeStatus()
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(lx.name)\(lx.version.isEmpty ? "" : " v\(lx.version)")").font(.subheadline.weight(.semibold))
                                    statusBadge(st)
                                    if !st.platformsSummary.isEmpty {
                                        Text(st.platformsSummary).font(.caption2).foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                if st.state == .error {
                                    Button("重试") {
                                        Task { await pm.retryLx(lx.id) }
                                    }
                                    .font(.caption)
                                    .buttonStyle(.bordered)
                                }
                                Toggle("", isOn: Binding(
                                    get: { lx.enabled },
                                    set: { val in Task { await pm.setLxEnabled(lx.id, enabled: val) } }
                                ))
                                .labelsHidden()
                            }
                            if !st.message.isEmpty && st.state == .error {
                                Text(st.message).font(.caption2).foregroundStyle(.red)
                            }
                        }
                        .swipeActions {
                            Button("删除", role: .destructive) { pm.removeLx(lx.id) }
                        }
                    }
                }

                // 账号管理
                Section("平台账号") {
                    if pm.activePlatforms.isEmpty {
                        Text("启用插件后可在此登录对应音乐平台").font(.footnote).foregroundStyle(.secondary)
                    } else {
                        ForEach(pm.activePlatforms.filter { $0.canLogin() }, id: \.sourceId) { plat in
                            let acc = app.accounts.first { $0.provider == plat.sourceId }
                            HStack {
                                Text(PlatformBrandHelper.displayName(for: plat.sourceId))
                                Spacer()
                                if let acc = acc {
                                    Text(acc.nickname).font(.caption).foregroundStyle(.secondary)
                                    Button("退出") { app.removeAccount(provider: plat.sourceId) }
                                        .font(.caption)
                                        .foregroundStyle(.red)
                                } else {
                                    Button("登录") { app.loginTargetProvider = plat.sourceId }
                                        .font(.caption.bold())
                                        .foregroundStyle(palette.accent)
                                }
                            }
                        }
                    }
                }

                // 播放与外观
                Section("播放与外观") {
                    Picker("音源模式", selection: Binding(
                        get: { app.player.ui.sourceMode },
                        set: { app.player.setSourceMode($0) }
                    )) {
                        ForEach(SourceSelectionMode.allCases) { m in
                            Text(m.label).tag(m)
                        }
                    }

                    Picker("默认音质", selection: Binding(
                        get: { app.player.ui.desiredQuality },
                        set: { app.player.setDesiredQuality($0) }
                    )) {
                        ForEach(AudioQuality.allCases) { q in
                            Text(q.label).tag(q)
                        }
                    }

                    Picker("主题配色", selection: Binding(
                        get: { app.themeId },
                        set: { app.updateTheme($0) }
                    )) {
                        ForEach(AppThemeId.allCases) { t in
                            Text(t.displayName).tag(t)
                        }
                    }

                    Toggle("跟随系统深浅色", isOn: Binding(
                        get: { app.followSystemScheme },
                        set: { app.updateFollowSystem($0) }
                    ))

                    Picker("宽屏导航布局", selection: Binding(
                        get: { app.navLayoutMode },
                        set: { app.updateNavLayout($0) }
                    )) {
                        ForEach(NavLayoutMode.allCases) { m in
                            Text(m.label).tag(m)
                        }
                    }

                    Button {
                        showNavSort = true
                    } label: {
                        HStack {
                            Text("一级导航顺序（拖动排序）")
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(.secondary)
                        }
                    }
                    .foregroundStyle(.primary)

                    Button {
                        var ids = app.priorityOrder
                        for plat in pm.activePlatforms where !ids.contains(plat.sourceId) {
                            ids.append(plat.sourceId)
                        }
                        priorityDraft = ids
                        showPrioritySort = true
                    } label: {
                        HStack {
                            Text("音源优先级（拖动排序）")
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(.secondary)
                        }
                    }
                    .foregroundStyle(.primary)

                    Toggle("界面过渡动画", isOn: Binding(
                        get: { app.animationsEnabled },
                        set: { app.updateAnimations($0) }
                    ))
                }

                // 缓存与存储
                Section("缓存与离线存储") {
                    Toggle("边播边缓存（防拖动卡顿）", isOn: Binding(
                        get: { app.streamCacheEnabled },
                        set: { app.updateStreamCache($0) }
                    ))

                    Picker("缓存容量上限", selection: Binding(
                        get: { app.cacheLimitMb },
                        set: { app.updateCacheLimit($0) }
                    )) {
                        Text("200 MB").tag(200)
                        Text("500 MB").tag(500)
                        Text("1 GB").tag(1024)
                    }

                    HStack {
                        Text("当前缓存占用")
                        Spacer()
                        Text(TimeFormatHelper.formatBytes(cacheBytes))
                            .foregroundStyle(.secondary)
                    }

                    Button("清理音频缓存", role: .destructive) {
                        AudioCacheManager.shared.clearCache()
                        cacheBytes = AudioCacheManager.shared.totalCacheBytes()
                        app.showToast("已清空音频缓存")
                    }
                }

                // WebDAV 同步
                Section("WebDAV 云备份同步") {
                    TextField("WebDAV 目录或备份文件 URL", text: $webDavUrl)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("用户名", text: $webDavUser)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("密码 / 应用授权码", text: $webDavPassword)

                    HStack {
                        Button("上传备份") {
                            app.prefs.webDavUrl = webDavUrl
                            app.prefs.webDavUser = webDavUser
                            app.prefs.webDavPassword = webDavPassword
                            Task {
                                do {
                                    try await app.uploadWebDavBackup()
                                    app.showToast("WebDAV 备份上传成功")
                                } catch {
                                    app.showToast("上传失败：\(error.localizedDescription)")
                                }
                            }
                        }
                        .buttonStyle(.bordered)

                        Spacer()

                        Button("拉取恢复") {
                            app.prefs.webDavUrl = webDavUrl
                            app.prefs.webDavUser = webDavUser
                            app.prefs.webDavPassword = webDavPassword
                            Task {
                                do {
                                    try await app.restoreWebDavBackup()
                                    app.showToast("WebDAV 备份已合并恢复")
                                } catch {
                                    app.showToast("恢复失败：\(error.localizedDescription)")
                                }
                            }
                        }
                        .buttonStyle(.bordered)
                    }
                }

                // 诊断与关于
                Section("诊断与关于") {
                    Button("查看诊断日志（\(app.logs.count)）") {
                        showLogs = true
                    }
                    HStack {
                        Text("应用版本")
                        Spacer()
                        Text("Mune v0.1.0 (iOS 17+)").foregroundStyle(.secondary)
                    }
                    Text("基于 Wow-CaiCai/Coda 协议与架构演进，遵循 AGPL-3.0-or-later 开源协议。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Color.clear
                    .frame(height: bottomPadding)
                    .listRowBackground(Color.clear)
            }
            .navigationTitle("设置")
            .onAppear {
                webDavUrl = app.prefs.webDavUrl
                webDavUser = app.prefs.webDavUser
                webDavPassword = app.prefs.webDavPassword
                cacheBytes = AudioCacheManager.shared.totalCacheBytes()
            }
            .fileImporter(
                isPresented: $showFileImporter,
                allowedContentTypes: [.zip, .sourceCode, .json, .data],
                allowsMultipleSelection: true
            ) { result in
                if case .success(let urls) = result {
                    urls.forEach { app.handleIncomingFileUrl($0) }
                }
            }
            .alert("从 URL 导入", isPresented: $showUrlImport) {
                TextField("https://... (.codaplugin / .js / index.json)", text: $importUrlText)
                    .textInputAutocapitalization(.never)
                Button("取消", role: .cancel) { importUrlText = "" }
                Button("导入") {
                    let u = importUrlText
                    importUrlText = ""
                    Task {
                        do {
                            let msg = try await app.pluginManager.importFromUrl(u, accounts: app.accounts)
                            app.showToast(msg)
                        } catch {
                            app.showToast("导入失败：\(error.localizedDescription)")
                        }
                    }
                }
            }
            .sheet(isPresented: $showPasteScript) {
                NavigationStack {
                    VStack(spacing: 12) {
                        Text("粘贴洛雪自定义音源 .js 脚本源码")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        TextEditor(text: $pasteScriptText)
                            .font(.system(size: 12, design: .monospaced))
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.secondary.opacity(0.3)))
                            .padding(.horizontal)
                    }
                    .navigationTitle("粘贴音源源码")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("取消") { showPasteScript = false }
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("导入") {
                                let code = pasteScriptText
                                pasteScriptText = ""
                                showPasteScript = false
                                Task {
                                    do {
                                        let rec = try await app.pluginManager.installLxScriptSource(code)
                                        app.showToast("已导入：\(rec.name)")
                                    } catch {
                                        app.showToast("导入失败：\(error.localizedDescription)")
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .sheet(isPresented: $showNavSort) {
                NavigationStack {
                    List {
                        ForEach(app.navTabOrder) { tab in
                            HStack(spacing: 12) {
                                Image(systemName: tab.systemImage)
                                    .foregroundStyle(palette.accent)
                                    .frame(width: 24)
                                Text(tab.label)
                            }
                        }
                        .onMove { from, to in
                            app.moveNavTab(from: from, to: to)
                        }
                    }
                    .environment(\.editMode, .constant(.active))
                    .navigationTitle("拖动排序一级导航")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("完成") { showNavSort = false }
                        }
                    }
                }
            }
            .sheet(isPresented: $showPrioritySort) {
                NavigationStack {
                    List {
                        if priorityDraft.isEmpty {
                            Text("启用插件后可拖动调整多平台音源优先级")
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(priorityDraft, id: \.self) { sid in
                                HStack(spacing: 12) {
                                    MunePlatformBadge(provider: sid)
                                    Text(PlatformBrandHelper.displayName(for: sid))
                                }
                            }
                            .onMove { from, to in
                                priorityDraft.move(fromOffsets: from, toOffset: to)
                                app.updatePriorityOrder(priorityDraft)
                            }
                        }
                    }
                    .environment(\.editMode, .constant(.active))
                    .navigationTitle("拖动排序音源优先级")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("完成") {
                                app.updatePriorityOrder(priorityDraft)
                                app.showToast("已保存音源优先级（重启或刷新生效）")
                                showPrioritySort = false
                            }
                        }
                    }
                }
            }
            .sheet(isPresented: $showLogs) {
                NavigationStack {
                    List(app.logs.reversed()) { log in
                        VStack(alignment: .leading, spacing: 3) {
                            Text("[\(log.scope)] \(log.level.uppercased())")
                                .font(.caption2.bold())
                                .foregroundStyle(log.level == "error" ? .red : (log.level == "warn" ? .orange : .secondary))
                            Text(log.message)
                                .font(.caption)
                                .textSelection(.enabled)
                        }
                    }
                    .navigationTitle("诊断日志")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("清空") { app.clearLogs() }
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("完成") { showLogs = false }
                        }
                    }
                }
            }
        }
    }

    private func statusBadge(_ st: PluginRuntimeStatus) -> some View {
        let text: String
        let color: Color
        switch st.state {
        case .active:
            text = "运行中"
            color = .green
        case .loading:
            text = "初始化中"
            color = .orange
        case .error:
            text = "启动失败"
            color = .red
        case .disabled:
            text = "已停用"
            color = .gray
        case .idle:
            text = "待机"
            color = .secondary
        }
        return HStack(spacing: 4) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(text).font(.caption2).foregroundStyle(color)
            if let ok = st.lastResolveOk {
                Text(ok ? "· 取链正常" : "· 取链异常")
                    .font(.caption2)
                    .foregroundStyle(ok ? .green : .orange)
            }
        }
    }

    private func importFromClipboard() {
        guard let str = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines), !str.isEmpty else {
            app.showToast("剪贴板为空")
            return
        }
        Task {
            do {
                if str.hasPrefix("http://") || str.hasPrefix("https://") {
                    let msg = try await app.pluginManager.importFromUrl(str, accounts: app.accounts)
                    app.showToast(msg)
                } else {
                    let rec = try await app.pluginManager.installLxScriptSource(str)
                    app.showToast("已从剪贴板导入：\(rec.name)")
                }
            } catch {
                app.showToast("剪贴板导入失败：\(error.localizedDescription)")
            }
        }
    }
}
