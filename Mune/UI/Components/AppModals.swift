import SwiftUI
import WebKit

/// 居中弹窗通用容器，统一 modalBg / modalScrim 令牌。
struct MuneCenteredModal<Content: View>: View {
    let title: String
    let onDismiss: () -> Void
    @ViewBuilder let content: () -> Content

    @Environment(\.munePalette) private var palette

    var body: some View {
        ZStack {
            palette.modalScrim
                .ignoresSafeArea()
                .onTapGesture(perform: onDismiss)

            VStack(spacing: 0) {
                HStack {
                    Text(title)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(palette.textPrimary)
                    Spacer()
                    Button(action: onDismiss) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 22))
                            .foregroundStyle(palette.textTertiary)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 14)

                Divider().opacity(0.25)

                content()
            }
            .frame(maxWidth: 460)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(palette.modalBg)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .stroke(palette.cardStroke, lineWidth: 1)
            )
            .padding(20)
        }
    }
}

/// 添加歌曲到歌单弹窗
struct PlaylistPickerModal: View {
    let song: Song
    let app: AppRuntime
    let onDismiss: () -> Void

    @State private var newName = ""
    @Environment(\.munePalette) private var palette

    var body: some View {
        MuneCenteredModal(title: "添加到歌单", onDismiss: onDismiss) {
            VStack(spacing: 12) {
                HStack(spacing: 8) {
                    TextField("新建本地歌单名称", text: $newName)
                        .textFieldStyle(.roundedBorder)
                    Button("创建并加入") {
                        let title = newName.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !title.isEmpty else { return }
                        app.createLocalPlaylist(title: title)
                        if let created = app.localPlaylists.first {
                            app.addSong(song, toPlaylistId: created.id)
                        }
                        onDismiss()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(palette.accent)
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)

                ScrollView {
                    LazyVStack(spacing: 6) {
                        Button {
                            if !app.isLiked(song) { app.toggleLike(song) }
                            onDismiss()
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "heart.fill")
                                    .foregroundStyle(palette.accent)
                                    .frame(width: 36, height: 36)
                                    .background(RoundedRectangle(cornerRadius: 8).fill(palette.accentSoft))
                                Text("我喜欢的音乐")
                                    .foregroundStyle(palette.textPrimary)
                                Spacer()
                                Text("\(app.likedSongs.count) 首")
                                    .font(.caption)
                                    .foregroundStyle(palette.textSecondary)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                        }
                        .buttonStyle(.plain)

                        ForEach(app.localPlaylists) { pl in
                            Button {
                                app.addSong(song, toPlaylistId: pl.id)
                                onDismiss()
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "music.note.list")
                                        .foregroundStyle(palette.textSecondary)
                                        .frame(width: 36, height: 36)
                                        .background(RoundedRectangle(cornerRadius: 8).fill(palette.surfaceElevated))
                                    Text(pl.title)
                                        .foregroundStyle(palette.textPrimary)
                                    Spacer()
                                    Text("\(pl.songs.count) 首")
                                        .font(.caption)
                                        .foregroundStyle(palette.textSecondary)
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 8)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.bottom, 14)
                }
                .frame(maxHeight: 280)
            }
        }
    }
}

/// 推荐口味与歌单参考/去重设置弹窗
struct TasteSettingsModal: View {
    let app: AppRuntime
    let onDismiss: () -> Void

    @State private var draft: TastePreferenceConfig
    @Environment(\.munePalette) private var palette

    init(app: AppRuntime, onDismiss: @escaping () -> Void) {
        self.app = app
        self.onDismiss = onDismiss
        _draft = State(initialValue: app.tasteConfig)
    }

