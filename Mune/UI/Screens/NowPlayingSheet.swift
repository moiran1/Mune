import SwiftUI

struct NowPlayingSheet: View {
    let app: AppRuntime
    let isWide: Bool
    let onDismiss: () -> Void

    @State private var showLyrics = false
    @State private var showSourceSwitcher = false
    @State private var showQueueDrawer = false
    @State private var showExtrasDrawer = false
    @State private var showSleepMenu = false
    @State private var showQualityMenu = false
    @State private var showLyricSettings = false
    @State private var extrasTab = 0 // 0 评论 / 1 相似
    @State private var draggingProgress: Double? = nil

    var body: some View {
        let player: PlayerController = app.player
        let ui = player.ui
        let song = ui.currentSong

        ZStack {
            // 流光背景铺满整块物理屏幕（穿透上下安全区，彻底消除黑边）
            FluidAmbientBackground(
                coverUrl: song?.coverUrl,
                fallbackAccent: Color(hex: 0xFA3F59),
                isPlaying: ui.isPlaying
            )
            .ignoresSafeArea()

            VStack(spacing: 0) {
                // 顶部居中拖拽条（对齐 Coda 原版，支持下拉关闭）
                Capsule()
                    .fill(Color.white.opacity(0.38))
                    .frame(width: 44, height: 4.5)
                    .padding(.top, 8)
                    .padding(.bottom, 4)

                // 顶栏
                HStack(spacing: 12) {
                    Button(action: onDismiss) {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 38, height: 38)
                            .background(Circle().fill(Color.white.opacity(0.14)))
                    }
                    .buttonStyle(.plain)

                    Spacer()

                    if let song = song {
                        VStack(spacing: 2) {
                            Text(song.title)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                            HStack(spacing: 5) {
                                MunePlatformBadge(provider: song.provider)
                                if !ui.activeSourceLabel.isEmpty {
                                    Text(ui.activeSourceLabel)
                                        .font(.caption2)
                                        .foregroundStyle(ui.activeIsTrial ? Color.orange : Color.white.opacity(0.78))
                                }
                                if !ui.activeFormatBadge.isEmpty {
                                    Text(ui.activeFormatBadge)
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(Capsule().fill(Color.white.opacity(0.18)))
                                }
                            }
                        }
                    }

                    Spacer()

                    Button {
                        showSourceSwitcher = true
                    } label: {
                        Image(systemName: "arrow.triangle.swap")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 38, height: 38)
                            .background(Circle().fill(Color.white.opacity(0.14)))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 18)
                .padding(.top, 4)
                .padding(.bottom, 8)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 12)
                        .onEnded { val in
                            if val.translation.height > 70 {
                                onDismiss()
                            }
                        }
                )

