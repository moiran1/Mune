import Foundation
import AVKit
import AVFoundation
import CoreMedia
import CoreVideo
import UIKit
import SwiftUI
import Observation

/// 零 Extension 系统级画中画（PiP）桌面悬浮逐字歌词控制器：
/// SideStore 与 LiveContainer 均可直接使用，不占额外 App ID 与 App Group。
@Observable
final class PiPLyricController: NSObject, AVPictureInPictureControllerDelegate, AVPictureInPictureSampleBufferPlaybackDelegate {
    static let shared = PiPLyricController()

    private(set) var isActive = false
    private(set) var isSupported = false

    private weak var boundPlayer: PlayerController?
    private weak var displayLayer: AVSampleBufferDisplayLayer?
    private var pipController: AVPictureInPictureController?
    private var renderTimer: Timer?
    private var lastFrameSignature = ""

    private var currentTitle = ""
    private var currentArtist = ""
    private var currentLines: [TimedLyricLine] = []
    private var currentPositionMs: Int64 = 0
    private var currentDurationMs: Int64 = 0
    private var currentIsPlaying = false
    private var showTranslation = true

    private let frameWidth = 720
    private let frameHeight = 180

    func attach(layer: AVSampleBufferDisplayLayer) {
        if displayLayer === layer { return }
        displayLayer = layer
        guard AVPictureInPictureController.isPictureInPictureSupported() else {
            isSupported = false
            return
        }
        isSupported = true
        let contentSource = AVPictureInPictureController.ContentSource(
            sampleBufferDisplayLayer: layer,
            playbackDelegate: self
        )
        let pip = AVPictureInPictureController(contentSource: contentSource)
        pip.delegate = self
        pip.canStartPictureInPictureAutomaticallyFromInline = false
        pip.setValue(1, forKey: "controlsStyle")
        self.pipController = pip
        pushFrame(force: true)
    }