    var body: some View {
        MuneCenteredModal(title: "推荐口味与歌单设置", onDismiss: onDismiss) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("数据源权重")
                        .font(.subheadline.bold())
                        .foregroundStyle(palette.textSecondary)
                    Toggle("参考本地「我喜欢」", isOn: $draft.includeLocalLiked)
                    Toggle("过滤已红心歌曲（去重）", isOn: $draft.dedupLocalLiked)
                    Toggle("参考听歌统计高频艺人", isOn: $draft.useListeningStats)

                    if !app.localPlaylists.isEmpty {
                        Divider().opacity(0.25)
                        Text("本地歌单逐个控制（参考 / 去重）")
                            .font(.subheadline.bold())
                            .foregroundStyle(palette.textSecondary)
                        ForEach(app.localPlaylists) { pl in
                            HStack {
                                Text(pl.title)
                                    .font(.subheadline)
                                    .foregroundStyle(palette.textPrimary)
                                    .lineLimit(1)
                                Spacer()
                                Toggle("参考", isOn: Binding(
                                    get: {
                                        draft.localPlaylistSeedMode == "all" ||
                                            (draft.localPlaylistSeedMode == "selected" && draft.selectedLocalSeedPlaylistIds.contains(pl.id))
                                    },
                                    set: { on in
                                        draft.localPlaylistSeedMode = "selected"
                                        var set = Set(draft.selectedLocalSeedPlaylistIds)
                                        if on { set.insert(pl.id) } else { set.remove(pl.id) }
                                        draft.selectedLocalSeedPlaylistIds = Array(set)
                                    }
                                ))
                                .labelsHidden()
                                .tint(palette.accent)
                            }
                        }
                    }

                    HStack(spacing: 10) {
                        Button("恢复默认") {
                            draft = TastePreferenceConfig()
                        }
                        .buttonStyle(.bordered)
                        Spacer()
                        Button("保存生效") {
                            app.saveTasteConfig(draft)
                            app.showToast("已保存推荐口味设置")
                            onDismiss()
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(palette.accent)
                    }
                    .padding(.top, 8)
                }
                .padding(18)
            }
            .frame(maxHeight: 420)
        }
    }
}

/// 不感兴趣歌曲管理弹窗
struct DislikedSongsModal: View {
    let app: AppRuntime
    let onDismiss: () -> Void

    @Environment(\.munePalette) private var palette

    var body: some View {
        MuneCenteredModal(title: "不感兴趣的歌曲", onDismiss: onDismiss) {
            if app.dislikedSongs.isEmpty {
                Text("暂无屏蔽记录")
                    .foregroundStyle(palette.textSecondary)
                    .padding(32)
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(app.dislikedSongs) { item in
                            HStack(spacing: 10) {
                                MuneArtwork(urlString: item.coverUrl, size: 40, cornerRadius: 8)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.title)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(palette.textPrimary)
                                        .lineLimit(1)
                                    Text(item.artists.joined(separator: " / "))
                                        .font(.caption)
                                        .foregroundStyle(palette.textSecondary)
                                        .lineLimit(1)
                                }
                                Spacer()
                                Button("恢复") {
                                    app.restoreDisliked(key: item.key)
                                }
                                .font(.caption.weight(.semibold))
                                .buttonStyle(.bordered)
                            }
                            .padding(.horizontal, 16)
                        }
                    }
                    .padding(.vertical, 12)
                }
                .frame(maxHeight: 360)
            }
        }
    }
}

/// 交互式换源弹窗
struct SourceSwitcherModal: View {
    let player: PlayerController
    let onDismiss: () -> Void

    @State private var loading = true
    @State private var candidates: [AudioCandidate] = []
    @State private var switchingId: String? = nil
    @Environment(\.munePalette) private var palette

