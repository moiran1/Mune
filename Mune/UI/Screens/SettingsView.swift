import SwiftUI
import UIKit

enum SettingsMenuPage: String, Identifiable {
    case playback
    case priority
    case accounts
    case plugins
    case storage

    var id: String { rawValue }

    var title: String {
        switch self {
        case .playback: return "播放与外观"
        case .priority: return "音源匹配优先级"
        case .accounts: return "平台账号管理"
        case .plugins: return "插件与自定义音源"
        case .storage: return "存储、备份与日志"
        }
    }
}

struct SettingsView: View {
    let app: AppRuntime
    let bottomPadding: CGFloat

    @State private var activePage: SettingsMenuPage? = nil
    @State private var pluginSubTab = 0 // 0 官方插件 / 1 洛雪音源
    @State private var showDocPicker = false
    @State private var showUrlImport = false
    @State private var importUrlText = ""
    @State private var showAddSource = false
    @State private var newSourceUrl = ""
    @State private var fetchedIndex: [PluginSourceIndexItem] = []
    @State private var fetchedSourceUrl = ""
    @State private var fetchingIndex = false
    @State private var installingUrls: Set<String> = []
    @State private var batchInstalling = false
    @State private var batchStatusText = ""
    @State private var lastPluginError = ""
    @State private var showPasteScript = false
    @State private var pasteScriptText = ""
    @State private var webDavUrl = ""
    @State private var webDavUser = ""
    @State private var webDavPassword = ""
    @State private var showNavSort = false
    @State private var showLogs = false
    @State private var priorityDraft: [String] = []
    @Environment(\.munePalette) private var palette

    private var appVersionText: String {
        let ver = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.2.0"
        return "Mune v\(ver)"
    }