                // 主内容区
                if isWide {
                    HStack(spacing: 28) {
                        coverOrVinylSection(song: song, size: 300)
                            .frame(maxWidth: .infinity)
                        lyricsSection(player: player)
                            .frame(maxWidth: .infinity)
                    }
                    .padding(.horizontal, 36)
                    .frame(maxHeight: .infinity)
                } else {
                    Group {
                        if showLyrics {
                            lyricsSection(player: player)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    withAnimation(.easeInOut(duration: 0.22)) { showLyrics = false }
                                }
                        } else {
                            VStack(spacing: 18) {
                                Spacer(minLength: 8)
                                coverOrVinylSection(song: song, size: 280)
                                    .onTapGesture {
                                        withAnimation(.easeInOut(duration: 0.22)) { showLyrics = true }
                                    }
                                if let song = song {
                                    trackMetaRow(song: song)
                                        .padding(.horizontal, 26)
                                }
                                Text("点击封面或唱片切换歌词")
                                    .font(.caption2)
                                    .foregroundStyle(Color.white.opacity(0.45))
                                Spacer(minLength: 8)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }

                // 紧凑底控舱
                VStack(spacing: 12) {
                    if !ui.errorMessage.isEmpty && ui.status == .error {
                        Text(ui.errorMessage)
                            .font(.caption)
                            .foregroundStyle(Color(hex: 0xFCA5A5))
                            .lineLimit(2)
                    }

                    // 独立进度条子视图
                    PlaybackSliderBar(
                        progress: player.progress,
                        draggingValue: $draggingProgress,
                        onCommitSeek: { ms in player.seek(toMs: ms) }
                    )
                    .padding(.horizontal, 24)

                    // 主播控按钮行
                    HStack(spacing: 28) {
                        Button {
                            player.cyclePlayMode()
                        } label: {
                            Image(systemName: ui.playMode.systemImage)
                                .font(.system(size: 19))
                                .foregroundStyle(ui.playMode == .sequential ? Color.white.opacity(0.75) : Color(hex: 0xFA3F59))
                        }
                        .buttonStyle(.plain)

                        Button {
                            player.previous()
                        } label: {
                            Image(systemName: "backward.fill")
                                .font(.system(size: 26))
                                .foregroundStyle(.white)
                        }
                        .buttonStyle(.plain)

                        Button {
                            player.togglePlayPause()
                        } label: {
                            ZStack {
                                Circle()
                                    .fill(Color.white)
                                    .frame(width: 56, height: 56)
                                if ui.status == .loading {
                                    ProgressView().tint(.black)
                                } else {
                                    Image(systemName: ui.isPlaying ? "pause.fill" : "play.fill")
                                        .font(.system(size: 24, weight: .bold))
                                        .foregroundStyle(.black)
                                        .offset(x: ui.isPlaying ? 0 : 1.5)
                                }
                            }
                        }
                        .buttonStyle(.plain)

                        Button {
                            player.next(userInitiated: true)
                        } label: {
                            Image(systemName: "forward.fill")
                                .font(.system(size: 26))
                                .foregroundStyle(.white)
                        }
                        .buttonStyle(.plain)

                        Button {
                            showQueueDrawer = true
                        } label: {
                            Image(systemName: "list.bullet")
                                .font(.system(size: 20))
                                .foregroundStyle(.white.opacity(0.85))
                        }
                        .buttonStyle(.plain)
                    }

                    // 辅助工具行
                    HStack(spacing: 18) {
                        Button {
                            app.toggleVinylMode()
                        } label: {
                            Image(systemName: app.vinylMode ? "opticaldisc.fill" : "opticaldisc")
                                .foregroundStyle(app.vinylMode ? Color(hex: 0xFA3F59) : Color.white.opacity(0.75))
                        }
                        .buttonStyle(.plain)

                        Button {
                            showQualityMenu = true
                        } label: {
                            Text(ui.desiredQuality.label.components(separatedBy: " ").first ?? "无损")
                                .font(.caption2.bold())
                                .foregroundStyle(.white)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Capsule().stroke(Color.white.opacity(0.4), lineWidth: 1))
                        }
                        .buttonStyle(.plain)

                        Button {
                            PiPLyricController.shared.toggle(player: player, showTranslation: app.showLyricTranslation)
                        } label: {
                            Image(systemName: PiPLyricController.shared.isActive ? "pip.exit" : "pip.enter")
                                .foregroundStyle(PiPLyricController.shared.isActive ? Color(hex: 0xFA3F59) : Color.white.opacity(0.75))
                        }
                        .buttonStyle(.plain)

                        AirPlayRouteButton()
                            .frame(width: 22, height: 22)

                        Button {
                            player.loadExtrasForCurrent()
                            showExtrasDrawer = true
                        } label: {
                            Image(systemName: "bubble.left.and.text.bubble.right")
                                .foregroundStyle(.white.opacity(0.75))
                        }
                        .buttonStyle(.plain)

                        Button {
                            showLyricSettings = true
                        } label: {
                            Image(systemName: "text.alignleft")
                                .foregroundStyle(.white.opacity(0.75))
                        }
                        .buttonStyle(.plain)

                        Button {
                            showSleepMenu = true
                        } label: {
                            Image(systemName: ui.sleepTimerRemainingSec > 0 ? "timer.circle.fill" : "timer")
                                .foregroundStyle(ui.sleepTimerRemainingSec > 0 ? Color(hex: 0xFA3F59) : Color.white.opacity(0.75))
                        }
                        .buttonStyle(.plain)

                        if let song = song {
                            Button {
                                app.downloadSong(song)
                            } label: {
                                Image(systemName: "arrow.down.to.line")
                                    .foregroundStyle(.white.opacity(0.75))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .font(.system(size: 16))
                    .padding(.top, 2)
                }
                .padding(.bottom, 18)
                .padding(.top, 6)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if showSourceSwitcher {
                SourceSwitcherModal(app: app, player: player) { showSourceSwitcher = false }
                    .zIndex(20)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .preferredColorScheme(.dark)
        .onChange(of: song?.stableKey) { _, _ in
            draggingProgress = nil
        }
        .sheet(isPresented: $showQueueDrawer) {
            QueueDrawerSheet(app: app)
        }
        .sheet(isPresented: $showExtrasDrawer) {
            ExtrasDrawerSheet(player: player, selectedTab: $extrasTab)
        }
        .sheet(isPresented: $showLyricSettings) {
            LyricSettingsSheet(app: app)
        }
        .confirmationDialog("音质与倍速设置", isPresented: $showQualityMenu) {
            ForEach(AudioQuality.allCases) { q in
                Button(q.label + (ui.desiredQuality == q ? " ✓" : "")) {
                    player.setDesiredQuality(q)
                }
            }
            ForEach([0.75, 1.0, 1.25, 1.5, 2.0], id: \.self) { sp in
                Button("倍速 \(String(format: "%.2g", sp))x") {
                    player.setPlaybackSpeed(Float(sp))
                }
            }
            Button("取消", role: .cancel) {}
        }
        .confirmationDialog("睡眠定时器", isPresented: $showSleepMenu) {
            Button("关闭定时") { player.startSleepTimer(minutes: 0) }
            ForEach([15, 30, 45, 60, 90], id: \.self) { m in
                Button("\(m) 分钟后暂停") { player.startSleepTimer(minutes: m) }
            }
            Button("取消", role: .cancel) {}
        }
    }

    private func coverOrVinylSection(song: Song?, size: CGFloat) -> some View {
        Group {
            if app.vinylMode {
                VinylDiscView(coverUrl: song?.coverUrl, isPlaying: app.player.ui.isPlaying, size: size)
            } else {
                MuneArtwork(urlString: song?.coverUrl, size: size, cornerRadius: 22)
                    .shadow(color: .black.opacity(0.45), radius: 26, y: 12)
                    .scaleEffect(app.player.ui.isPlaying ? 1.0 : 0.94)
                    .animation(.spring(response: 0.38, dampingFraction: 0.78), value: app.player.ui.isPlaying)
            }
        }
    }

    private func trackMetaRow(song: Song) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(song.title)
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Button {
                    if let first = song.artists.first, let id = first.id, !id.isEmpty {
                        app.showNowPlaying = false
                        app.pushDetail(.artist(Artist(id: id, provider: song.provider, name: first.name, coverUrl: first.coverUrl)))
                    }
                } label: {
                    Text(song.artistText.isEmpty ? "未知歌手" : song.artistText)
                        .font(.system(size: 15))
                        .foregroundStyle(Color.white.opacity(0.75))
                        .lineLimit(1)
                }
                .buttonStyle(.plain)
            }
            Spacer()
            Button {
                app.toggleLike(song)
            } label: {
                Image(systemName: app.isLiked(song) ? "heart.fill" : "heart")
                    .font(.system(size: 24))
                    .foregroundStyle(app.isLiked(song) ? Color(hex: 0xFA3F59) : Color.white.opacity(0.8))
            }
            .buttonStyle(.plain)

            Button {
                app.playlistPickerSong = song
            } label: {
                Image(systemName: "plus.circle")
                    .font(.system(size: 22))
                    .foregroundStyle(Color.white.opacity(0.8))
            }
            .buttonStyle(.plain)
            .padding(.leading, 8)
        }
    }

    private func lyricsSection(player: PlayerController) -> some View {
        LyricScrollView(
            lines: player.ui.lyricLines,
            progress: player.progress,
            showTranslation: app.showLyricTranslation,
            showRomanization: app.showLyricRomanization,
            onSeek: { ms in player.seek(toMs: ms) }
        )
    }
}

private struct PlaybackSliderBar: View {
    let progress: PlayerProgressState
    @Binding var draggingValue: Double?
    let onCommitSeek: (Int64) -> Void