    var body: some View {
        MuneCenteredModal(title: "切换播放音源", onDismiss: onDismiss) {
            if loading {
                VStack(spacing: 12) {
                    ProgressView()
                    Text("正在搜索全平台可用音源…")
                        .font(.subheadline)
                        .foregroundStyle(palette.textSecondary)
                }
                .padding(36)
            } else if candidates.isEmpty {
                Text("未找到其他可用候选源")
                    .foregroundStyle(palette.textSecondary)
                    .padding(36)
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(candidates) { c in
                            Button {
                                switchingId = c.id
                                Task {
                                    let ok = await player.switchToCandidate(c)
                                    await MainActor.run {
                                        switchingId = nil
                                        if ok { onDismiss() }
                                    }
                                }
                            } label: {
                                HStack(spacing: 10) {
                                    VStack(alignment: .leading, spacing: 3) {
                                        HStack(spacing: 6) {
                                            Text(c.sourceLabel)
                                                .font(.subheadline.weight(.semibold))
                                                .foregroundStyle(palette.textPrimary)
                                            Text("匹配 \(c.matchScore)%")
                                                .font(.caption2.bold())
                                                .foregroundStyle(c.matchScore >= 90 ? palette.success : palette.accent)
                                        }
                                        Text("\(c.song.title) · \(c.song.artistText)")
                                            .font(.caption)
                                            .foregroundStyle(palette.textSecondary)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    if switchingId == c.id {
                                        ProgressView().scaleEffect(0.8)
                                    } else {
                                        Image(systemName: "arrow.triangle.swap")
                                            .foregroundStyle(palette.accent)
                                    }
                                }
                                .padding(12)
                                .background(RoundedRectangle(cornerRadius: 12).fill(palette.surfaceElevated))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(16)
                }
                .frame(maxHeight: 380)
            }
        }
        .task {
            candidates = await player.findCandidatesForCurrent()
            loading = false
        }
    }
}

/// 平台扫码 / 网页登录弹窗
struct LoginModal: View {
    let provider: String
    let app: AppRuntime
    let onDismiss: () -> Void

    @State private var statusText = "请选择登录方式"
    @State private var qrImage: UIImage? = nil
    @State private var qrKey: String? = nil
    @State private var pollTask: Task<Void, Never>? = nil
    @Environment(\.munePalette) private var palette

    var body: some View {
        let plat = app.pluginManager.platform(for: provider)
        MuneCenteredModal(title: "登录 \(PlatformBrandHelper.displayName(for: provider))", onDismiss: {
            pollTask?.cancel()
            onDismiss()
        }) {
            VStack(spacing: 14) {
                if let img = qrImage {
                    Image(uiImage: img)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 190, height: 190)
                        .background(Color.white)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                }

                Text(statusText)
                    .font(.subheadline)
                    .foregroundStyle(palette.textSecondary)
                    .multilineTextAlignment(.center)

                HStack(spacing: 10) {
                    if plat?.hasMember("auth@1", "createQr") == true {
                        Button("扫码登录") { startQr(plat!) }
                            .buttonStyle(.borderedProminent)
                            .tint(palette.accent)
                    }
                    if plat?.hasMember("auth@1", "webLogin") == true || plat?.hasMember("auth@1", "login") == true {
                        Button("网页登录") { startWeb(plat!) }
                            .buttonStyle(.bordered)
                    }
                }
            }
            .padding(24)
        }
    }

    private func startQr(_ plat: ScriptPlatform) {
        pollTask?.cancel()
        statusText = "正在获取二维码…"
        Task {
            do {
                let qr = try await plat.createQr()
                if let data = Data(base64Encoded: qr.imageBase64.replacingOccurrences(of: "data:image/png;base64,", with: "")),
                   let img = UIImage(data: data) {
                    await MainActor.run {
                        self.qrImage = img
                        self.qrKey = qr.key
                        self.statusText = qr.prompt.isEmpty ? "请使用对应 App 扫码确认" : qr.prompt
                    }
                }
                pollTask = Task {
                    while !Task.isCancelled {
                        try? await Task.sleep(nanoseconds: 2_500_000_000)
                        let res = await plat.checkLogin(key: qr.key)
                        if res.status == "authorized" || res.status == "success", let creds = res.credentials {
                            let prof = await plat.getProfile(credentials: creds)
                            let json = PluginRuntime.toJsonString(creds)
                            await MainActor.run {
                                app.saveAccount(AccountRecord(
                                    provider: provider,
                                    nickname: prof?.nickname ?? res.nickname ?? PlatformBrandHelper.displayName(for: provider),
                                    avatarUrl: prof?.avatarUrl ?? "",
                                    userId: prof?.userId ?? "",
                                    credentialsJson: json,
                                    updatedAt: Int64(Date().timeIntervalSince1970 * 1000)
                                ))
                                app.showToast("登录成功")
                                onDismiss()
                            }
                            return
                        } else if res.status == "expired" || res.status == "error" {
                            await MainActor.run { self.statusText = res.message ?? "二维码已过期，请重试" }
                            return
                        }
                    }
                }
            } catch {
                await MainActor.run { self.statusText = "获取二维码失败：\(error.localizedDescription)" }
            }
        }
    }

    private func startWeb(_ plat: ScriptPlatform) {
        statusText = "正在打开网页登录…"
        Task {
            do {
                let res = try await plat.webLogin()
                let prof = await plat.getProfile(credentials: res.credentials)
                let json = PluginRuntime.toJsonString(res.credentials)
                await MainActor.run {
                    app.saveAccount(AccountRecord(
                        provider: provider,
                        nickname: prof?.nickname ?? res.nickname ?? PlatformBrandHelper.displayName(for: provider),
                        avatarUrl: prof?.avatarUrl ?? "",
                        userId: prof?.userId ?? "",
                        credentialsJson: json,
                        updatedAt: Int64(Date().timeIntervalSince1970 * 1000)
                    ))
                    app.showToast("登录成功")
                    onDismiss()
                }
            } catch {
                await MainActor.run { self.statusText = "网页登录未完成：\(error.localizedDescription)" }
            }
        }
    }
}

/// 内嵌 WKWebView 网页登录 Sheet（自动抓取并回传 Cookie）
struct WebLoginSheet: View {
    let request: WebSessionRequest
    let onDismiss: () -> Void

