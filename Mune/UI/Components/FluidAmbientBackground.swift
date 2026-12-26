import SwiftUI
import UIKit

struct FluidAmbientBackground: View {
    let coverUrl: String?
    let fallbackAccent: Color
    var isPlaying: Bool = true

    @State private var loadedImage: UIImage? = nil
    @State private var extracted: ArtworkPaletteColors = .fallback

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height

            TimelineView(.animation(minimumInterval: 1.0 / 18.0, paused: !isPlaying)) { timeline in
                let t = timeline.date.timeIntervalSinceReferenceDate
                let driftX1 = CGFloat(sin(t * 0.26)) * w * 0.14
                let driftY1 = CGFloat(cos(t * 0.22)) * h * 0.10
                let driftX2 = CGFloat(cos(t * 0.19)) * w * 0.18
                let driftY2 = CGFloat(sin(t * 0.24)) * h * 0.12

                ZStack {
                    LinearGradient(
                        colors: [extracted.primary, extracted.secondary, Color(hex: 0x11131B)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    .frame(width: w, height: h)

                    // 三层封面主色呼吸光斑
                    Circle()
                        .fill(extracted.accent.opacity(0.45))
                        .frame(width: w * 0.95, height: w * 0.95)
                        .offset(x: -w * 0.22 + driftX1, y: -h * 0.20 + driftY1)
                        .blur(radius: 90)

                    Circle()
                        .fill(extracted.primary.opacity(0.55))
                        .frame(width: w * 0.90, height: w * 0.90)
                        .offset(x: w * 0.24 + driftX2, y: h * 0.14 + driftY2)
                        .blur(radius: 95)

                    if let img = loadedImage {
                        Image(uiImage: img)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: w, height: h)
                            .scaleEffect(1.48)
                            .blur(radius: 78)
                            .saturation(1.36)
                            .opacity(0.58)
                            .clipped()
                    } else {
                        Circle()
                            .fill(fallbackAccent.opacity(0.35))
                            .frame(width: min(w, 360), height: min(w, 360))
                            .blur(radius: 95)
                            .offset(x: -w * 0.16, y: -h * 0.18)
                    }

                    // 轻量通透暗角，保障白字高可读性
                    LinearGradient(
                        colors: [
                            Color.black.opacity(0.16),
                            Color.black.opacity(0.28),
                            Color.black.opacity(0.52)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(width: w, height: h)
                }
                .frame(width: w, height: h)
                .clipped()
            }
        }
        .ignoresSafeArea()
        .task(id: coverUrl ?? "") {
            guard let raw = coverUrl, !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                withAnimation(.easeInOut(duration: 0.45)) {
                    loadedImage = nil
                    extracted = .fallback
                }
                return
            }
            if let mem = MuneImageCache.shared.cachedMemoryImage(for: raw, targetPixelSize: 320) {
                let pal = ArtworkColorExtractor.extract(from: mem, cacheKey: raw)
                withAnimation(.easeInOut(duration: 0.5)) {
                    loadedImage = mem
                    extracted = pal
                }
                return
            }
            let img = await MuneImageCache.shared.image(for: raw, targetPixelSize: 320)
            guard !Task.isCancelled, let img = img else { return }
            let pal = ArtworkColorExtractor.extract(from: img, cacheKey: raw)
            withAnimation(.easeInOut(duration: 0.65)) {
                loadedImage = img
                extracted = pal
            }
        }
    }
}

struct VinylDiscView: View {
    let coverUrl: String?
    let isPlaying: Bool
    var size: CGFloat = 260

    @State private var rotation: Double = 0

    var body: some View {
        ZStack {
            Circle()
                .fill(
                    RadialGradient(
                        colors: [Color(hex: 0x262626), Color(hex: 0x0E0E10), Color(hex: 0x1F1F24)],
                        center: .center,
                        startRadius: size * 0.16,
                        endRadius: size * 0.5
                    )
                )
                .frame(width: size, height: size)
                .overlay(
                    Circle().stroke(Color.white.opacity(0.10), lineWidth: 1.5)
                )
                .shadow(color: .black.opacity(0.5), radius: 24, y: 12)

            ForEach([0.36, 0.41, 0.45], id: \.self) { ratio in
                Circle()
                    .stroke(Color.white.opacity(0.05), lineWidth: 1)
                    .frame(width: size * ratio * 2, height: size * ratio * 2)
            }

            MuneArtwork(urlString: coverUrl, size: size * 0.58, cornerRadius: size * 0.29)
                .overlay(Circle().stroke(Color.black.opacity(0.6), lineWidth: 3))

            Circle()
                .fill(Color(hex: 0x0E0E10))
                .frame(width: 14, height: 14)
        }
        .rotationEffect(.degrees(rotation))
        .onAppear {
            if isPlaying { startSpinning() }
        }
        .onChange(of: isPlaying) { _, playing in
            if playing { startSpinning() }
        }
    }

    private func startSpinning() {
        withAnimation(.linear(duration: 18).repeatForever(autoreverses: false)) {
            rotation += 360
        }
    }
}