    var body: some View {
        let total = max(Int64(1), progress.durationMs)
        let current = draggingValue ?? Double(min(progress.positionMs, total))
        let ratio = PlaybackSliderMath.fraction(positionMs: Int64(current), durationMs: total)
        let isDragging = draggingValue != nil

        VStack(spacing: 4) {
            GeometryReader { geo in
                let width = max(1, geo.size.width)
                let trackHeight: CGFloat = isDragging ? 7 : 4.5
                let knobSize: CGFloat = isDragging ? 18 : 13
                let thumbX = min(max(0, width * ratio), width)

                ZStack(alignment: .leading) {
                    // 背景轨道
                    Capsule()
                        .fill(Color.white.opacity(0.22))
                        .frame(height: trackHeight)

                    // 缓冲进度
                    Capsule()
                        .fill(Color.white.opacity(0.35))
                        .frame(width: max(0, width * min(1, max(0, progress.bufferedFraction))), height: trackHeight)

                    // 已播放进度
                    Capsule()
                        .fill(Color.white)
                        .frame(width: thumbX, height: trackHeight)

                    // 拖拽指示圆点
                    Circle()
                        .fill(Color.white)
                        .frame(width: knobSize, height: knobSize)
                        .shadow(color: Color.black.opacity(0.35), radius: 4, y: 1)
                        .offset(x: max(0, min(width - knobSize, thumbX - knobSize / 2)))
                }
                .frame(height: 36)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            let ms = PlaybackSliderMath.msForLocation(x: Double(value.location.x), width: Double(width), durationMs: total)
                            draggingValue = Double(ms)
                        }
                        .onEnded { value in
                            let ms = PlaybackSliderMath.msForLocation(x: Double(value.location.x), width: Double(width), durationMs: total)
                            draggingValue = nil
                            onCommitSeek(ms)
                        }
                )
            }
            .frame(height: 36)