    func toggle(player: PlayerController, showTranslation: Bool) {
        self.boundPlayer = player
        self.showTranslation = showTranslation
        guard let pip = pipController else {
            isSupported = false
            return
        }
        if pip.isPictureInPictureActive {
            pip.stopPictureInPicture()
        } else {
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [])
            try? AVAudioSession.sharedInstance().setActive(true)
            syncState(
                title: player.ui.currentSong?.title ?? "Mune",
                artist: player.ui.currentSong?.artistText ?? "",
                lines: player.ui.lyricLines,
                positionMs: player.progress.lyricPositionMs,
                durationMs: max(player.progress.durationMs, player.ui.currentSong?.durationMs ?? 0),
                isPlaying: player.ui.isPlaying,
                showTranslation: showTranslation
            )
            pushFrame(force: true)
            pip.startPictureInPicture()
            startRenderLoop()
        }
    }

    func stop() {
        pipController?.stopPictureInPicture()
        stopRenderLoop()
    }

    func syncState(
        title: String,
        artist: String,
        lines: [TimedLyricLine],
        positionMs: Int64,
        durationMs: Int64,
        isPlaying: Bool,
        showTranslation: Bool
    ) {
        self.currentTitle = title
        self.currentArtist = artist
        self.currentLines = lines
        self.currentPositionMs = positionMs
        self.currentDurationMs = durationMs
        self.currentIsPlaying = isPlaying
        self.showTranslation = showTranslation
        if isActive {
            pushFrame(force: false)
        }
    }

    private func startRenderLoop() {
        stopRenderLoop()
        renderTimer = Timer.scheduledTimer(withTimeInterval: 0.125, repeats: true) { [weak self] _ in
            guard let self = self, let player = self.boundPlayer else { return }
            self.syncState(
                title: player.ui.currentSong?.title ?? "Mune",
                artist: player.ui.currentSong?.artistText ?? "",
                lines: player.ui.lyricLines,
                positionMs: player.progress.lyricPositionMs,
                durationMs: max(player.progress.durationMs, player.ui.currentSong?.durationMs ?? 0),
                isPlaying: player.ui.isPlaying,
                showTranslation: self.showTranslation
            )
        }
    }

    private func stopRenderLoop() {
        renderTimer?.invalidate()
        renderTimer = nil
    }

    private func pushFrame(force: Bool) {
        guard let layer = displayLayer else { return }
        let idx = LyricClock.activeLineIndex(in: currentLines, positionMs: currentPositionMs)
        let activeLine = (idx >= 0 && idx < currentLines.count) ? currentLines[idx] : nil
        let nextLine = (idx + 1 >= 0 && idx + 1 < currentLines.count) ? currentLines[idx + 1] : nil
        let progressBucket = currentDurationMs > 0 ? Int((Double(currentPositionMs) / Double(currentDurationMs)) * 120) : 0
        let litChars = activeLine.map { line -> Int in
            if line.words.isEmpty { return -1 }
            return line.words.filter { currentPositionMs >= $0.startMs }.count
        } ?? -1
        let sig = "\(currentTitle)|\(idx)|\(litChars)|\(progressBucket)|\(currentIsPlaying ? 1 : 0)|\(showTranslation ? 1 : 0)"
        if !force && sig == lastFrameSignature { return }
        lastFrameSignature = sig

        guard let pixelBuffer = renderLyricPixelBuffer(
            title: currentTitle,
            artist: currentArtist,
            activeLine: activeLine,
            nextLine: nextLine,
            positionMs: currentPositionMs,
            durationMs: currentDurationMs
        ),
        let sampleBuffer = makeSampleBuffer(from: pixelBuffer) else { return }

        if layer.status == .failed {
            layer.flush()
        }
        layer.enqueue(sampleBuffer)
    }

    private func renderLyricPixelBuffer(
        title: String,
        artist: String,
        activeLine: TimedLyricLine?,
        nextLine: TimedLyricLine?,
        positionMs: Int64,
        durationMs: Int64
    ) -> CVPixelBuffer? {
        var pb: CVPixelBuffer?
        let attrs: [CFString: Any] = [
            kCVPixelBufferCGImageCompatibilityKey: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey: true,
            kCVPixelBufferIOSurfacePropertiesKey: [:]
        ]
        guard CVPixelBufferCreate(
            kCFAllocatorDefault,
            frameWidth,
            frameHeight,
            kCVPixelFormatType_32ARGB,
            attrs as CFDictionary,
            &pb
        ) == kCVReturnSuccess, let buffer = pb else { return nil }

        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        let bytesPerRow = CVPixelBufferGetBytesPerRow(buffer)
        guard let ctx = CGContext(
            data: base,
            width: frameWidth,
            height: frameHeight,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue
        ) else { return nil }

        let size = CGSize(width: frameWidth, height: frameHeight)
        UIGraphicsPushContext(ctx)
        defer { UIGraphicsPopContext() }

        // 翻转 UIKit 坐标系以正确绘制文本
        ctx.translateBy(x: 0, y: size.height)
        ctx.scaleBy(x: 1, y: -1)

        // 背景渐变
        let bgColors = [
            UIColor(red: 0.08, green: 0.09, blue: 0.13, alpha: 1.0).cgColor,
            UIColor(red: 0.15, green: 0.11, blue: 0.17, alpha: 1.0).cgColor
        ]
        if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: bgColors as CFArray, locations: [0, 1]) {
            ctx.drawLinearGradient(grad, start: .zero, end: CGPoint(x: size.width, y: size.height), options: [])
        } else {
            UIColor.black.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
        }

        // 顶部歌名 + 细进度条
        let header = artist.isEmpty ? title : "\(title) · \(artist)"
        let headerAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 18, weight: .semibold),
            .foregroundColor: UIColor.white.withAlphaComponent(0.65)
        ]
        let headerText = header.isEmpty ? "Mune 悬浮歌词" : header
        (headerText as NSString).draw(in: CGRect(x: 28, y: 16, width: size.width - 56, height: 26), withAttributes: headerAttrs)

        let ratio: CGFloat = durationMs > 0 ? min(1, max(0, CGFloat(positionMs) / CGFloat(durationMs))) : 0
        UIColor.white.withAlphaComponent(0.18).setFill()
        UIBezierPath(roundedRect: CGRect(x: 28, y: 46, width: size.width - 56, height: 3), cornerRadius: 1.5).fill()
        UIColor(red: 0.98, green: 0.25, blue: 0.35, alpha: 1.0).setFill()
        UIBezierPath(roundedRect: CGRect(x: 28, y: 46, width: max(6, (size.width - 56) * ratio), height: 3), cornerRadius: 1.5).fill()

        // 当前歌词（支持逐字高亮）
        let pStyle = NSMutableParagraphStyle()
        pStyle.alignment = .center
        pStyle.lineBreakMode = .byTruncatingTail

        if let line = activeLine {
            let mainAttr = NSMutableAttributedString()
            if !line.words.isEmpty {
                for word in line.words {
                    let isLit = positionMs >= word.startMs
                    let seg = NSAttributedString(string: word.text, attributes: [
                        .font: UIFont.systemFont(ofSize: 34, weight: .bold),
                        .foregroundColor: isLit ? UIColor.white : UIColor.white.withAlphaComponent(0.42),
                        .paragraphStyle: pStyle
                    ])
                    mainAttr.append(seg)
                }
            } else {
                mainAttr.append(NSAttributedString(string: line.text, attributes: [
                    .font: UIFont.systemFont(ofSize: 34, weight: .bold),
                    .foregroundColor: UIColor.white,
                    .paragraphStyle: pStyle
                ]))
            }
            mainAttr.draw(in: CGRect(x: 24, y: 66, width: size.width - 48, height: 50))

            let subText: String = {
                if showTranslation, let t = line.translation, !t.isEmpty { return t }
                return nextLine?.text ?? ""
            }()
            if !subText.isEmpty {
                let subAttrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.systemFont(ofSize: 22, weight: .medium),
                    .foregroundColor: UIColor.white.withAlphaComponent(0.62),
                    .paragraphStyle: pStyle
                ]
                (subText as NSString).draw(in: CGRect(x: 24, y: 124, width: size.width - 48, height: 34), withAttributes: subAttrs)
            }
        } else {
            let emptyAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 30, weight: .semibold),
                .foregroundColor: UIColor.white.withAlphaComponent(0.55),
                .paragraphStyle: pStyle
            ]
            ((title.isEmpty ? "Mune 正在等待播放…" : title) as NSString)
                .draw(in: CGRect(x: 24, y: 80, width: size.width - 48, height: 48), withAttributes: emptyAttrs)
        }

        return buffer
    }

    private func makeSampleBuffer(from pixelBuffer: CVPixelBuffer) -> CMSampleBuffer? {
        var formatDesc: CMVideoFormatDescription?
        guard CMVideoFormatDescriptionCreateForImageBuffer(
            allocator: kCFAllocatorDefault,
            imageBuffer: pixelBuffer,
            formatDescriptionOut: &formatDesc
        ) == noErr, let desc = formatDesc else { return nil }

        var timing = CMSampleTimingInfo(
            duration: CMTime(value: 1, timescale: 8),
            presentationTimeStamp: CMTime(value: Int64(ProcessInfo.processInfo.systemUptime * 1000), timescale: 1000),
            decodeTimeStamp: .invalid
        )
        var sample: CMSampleBuffer?
        guard CMSampleBufferCreateReadyWithImageBuffer(
            allocator: kCFAllocatorDefault,
            imageBuffer: pixelBuffer,
            formatDescription: desc,
            sampleTiming: &timing,
            sampleBufferOut: &sample
        ) == noErr, let out = sample else { return nil }

        if let attachments = CMSampleBufferGetSampleAttachmentsArray(out, createIfNecessary: true) as? [NSMutableDictionary],
           let first = attachments.first {
            first[kCMSampleAttachmentKey_DisplayImmediately] = true
        }
        return out
    }

    // MARK: - AVPictureInPictureControllerDelegate

    func pictureInPictureControllerWillStartPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        isActive = true
        startRenderLoop()
    }

    func pictureInPictureControllerDidStopPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        isActive = false
        stopRenderLoop()
    }

    // MARK: - AVPictureInPictureSampleBufferPlaybackDelegate

    func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController, setPlaying playing: Bool) {
        guard let player = boundPlayer else { return }
        if playing && !player.ui.isPlaying {
            player.togglePlayPause()
        } else if !playing && player.ui.isPlaying {
            player.togglePlayPause()
        }
        pipController?.invalidatePlaybackState()
    }

    func pictureInPictureControllerTimeRangeForPlayback(_ pictureInPictureController: AVPictureInPictureController) -> CMTimeRange {
        let dur = max(1.0, Double(currentDurationMs) / 1000.0)
        return CMTimeRange(start: .zero, duration: CMTime(seconds: dur, preferredTimescale: 1000))
    }

    func pictureInPictureControllerIsPlaybackPaused(_ pictureInPictureController: AVPictureInPictureController) -> Bool {
        !currentIsPlaying
    }

    func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController, didTransitionToRenderSize newRenderSize: CMVideoDimensions) {
        pushFrame(force: true)
    }

    func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController, skipByInterval skipInterval: CMTime, completion completionHandler: @escaping () -> Void) {
        if let player = boundPlayer {
            let deltaMs = Int64(CMTimeGetSeconds(skipInterval) * 1000)
            player.seek(toMs: currentPositionMs + deltaMs)
        }
        completionHandler()
    }
}

/// 隐藏在主壳中的 PiP 宿主层，保障离开播放页后悬浮歌词窗依然常驻。
struct PiPLyricHostView: UIViewRepresentable {
    func makeUIView(context: Context) -> PiPLayerUIView {
        let v = PiPLayerUIView()
        v.backgroundColor = .clear
        v.isUserInteractionEnabled = false
        PiPLyricController.shared.attach(layer: v.sampleLayer)
        return v
    }

    func updateUIView(_ uiView: PiPLayerUIView, context: Context) {
        PiPLyricController.shared.attach(layer: uiView.sampleLayer)
    }

    final class PiPLayerUIView: UIView {
        override class var layerClass: AnyClass { AVSampleBufferDisplayLayer.self }
        var sampleLayer: AVSampleBufferDisplayLayer { layer as! AVSampleBufferDisplayLayer }
    }
}

/// 原生 AirPlay / 蓝牙音频输出选择器。
struct AirPlayRouteButton: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.tintColor = UIColor.white.withAlphaComponent(0.78)
        view.activeTintColor = UIColor(red: 0.98, green: 0.25, blue: 0.35, alpha: 1.0)
        view.prioritizesVideoDevices = false
        return view
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}