    @State private var finished = false

    var body: some View {
        NavigationStack {
            WebLoginViewRepresentable(request: request) { cookies, finalUrl in
                guard !finished else { return }
                finished = true
                request.onDone(cookies, finalUrl, false)
                onDismiss()
            }
            .navigationTitle(request.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        if !finished {
                            finished = true
                            request.onDone([], request.url, true)
                        }
                        onDismiss()
                    }
                }
            }
        }
    }
}

private struct WebLoginViewRepresentable: UIViewRepresentable {
    let request: WebSessionRequest
    let onMatched: (_ cookies: [(name: String, value: String, domain: String)], _ finalUrl: String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(request: request, onMatched: onMatched) }

    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .default()
        let wv = WKWebView(frame: .zero, configuration: cfg)
        if let ua = request.userAgent, !ua.isEmpty { wv.customUserAgent = ua }
        wv.navigationDelegate = context.coordinator
        if let url = URL(string: request.url) {
            wv.load(URLRequest(url: url))
        }
        return wv
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        let request: WebSessionRequest
        let onMatched: ([(name: String, value: String, domain: String)], String) -> Void
        private var done = false

        init(request: WebSessionRequest, onMatched: @escaping ([(name: String, value: String, domain: String)], String) -> Void) {
            self.request = request
            self.onMatched = onMatched
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            guard !done else { return }
            let urlStr = webView.url?.absoluteString ?? ""
            webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { [weak self] all in
                guard let self = self, !self.done else { return }
                let filtered = all.filter { c in
                    guard !self.request.cookieDomains.isEmpty else { return true }
                    let cd = CookieJar.normalizeDomain(c.domain)
                    return self.request.cookieDomains.contains { CookieJar.domainMatches(host: cd, cookieDomain: CookieJar.normalizeDomain($0)) }
                }
                let hitUrl = self.request.finishUrlPrefixes.contains { urlStr.hasPrefix($0) || urlStr.contains($0) }
                let hitCookie = !self.request.finishCookies.isEmpty && self.request.finishCookies.allSatisfy { target in
                    filtered.contains { $0.name == target && !$0.value.isEmpty }
                }
                if hitUrl || hitCookie {
                    self.done = true
                    let tuples = filtered.map { (name: $0.name, value: $0.value, domain: $0.domain) }
                    DispatchQueue.main.async { self.onMatched(tuples, urlStr) }
                }
            }
        }
    }
}