            HStack {
                Text(TimeFormatHelper.formatMs(Int64(current)))
                Spacer()
                if progress.isBuffering {
                    Text("缓冲中…")
                }
                Spacer()
                Text(TimeFormatHelper.formatMs(progress.durationMs))
            }
            .font(.caption2.monospacedDigit())
            .foregroundStyle(Color.white.opacity(0.68))
        }
    }
}

private struct LyricScrollView: View {
    let lines: [TimedLyricLine]
    let progress: PlayerProgressState
    let showTranslation: Bool
    let showRomanization: Bool
    let onSeek: (Int64) -> Void

    var body: some View {
        let activeIdx = LyricClock.activeLineIndex(in: lines, positionMs: progress.lyricPositionMs)

        if lines.isEmpty {
            VStack(spacing: 10) {
                Image(systemName: "text.quote")
                    .font(.largeTitle)
                    .foregroundStyle(Color.white.opacity(0.4))
                Text("暂无同步歌词")
                    .foregroundStyle(Color.white.opacity(0.6))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollViewReader { proxy in
                ScrollView(showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 18) {
                        Spacer().frame(height: 80)
                        // 前奏呼吸等待指示点（距首句 > 4s 时显示）
                        if let first = lines.first, first.startMs > 4_000, progress.lyricPositionMs < first.startMs - 500 {
                            InterludeDotsView(isActive: true)
                                .padding(.bottom, 6)
                        }
                        ForEach(Array(lines.enumerated()), id: \.offset) { idx, line in
                            let isActive = idx == activeIdx
                            let isPastLineEnd = isActive && progress.lyricPositionMs > line.endMs + 400
                            let isOpposite = line.isOppositeAgent
                            let hAlign: HorizontalAlignment = isOpposite ? .trailing : .leading
                            let tAlign: TextAlignment = isOpposite ? .trailing : .leading
                            let fAlign: Alignment = isOpposite ? .trailing : .leading

                            Button {
                                onSeek(line.startMs)
                            } label: {
                                VStack(alignment: hAlign, spacing: 5) {
                                    if isActive && !line.words.isEmpty {
                                        Text(buildWordHighlight(line: line, positionMs: progress.lyricPositionMs))
                                            .font(.system(size: 26, weight: .bold))
                                            .opacity(isPastLineEnd ? 0.56 : 1.0)
                                            .multilineTextAlignment(tAlign)
                                            .shadow(color: isPastLineEnd ? .clear : .white.opacity(0.32), radius: isPastLineEnd ? 0 : 9)
                                    } else {
                                        Text(line.text)
                                            .font(.system(size: isActive ? 26 : 19, weight: isActive ? .bold : .semibold))
                                            .foregroundStyle(isActive ? Color.white.opacity(isPastLineEnd ? 0.52 : 1.0) : Color.white.opacity(0.38))
                                            .multilineTextAlignment(tAlign)
                                            .shadow(color: (isActive && !isPastLineEnd) ? .white.opacity(0.24) : .clear, radius: (isActive && !isPastLineEnd) ? 8 : 0)
                                    }
                                    if showRomanization, let roma = line.romanization, !roma.isEmpty {
                                        Text(roma)
                                            .font(.caption)
                                            .foregroundStyle(isActive ? Color.white.opacity(isPastLineEnd ? 0.45 : 0.75) : Color.white.opacity(0.30))
                                            .multilineTextAlignment(tAlign)
                                    }
                                    if showTranslation, let trans = line.translation, !trans.isEmpty {
                                        Text(trans)
                                            .font(.system(size: isActive ? 15 : 13.5, weight: .medium))
                                            .foregroundStyle(isActive ? Color.white.opacity(isPastLineEnd ? 0.50 : 0.84) : Color.white.opacity(0.34))
                                            .multilineTextAlignment(tAlign)
                                    }
                                    // 间奏呼吸等待点（与下一句间隔 > 4s 且当前句已结束）
                                    if idx + 1 < lines.count,
                                       lines[idx + 1].startMs - line.endMs > 4_000,
                                       progress.lyricPositionMs >= line.endMs,
                                       progress.lyricPositionMs < lines[idx + 1].startMs - 500 {
                                        InterludeDotsView(isActive: true)
                                            .padding(.top, 8)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: fAlign)
                                .padding(.vertical, 2)
                            }
                            .buttonStyle(.plain)
                            .id(idx)
                        }
                        Spacer().frame(height: 160)
                    }
                    .padding(.horizontal, 24)
                }
                .mask(
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0.0),
                            .init(color: .black, location: 0.08),
                            .init(color: .black, location: 0.88),
                            .init(color: .clear, location: 1.0)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .onChange(of: activeIdx) { _, newIdx in
                    guard newIdx >= 0 && newIdx < lines.count else { return }
                    withAnimation(.easeInOut(duration: 0.3)) {
                        proxy.scrollTo(newIdx, anchor: .center)
                    }
                }
            }
        }
    }

    private func buildWordHighlight(line: TimedLyricLine, positionMs: Int64) -> AttributedString {
        var result = AttributedString()
        for word in line.words {
            var seg = AttributedString(word.text)
            let endMs = word.startMs + max(1, word.durationMs)
            if positionMs >= endMs {
                seg.foregroundColor = .white
            } else if positionMs >= word.startMs {
                let frac = min(1.0, max(0.0, Double(positionMs - word.startMs) / Double(max(1, word.durationMs))))
                seg.foregroundColor = Color.white.opacity(0.45 + 0.55 * frac)
            } else {
                seg.foregroundColor = Color.white.opacity(0.42)
            }
            result.append(seg)
        }
        return result
    }
}

private struct InterludeDotsView: View {
    let isActive: Bool
    @State private var pulse = false