    var body: some View {
        let pm: PluginManager = app.pluginManager
        ZStack {
            // 一级菜单：5 张清晰分类卡片
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("设置")
                        .font(.system(size: 28, weight: .bold))
                        .foregroundStyle(palette.textPrimary)
                        .padding(.horizontal, 16)
                        .padding(.top, 10)

                    menuCard(
                        page: .playback,
                        icon: "paintbrush.fill",
                        iconColor: palette.accent,
                        title: "播放与外观",
                        subtitle: "\(app.player.ui.desiredQuality.label) · \(app.themeId.displayName) · \(app.navLayoutMode.label)",
                        badgeText: nil
                    )

                    menuCard(
                        page: .priority,
                        icon: "arrow.up.arrow.down.circle.fill",
                        iconColor: Color(hex: 0x38BDF8),
                        title: "音源匹配优先级",
                        subtitle: pm.activePlatforms.isEmpty
                            ? "启用插件后拖动调整多平台顺序"
                            : "当前首选：\(PlatformBrandHelper.displayName(for: pm.activePlatforms.first!.sourceId))",
                        badgeText: nil
                    )

                    menuCard(
                        page: .accounts,
                        icon: "person.crop.circle.fill",
                        iconColor: Color(hex: 0x34D399),
                        title: "平台账号管理",
                        subtitle: app.accounts.isEmpty
                            ? "登录音乐平台同步歌单与无损权益"
                            : "已登录 \(app.accounts.count) 个平台",
                        badgeText: nil
                    )

                    menuCard(
                        page: .plugins,
                        icon: "puzzlepiece.extension.fill",
                        iconColor: Color(hex: 0xA855F7),
                        title: "插件与自定义音源",
                        subtitle: "运行中：插件 \(pm.activePluginCount) · 音源 \(pm.activeLxCount) · 订阅源 \(pm.pluginSources.count)",
                        badgeText: pm.availableUpdates.isEmpty ? nil : "\(pm.availableUpdates.count) 个可更新"
                    )

                    menuCard(
                        page: .storage,
                        icon: "internaldrive.fill",
                        iconColor: Color(hex: 0xF59E0B),
                        title: "存储、备份与日志",
                        subtitle: "缓存 \(TimeFormatHelper.formatBytes(app.cacheSizeBytes))（\(app.cacheTrackCount) 首） · 日志 \(app.logs.count) 条",
                        badgeText: nil
                    )

                    Text("\(appVersionText) · 基于 Wow-CaiCai/Coda 协议演进 · AGPL-3.0-or-later")
                        .font(.caption)
                        .foregroundStyle(palette.textTertiary)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.top, 12)
                }
                .padding(.bottom, bottomPadding)
            }
            .background(palette.canvasBg)
            .zIndex(0)

            // 二级子页：不透明整页叠层
            if let page = activePage {
                subPageContainer(page, pm: pm)
                    .background(palette.canvasBg.ignoresSafeArea())
                    .transition(.move(edge: .trailing))
                    .zIndex(2)
            }
        }
        .sheet(isPresented: $showDocPicker) {
            DocumentImportPicker(allowsMultipleSelection: true) { urls in
                showDocPicker = false
                app.handleIncomingFileUrls(urls)
            } onCancel: {
                showDocPicker = false
            }
        }
        .alert("导入 URL / 插件源", isPresented: $showUrlImport) {
            TextField("https://... (.codaplugin / .js / index.json)", text: $importUrlText)
                .textInputAutocapitalization(.never)
            Button("取消", role: .cancel) { importUrlText = "" }
            Button("解析导入") {
                let u = importUrlText
                importUrlText = ""
                Task {
                    do {
                        let res = try await pm.importFromUrl(u, accounts: app.accounts)
                        await MainActor.run {
                            if let items = res.fetchedIndex {
                                fetchedIndex = items
                                fetchedSourceUrl = u
                                pluginSubTab = 0
                            }
                            app.showToast(res.message)
                        }
                    } catch {
                        app.showToast("导入失败：\(error.localizedDescription)")
                    }
                }
            }
        }
        .alert("添加插件订阅源", isPresented: $showAddSource) {
            TextField("https://.../index.json", text: $newSourceUrl)
                .textInputAutocapitalization(.never)
            Button("取消", role: .cancel) { newSourceUrl = "" }
            Button("订阅并拉取") {
                let u = newSourceUrl.trimmingCharacters(in: .whitespacesAndNewlines)
                newSourceUrl = ""
                guard !u.isEmpty else { return }
                fetchIndex(from: u, pm: pm)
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
                                    let rec = try await pm.installLxScriptSource(code)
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
        .sheet(isPresented: $showLogs) {
            NavigationStack {
                List(app.logs.reversed()) { log in
                    VStack(alignment: .leading, spacing: 3) {
                        Text("[\(log.scope)] \(log.level.uppercased())")
                            .font(.caption2.bold())
                            .foregroundStyle(log.level == "error" ? Color.red : (log.level == "warn" ? Color.orange : Color.secondary))
                        Text(log.message)
                            .font(.caption)
                            .textSelection(.enabled)
                    }
                }
                .navigationTitle("诊断日志（\(app.logs.count)）")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        HStack(spacing: 12) {
                            Button("复制") {
                                let text = app.logs.map { "[\($0.scope)] \($0.level.uppercased()) \($0.message)" }.joined(separator: "\n")
                                UIPasteboard.general.string = text
                                app.showToast("已复制全部日志")
                            }
                            Button("清空", role: .destructive) { app.clearLogs() }
                        }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("完成") { showLogs = false }
                    }
                }
            }
        }
        .onAppear {
            webDavUrl = app.prefs.webDavUrl
            webDavUser = app.prefs.webDavUser
            webDavPassword = app.prefs.webDavPassword
            app.refreshCacheStats()
        }
    }

    // MARK: - Root Menu Card

    private func menuCard(
        page: SettingsMenuPage,
        icon: String,
        iconColor: Color,
        title: String,
        subtitle: String,
        badgeText: String?
    ) -> some View {
        Button {
            if page == .priority {
                syncPriorityDraft()
            } else if page == .storage {
                app.refreshCacheStats()
            }
            withAnimation(app.animationsEnabled ? .easeOut(duration: 0.24) : nil) {
                activePage = page
            }
        } label: {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(iconColor.opacity(0.16))
                        .frame(width: 44, height: 44)
                    Image(systemName: icon)
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(iconColor)
                }

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text(title)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(palette.textPrimary)
                        if let badge = badgeText {
                            Text(badge)
                                .font(.caption2.bold())
                                .foregroundStyle(.white)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(Color.orange))
                        }
                    }
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(palette.textSecondary)
                        .lineLimit(1)
                }

                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(palette.textTertiary)
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(palette.surfaceElevated))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(palette.cardStroke, lineWidth: 0.8))
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 16)
    }

    // MARK: - SubPage Container

    private func subPageContainer(_ page: SettingsMenuPage, pm: PluginManager) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Button {
                    withAnimation(app.animationsEnabled ? .easeOut(duration: 0.22) : nil) {
                        activePage = nil
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                        Text("设置")
                    }
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(palette.accent)
                }
                .buttonStyle(.plain)
                Spacer()
                Text(page.title)
                    .font(.headline)
                    .foregroundStyle(palette.textPrimary)
                Spacer()
                Color.clear.frame(width: 56, height: 1)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(palette.canvasBg)

            switch page {
            case .playback: playbackAndAppearancePage()
            case .priority: prioritySortPage(pm: pm)
            case .accounts: accountsPage(pm: pm)
            case .plugins: pluginsCenterPage(pm: pm)
            case .storage: storageAndLogsPage()
            }
        }
    }

    // MARK: - SubPage 1: Playback & Appearance

    private func playbackAndAppearancePage() -> some View {
        Form {
            Section("播放偏好") {
                Picker("音源模式", selection: Binding(
                    get: { app.player.ui.sourceMode },
                    set: { app.player.setSourceMode($0) }
                )) {
                    ForEach(SourceSelectionMode.allCases) { m in Text(m.label).tag(m) }
                }
                Picker("默认音质", selection: Binding(
                    get: { app.player.ui.desiredQuality },
                    set: { app.player.setDesiredQuality($0) }
                )) {
                    ForEach(AudioQuality.allCases) { q in Text(q.label).tag(q) }
                }
                Toggle("黑胶唱片模式", isOn: Binding(
                    get: { app.vinylMode },
                    set: { _ in app.toggleVinylMode() }
                ))
                Picker("切歌淡入淡出", selection: Binding(
                    get: { app.crossfadeDurationSec },
                    set: { app.updateCrossfadeDuration($0) }
                )) {
                    Text("关闭").tag(0.0)
                    Text("1.5 秒").tag(1.5)
                    Text("3 秒").tag(3.0)
                    Text("5 秒").tag(5.0)
                }
                Button {
                    PiPLyricController.shared.toggle(player: app.player, showTranslation: app.showLyricTranslation)
                } label: {
                    HStack {
                        Label("桌面悬浮歌词（画中画）", systemImage: PiPLyricController.shared.isActive ? "pip.exit" : "pip.enter")
                        Spacer()
                        Text(PiPLyricController.shared.isActive ? "运行中" : "开启")
                            .font(.caption)
                            .foregroundStyle(PiPLyricController.shared.isActive ? Color.green : Color.secondary)
                    }
                }
            }
            Section("主题与导航") {
                Picker("主题配色", selection: Binding(
                    get: { app.themeId },
                    set: { app.updateTheme($0) }
                )) {
                    ForEach(AppThemeId.allCases) { t in Text(t.displayName).tag(t) }
                }
                Toggle("跟随系统深浅色", isOn: Binding(
                    get: { app.followSystemScheme },
                    set: { app.updateFollowSystem($0) }
                ))
                Picker("宽屏导航布局", selection: Binding(
                    get: { app.navLayoutMode },
                    set: { app.updateNavLayout($0) }
                )) {
                    ForEach(NavLayoutMode.allCases) { m in Text(m.label).tag(m) }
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
                Toggle("界面过渡动画", isOn: Binding(
                    get: { app.animationsEnabled },
                    set: { app.updateAnimations($0) }
                ))
            }
            Color.clear.frame(height: bottomPadding).listRowBackground(Color.clear)
        }
        .scrollContentBackground(.hidden)
    }

    // MARK: - SubPage 2: Source Priority

    private func prioritySortPage(pm: PluginManager) -> some View {
        List {
            Section {
                Text("拖动右侧手柄即可调整多平台首页排序与自动切源优先级，改动即时生效。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("当前平台优先级") {
                if priorityDraft.isEmpty {
                    Text("启用插件后可在此拖动排序").foregroundStyle(.secondary)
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
            Color.clear.frame(height: bottomPadding).listRowBackground(Color.clear)
        }
        .environment(\.editMode, .constant(.active))
        .scrollContentBackground(.hidden)
    }

    // MARK: - SubPage 3: Accounts

    private func accountsPage(pm: PluginManager) -> some View {
        List {
            let loginPlats = pm.activePlatforms.filter { $0.canLogin() }
            if loginPlats.isEmpty {
                Text("启用支持登录的官方插件后，可在此管理平台账号。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(loginPlats, id: \.sourceId) { plat in
                    let acc = app.accounts.first { $0.provider == plat.sourceId }
                    HStack(spacing: 12) {
                        MunePlatformBadge(provider: plat.sourceId)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(PlatformBrandHelper.displayName(for: plat.sourceId))
                                .font(.subheadline.weight(.semibold))
                            Text(acc?.nickname ?? "未登录")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if acc != nil {
                            Button("退出", role: .destructive) {
                                app.removeAccount(provider: plat.sourceId)
                            }
                            .font(.caption)
                            .buttonStyle(.bordered)
                        } else {
                            Button("登录") {
                                app.loginTargetProvider = plat.sourceId
                            }
                            .font(.caption.bold())
                            .buttonStyle(.borderedProminent)
                            .tint(palette.accent)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
            Color.clear.frame(height: bottomPadding).listRowBackground(Color.clear)
        }
        .scrollContentBackground(.hidden)
    }

    // MARK: - SubPage 4: Plugins & LX Sources

    private func pluginsCenterPage(pm: PluginManager) -> some View {
        VStack(spacing: 8) {
            Picker("类型", selection: $pluginSubTab) {
                Text("官方插件 (\(pm.installedPlugins.count))").tag(0)
                Text("洛雪音源 (\(pm.installedLxScripts.count))").tag(1)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.top, 4)

            if pluginSubTab == 0 {
                officialPluginsList(pm: pm)
            } else {
                lxSourcesList(pm: pm)
            }
        }
    }

    private func officialPluginsList(pm: PluginManager) -> some View {
        List {
            // 顶部汇总 + 检查更新
            Section {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("运行中 \(pm.activePluginCount) / \(pm.installedPlugins.count) 个插件")
                            .font(.subheadline.weight(.semibold))
                        Text(pm.availableUpdates.isEmpty ? "暂无待更新插件" : "发现 \(pm.availableUpdates.count) 个插件有新版本")
                            .font(.caption)
                            .foregroundStyle(pm.availableUpdates.isEmpty ? Color.secondary : Color.orange)
                    }
                    Spacer()
                    if pm.checkingUpdates {
                        ProgressView().scaleEffect(0.85)
                    } else {
                        Button("检查更新") {
                            Task {
                                let updates = await pm.checkForUpdates()
                                app.showToast(updates.isEmpty ? "所有插件均为最新版本" : "发现 \(updates.count) 个可更新插件")
                            }
                        }
                        .font(.caption.bold())
                        .buttonStyle(.bordered)
                    }
                }
                Toggle("启动时自动检查插件更新", isOn: Binding(
                    get: { app.prefs.autoCheckPluginUpdates },
                    set: { app.prefs.autoCheckPluginUpdates = $0 }
                ))
            }

            // 待更新横幅
            if !pm.availableUpdates.isEmpty {
                Section("可用更新") {
                    Button {
                        Task {
                            let res = await pm.updateAllPlugins(accounts: app.accounts)
                            app.showToast("更新完成：成功 \(res.succeeded) 个，失败 \(res.failed) 个")
                        }
                    } label: {
                        Label("一键更新全部（\(pm.availableUpdates.count)）", systemImage: "arrow.down.circle.fill")
                            .font(.subheadline.bold())
                            .foregroundStyle(palette.accent)
                    }
                    ForEach(pm.availableUpdates) { info in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(info.pluginName).font(.subheadline.weight(.medium))
                                Text("v\(info.currentVersion) → v\(info.latestVersion)")
                                    .font(.caption)
                                    .foregroundStyle(.orange)
                            }
                            Spacer()
                            Button("更新") {
                                Task {
                                    do {
                                        try await pm.updatePlugin(info, accounts: app.accounts)
                                        app.showToast("已更新 \(info.pluginName) 至 v\(info.latestVersion)")
                                    } catch {
                                        app.showToast("更新失败：\(error.localizedDescription)")
                                    }
                                }
                            }
                            .font(.caption.bold())
                            .buttonStyle(.borderedProminent)
                            .tint(palette.accent)
                        }
                    }
                }
            }

            // 导入入口
            Section("导入插件") {
                HStack(spacing: 10) {
                    Button { showDocPicker = true } label: {
                        Label("本地 .codaplugin", systemImage: "doc.badge.plus")
                    }
                    .buttonStyle(.bordered)
                    Button { showUrlImport = true } label: {
                        Label("URL 导入", systemImage: "link.badge.plus")
                    }
                    .buttonStyle(.bordered)
                    Button { showAddSource = true } label: {
                        Label("订阅源", systemImage: "plus.rectangle.on.folder")
                    }
                    .buttonStyle(.bordered)
                }
                .font(.caption)
            }

            // 插件订阅源列表（拉取目录自行选择安装）
            if !pm.pluginSources.isEmpty {
                Section("已订阅插件源") {
                    ForEach(pm.pluginSources, id: \.self) { src in
                        HStack {
                            Text(src)
                                .font(.caption)
                                .lineLimit(2)
                            Spacer()
                            Button("拉取目录") {
                                fetchIndex(from: src, pm: pm)
                            }
                            .font(.caption.bold())
                            .buttonStyle(.bordered)
                        }
                        .swipeActions {
                            Button("移除", role: .destructive) {
                                pm.removePluginSource(src)
                            }
                        }
                    }
                }
            }

            // 错误详情常驻提示（不再只靠 2.3s Toast）
            if !lastPluginError.isEmpty {
                Section("最近操作报错") {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(lastPluginError)
                            .font(.caption)
                            .foregroundStyle(.red)
                            .textSelection(.enabled)
                        HStack {
                            Button("查看诊断日志") { showLogs = true }
                                .font(.caption)
                                .buttonStyle(.bordered)
                            Spacer()
                            Button("清除") { lastPluginError = "" }
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }

            // 可选安装目录
            if fetchingIndex {
                Section("插件源目录") {
                    HStack {
                        ProgressView()
                        Text("正在拉取插件清单…").font(.caption).foregroundStyle(.secondary)
                    }
                }
            } else if !fetchedIndex.isEmpty {
                let pendingItems = fetchedIndex.filter { item in
                    guard let inst = findInstalledPlugin(for: item, pm: pm) else { return true }
                    return PluginUpdateChecker.isNewerVersion(current: inst.manifest.version, candidate: item.version)
                }
                Section("目录可选安装（共 \(fetchedIndex.count) 项）") {
                    if !pendingItems.isEmpty {
                        Button {
                            installAllFromIndex(pendingItems, pm: pm)
                        } label: {
                            HStack(spacing: 8) {
                                if batchInstalling {
                                    ProgressView().controlSize(.small)
                                    Text(batchStatusText.isEmpty ? "正在批量安装…" : batchStatusText)
                                        .font(.subheadline.bold())
                                } else {
                                    Image(systemName: "arrow.down.circle.fill")
                                    Text("一键安装全部（\(pendingItems.count) 项）")
                                        .font(.subheadline.bold())
                                }
                            }
                            .foregroundStyle(palette.accent)
                        }
                        .disabled(batchInstalling)
                    }

                    ForEach(fetchedIndex) { item in
                        let installed = findInstalledPlugin(for: item, pm: pm)
                        let hasUpdate = installed != nil && PluginUpdateChecker.isNewerVersion(current: installed!.manifest.version, candidate: item.version)
                        let isInstalling = installingUrls.contains(item.url)
                        HStack(alignment: .center, spacing: 10) {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text("\(item.name)\(item.version.isEmpty ? "" : " v\(item.version)")")
                                        .font(.subheadline.weight(.semibold))
                                    if let inst = installed, !hasUpdate {
                                        Text("已安装 v\(inst.manifest.version)")
                                            .font(.caption2.bold())
                                            .foregroundStyle(Color.green)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Capsule().fill(Color.green.opacity(0.15)))
                                    } else if let inst = installed, hasUpdate {
                                        Text("可更新 v\(inst.manifest.version) → v\(item.version)")
                                            .font(.caption2.bold())
                                            .foregroundStyle(Color.orange)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Capsule().fill(Color.orange.opacity(0.15)))
                                    }
                                }
                                if !item.description.isEmpty {
                                    Text(item.description)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(2)
                                }
                            }
                            Spacer()
                            if isInstalling {
                                ProgressView().scaleEffect(0.8)
                            } else if installed != nil && !hasUpdate {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(Color.green)
                                    .font(.system(size: 18))
                            } else {
                                Button(hasUpdate ? "更新" : "安装") {
                                    installSingleFromIndex(item, pm: pm)
                                }
                                .font(.caption.bold())
                                .buttonStyle(.borderedProminent)
                                .tint(hasUpdate ? Color.orange : palette.accent)
                            }
                        }
                    }
                }
            }

            // 已安装插件
            Section("已安装插件") {
                if pm.installedPlugins.isEmpty {
                    Text("尚未安装官方插件，可通过上方订阅源拉取选择或导入本地 .codaplugin 文件。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                ForEach(pm.installedPlugins) { rec in
                    let st = pm.pluginStatuses[rec.manifest.id] ?? PluginRuntimeStatus()
                    VStack(alignment: .leading, spacing: 5) {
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
                        if rec.enabled && !rec.manifest.sources.isEmpty {
                            ForEach(rec.manifest.sources, id: \.id) { decl in
                                let matchOnly = pm.isSourceMatchOnly(decl.id)
                                HStack {
                                    Text(decl.name.isEmpty ? PlatformBrandHelper.displayName(for: decl.id) : decl.name)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    Picker("", selection: Binding(
                                        get: { matchOnly ? 1 : 0 },
                                        set: { val in pm.setSourceMatchOnly(decl.id, matchOnly: val == 1) }
                                    )) {
                                        Text("完整启用").tag(0)
                                        Text("仅匹配").tag(1)
                                    }
                                    .pickerStyle(.segmented)
                                    .frame(width: 150)
                                }
                            }
                        }
                    }
                    .swipeActions {
                        Button("删除", role: .destructive) { pm.removePlugin(rec.manifest.id) }
                    }
                }
            }
            Color.clear.frame(height: bottomPadding).listRowBackground(Color.clear)
        }
        .scrollContentBackground(.hidden)
    }

    private func lxSourcesList(pm: PluginManager) -> some View {
        List {
            Section("导入洛雪自定义音源 (.js)") {
                HStack(spacing: 8) {
                    Button { showDocPicker = true } label: {
                        Label("文件导入", systemImage: "doc.badge.plus")
                    }
                    .buttonStyle(.bordered)
                    Button { importFromClipboard(pm: pm) } label: {
                        Label("剪贴板", systemImage: "doc.on.clipboard")
                    }
                    .buttonStyle(.bordered)
                    Button { showPasteScript = true } label: {
                        Label("粘贴源码", systemImage: "square.and.pencil")
                    }
                    .buttonStyle(.bordered)
                }
                .font(.caption)
                Button { showUrlImport = true } label: {
                    Label("从 URL 导入音源脚本", systemImage: "link.badge.plus")
                }
            }

            Section("已安装音源（运行中 \(pm.activeLxCount) / \(pm.installedLxScripts.count)）") {
                if pm.installedLxScripts.isEmpty {
                    Text("尚未导入洛雪自定义音源脚本。").font(.caption).foregroundStyle(.secondary)
                }
                ForEach(pm.installedLxScripts) { lx in
                    let st = pm.lxStatuses[lx.id] ?? PluginRuntimeStatus()
                    VStack(alignment: .leading, spacing: 5) {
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
            Color.clear.frame(height: bottomPadding).listRowBackground(Color.clear)
        }
        .scrollContentBackground(.hidden)
    }

    // MARK: - SubPage 5: Storage, WebDAV & Logs

    private func storageAndLogsPage() -> some View {
        Form {
            Section("音频缓存管理") {
                Toggle("边播边缓存（起播稳定后自动落盘）", isOn: Binding(
                    get: { app.streamCacheEnabled },
                    set: { app.updateStreamCache($0) }
                ))
                Toggle("预加载下一首音频（切歌秒开）", isOn: Binding(
                    get: { app.preloadNextAudio },
                    set: { app.updatePreloadNextAudio($0) }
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
                    Text("\(TimeFormatHelper.formatBytes(app.cacheSizeBytes))（\(app.cacheTrackCount) 首）")
                        .foregroundStyle(.secondary)
                }
                Button("刷新占用统计") {
                    app.refreshCacheStats()
                }
                Button("清理音频缓存", role: .destructive) {
                    AudioCacheManager.shared.clearCache()
                    app.refreshCacheStats()
                    app.showToast("已清空音频缓存")
                }
            }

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

            Section("诊断与关于") {
                Button("查看诊断日志（\(app.logs.count)）") {
                    showLogs = true
                }
                Button {
                    UIPasteboard.general.string = "https://raw.githubusercontent.com/moiran1/Mune/main/altstore-source.json"
                    app.showToast("已复制 SideStore / AltStore 订阅源地址")
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text("SideStore / AltStore 自动更新源")
                            Spacer()
                            Image(systemName: "doc.on.doc").font(.caption).foregroundStyle(.secondary)
                        }
                        Text("https://raw.githubusercontent.com/moiran1/Mune/main/altstore-source.json")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                HStack {
                    Text("应用版本")
                    Spacer()
                    Text("\(appVersionText) (iOS 17+)").foregroundStyle(.secondary)
                }
                Text("基于 Wow-CaiCai/Coda 协议与架构演进，遵循 AGPL-3.0-or-later 开源协议。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Color.clear.frame(height: bottomPadding).listRowBackground(Color.clear)
        }
        .scrollContentBackground(.hidden)
    }

    // MARK: - Helpers

    private func findInstalledPlugin(for item: PluginSourceIndexItem, pm: PluginManager) -> InstalledPluginRecord? {
        if let hit = pm.installedPlugins.first(where: { $0.manifest.id == item.id }) {
            return hit
        }
        if let hit = pm.installedPlugins.first(where: { !$0.sourceUrl.isEmpty && $0.sourceUrl == item.url }) {
            return hit
        }
        let targetName = item.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !targetName.isEmpty {
            return pm.installedPlugins.first(where: { $0.manifest.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == targetName })
        }
        return nil
    }

    private func installSingleFromIndex(_ item: PluginSourceIndexItem, pm: PluginManager) {
        guard !installingUrls.contains(item.url) else { return }
        installingUrls.insert(item.url)
        Task {
            do {
                let rec = try await pm.installPluginFromUrl(item.url, sourceUrl: fetchedSourceUrl, accounts: app.accounts)
                await MainActor.run { lastPluginError = "" }
                app.showToast("已安装 \(rec.manifest.name) v\(rec.manifest.version)")
            } catch {
                let msg = "安装「\(item.name)」失败：\(error.localizedDescription)"
                await MainActor.run { lastPluginError = msg }
                app.showToast(msg)
            }
            await MainActor.run { _ = installingUrls.remove(item.url) }
        }
    }

    private func installAllFromIndex(_ items: [PluginSourceIndexItem], pm: PluginManager) {
        guard !batchInstalling, !items.isEmpty else { return }
        batchInstalling = true
        lastPluginError = ""
        let total = items.count
        batchStatusText = "正在安装 0 / \(total)…"
        let srcUrl = fetchedSourceUrl

        Task {
            var succeeded = 0
            var failedMsgs: [String] = []
            var completed = 0
            var idx = 0

            while idx < items.count {
                let end = min(items.count, idx + 2)
                let slice = Array(items[idx..<end])
                idx = end

                await withTaskGroup(of: (String, String?).self) { group in
                    for item in slice {
                        await MainActor.run { _ = installingUrls.insert(item.url) }
                        group.addTask {
                            do {
                                _ = try await pm.installPluginFromUrl(item.url, sourceUrl: srcUrl, accounts: app.accounts)
                                return (item.url, nil)
                            } catch {
                                return (item.url, "「\(item.name)」：\(error.localizedDescription)")
                            }
                        }
                    }
                    for await (url, errMsg) in group {
                        completed += 1
                        if let errMsg = errMsg {
                            failedMsgs.append(errMsg)
                        } else {
                            succeeded += 1
                        }
                        await MainActor.run {
                            _ = installingUrls.remove(url)
                            batchStatusText = "正在安装 \(completed) / \(total)…"
                        }
                    }
                }
            }

            await MainActor.run {
                batchInstalling = false
                batchStatusText = ""
                if !failedMsgs.isEmpty {
                    lastPluginError = "批量安装部分失败：\n" + failedMsgs.joined(separator: "\n")
                }
                app.showToast("安装完成：成功 \(succeeded) 个，失败 \(failedMsgs.count) 个")
            }
        }
    }

    private func syncPriorityDraft() {
        var ids = app.priorityOrder
        for plat in app.pluginManager.activePlatforms where !ids.contains(plat.sourceId) {
            ids.append(plat.sourceId)
        }
        priorityDraft = ids
    }

    private func fetchIndex(from url: String, pm: PluginManager) {
        fetchingIndex = true
        fetchedSourceUrl = url
        lastPluginError = ""
        Task {
            do {
                let items = try await pm.fetchPluginIndex(from: url)
                await MainActor.run {
                    fetchedIndex = items
                    fetchingIndex = false
                    lastPluginError = ""
                    app.showToast("已拉取 \(items.count) 个插件，请自行选择安装")
                }
            } catch {
                await MainActor.run {
                    fetchingIndex = false
                    lastPluginError = "拉取目录失败：\(error.localizedDescription)"
                    app.showToast("拉取目录失败：\(error.localizedDescription)")
                }
            }
        }
    }

    private func statusBadge(_ st: PluginRuntimeStatus) -> some View {
        let (text, color): (String, Color) = {
            switch st.state {
            case .active: return ("运行中", .green)
            case .loading: return ("初始化中", .orange)
            case .error: return ("启动失败", .red)
            case .disabled: return ("已停用", .gray)
            case .idle: return ("待机", .secondary)
            }
        }()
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

    private func importFromClipboard(pm: PluginManager) {
        guard let str = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines), !str.isEmpty else {
            app.showToast("剪贴板为空")
            return
        }
        Task {
            do {
                if str.hasPrefix("http://") || str.hasPrefix("https://") {
                    let res = try await pm.importFromUrl(str, accounts: app.accounts)
                    await MainActor.run {
                        if let items = res.fetchedIndex {
                            fetchedIndex = items
                            fetchedSourceUrl = str
                            pluginSubTab = 0
                        }
                        app.showToast(res.message)
                    }
                } else {
                    let rec = try await pm.installLxScriptSource(str)
                    app.showToast("已从剪贴板导入：\(rec.name)")
                }
            } catch {
                app.showToast("剪贴板导入失败：\(error.localizedDescription)")
            }
        }
    }
}