    var body: some View {
        HStack(spacing: 7) {
            ForEach(0..<3, id: \.self) { i in
                Circle()
                    .fill(Color.white.opacity(pulse ? 0.85 : 0.28))
                    .frame(width: 8, height: 8)
                    .scaleEffect(pulse ? 1.15 : 0.82)
                    .animation(
                        .easeInOut(duration: 0.75)
                            .repeatForever(autoreverses: true)
                            .delay(Double(i) * 0.2),
                        value: pulse
                    )
            }
        }
        .onAppear {
            if isActive { pulse = true }
        }
    }
}

private struct QueueDrawerSheet: View {
    let app: AppRuntime
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let ui = app.player.ui
        NavigationStack {
            List {
                ForEach(Array(ui.queue.enumerated()), id: \.element.stableKey) { idx, song in
                    HStack(spacing: 12) {
                        MuneArtwork(urlString: song.coverUrl, size: 40, cornerRadius: 8)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(song.title)
                                .font(.subheadline.weight(idx == ui.currentIndex ? .bold : .regular))
                                .foregroundStyle(idx == ui.currentIndex ? Color(hex: 0xFA3F59) : .primary)
                                .lineLimit(1)
                            Text(song.artistText)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                        Button {
                            app.player.removeQueueItem(at: idx)
                        } label: {
                            Image(systemName: "xmark")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        app.player.playQueue(ui.queue, startIndex: idx)
                    }
                }
                .onMove { from, to in
                    app.player.moveQueueItem(from: from, to: to)
                }
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle("播放队列（\(ui.queue.count)）")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("清空") { app.player.clearQueue() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}

private struct ExtrasDrawerSheet: View {
    let player: PlayerController
    @Binding var selectedTab: Int
    @State private var commentProviderId: String = ""
    @State private var switchedHot: [SongComment] = []
    @State private var switchedLatest: [SongComment] = []
    @State private var loadingComments = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let commentPlats = player.availableCommentProviders()
        let curSongProvider = player.ui.currentSong?.provider ?? ""
        let activeProvider = commentProviderId.isEmpty ? curSongProvider : commentProviderId

        NavigationStack {
            VStack(spacing: 0) {
                Picker("", selection: $selectedTab) {
                    Text("热门评论").tag(0)
                    Text("相似歌曲").tag(1)
                }
                .pickerStyle(.segmented)
                .padding()

                if selectedTab == 0 && commentPlats.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(commentPlats, id: \.sourceId) { plat in
                                let active = activeProvider == plat.sourceId
                                Button {
                                    commentProviderId = plat.sourceId
                                    loadSwitchedComments(providerId: plat.sourceId)
                                } label: {
                                    Text(PlatformBrandHelper.shortName(for: plat.sourceId))
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(active ? Color.white : Color.primary)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 6)
                                        .background(Capsule().fill(active ? Color(hex: 0xFA3F59) : Color.secondary.opacity(0.18)))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal)
                        .padding(.bottom, 8)
                    }
                }

                List {
                    if selectedTab == 0 {
                        let list: [SongComment] = {
                            if activeProvider == curSongProvider {
                                return player.ui.commentsHot.isEmpty ? player.ui.commentsLatest : player.ui.commentsHot
                            }
                            return switchedHot.isEmpty ? switchedLatest : switchedHot
                        }()
                        if loadingComments {
                            ProgressView("正在跨平台加载评论…")
                        } else if list.isEmpty {
                            Text("该平台暂无评论").foregroundStyle(.secondary)
                        } else {
                            ForEach(list) { c in
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack {
                                        Text(c.author).font(.caption.bold())
                                        Spacer()
                                        Text("♥ \(c.likedCount)").font(.caption2).foregroundStyle(.secondary)
                                    }
                                    Text(c.content).font(.subheadline)
                                }
                                .padding(.vertical, 4)
                            }
                        }
                    } else {
                        if player.ui.similarSongs.isEmpty {
                            Text("暂无相似推荐").foregroundStyle(.secondary)
                        } else {
                            ForEach(player.ui.similarSongs) { s in
                                Button {
                                    player.playSong(s)
                                    dismiss()
                                } label: {
                                    HStack {
                                        MuneArtwork(urlString: s.coverUrl, size: 40, cornerRadius: 8)
                                        VStack(alignment: .leading) {
                                            Text(s.title).font(.subheadline).foregroundStyle(.primary)
                                            Text(s.artistText).font(.caption).foregroundStyle(.secondary)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("歌曲详情")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }

    private func loadSwitchedComments(providerId: String) {
        guard let song = player.ui.currentSong else { return }
        if providerId == song.provider {
            loadingComments = false
            return
        }
        loadingComments = true
        Task {
            let (hot, latest) = await player.loadComments(for: song, onProvider: providerId)
            await MainActor.run {
                switchedHot = hot
                switchedLatest = latest
                loadingComments = false
            }
        }
    }
}

private struct LyricSettingsSheet: View {
    let app: AppRuntime
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("显示选项") {
                    Toggle("显示译文", isOn: Binding(get: { app.showLyricTranslation }, set: { _ in app.toggleLyricTranslation() }))
                    Toggle("显示罗马音", isOn: Binding(get: { app.showLyricRomanization }, set: { _ in app.toggleLyricRomanization() }))
                }
                Section("时间偏移微调（步进 0.1s）") {
                    HStack {
                        Button("-0.1s") { app.adjustLyricOffset(deltaMs: -100) }
                            .buttonStyle(.bordered)
                        Spacer()
                        Text(String(format: "%+.1fs", Double(app.activeLyricOffsetMs()) / 1000.0))
                            .font(.headline.monospacedDigit())
                        Spacer()
                        Button("+0.1s") { app.adjustLyricOffset(deltaMs: 100) }
                            .buttonStyle(.bordered)
                    }
                    Button("重置偏移") { app.resetLyricOffset() }
                }
            }
            .navigationTitle("歌词设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium])
    }
}
