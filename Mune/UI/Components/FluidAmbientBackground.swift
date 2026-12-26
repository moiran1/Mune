import SwiftUI
import UIKit

struct FluidAmbientBackground: View {
    let coverUrl: String?
    let fallbackAccent: Color

    @State private var loadedImage: UIImage? = nil

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height

            ZStack {
                // 明亮通透的流光底色，贴近 Coda 原版视觉
                LinearGradient(
                    colors: [Color(hex: 0x232531), Color(hex: 0x1A1C27), Color(hex: 0x12131A)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .frame(width: w, height: h)

                if let img = loadedImage {
                    // 双层错位高斯模糊封面，营造柔亮流动光感
                    Image(uiImage: img)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: w, height: h)
                        .scaleEffect(1.52)
                        .blur(radius: 75)
                        .saturation(1.38)
                        .opacity(0.76)
                        .clipped()

                    Image(uiImage: img)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: w, height: h)
                        .scaleEffect(1.25)
                        .offset(x: -w * 0.14, y: -h * 0.10)
                        .blur(radius: 90)
                        .saturation(1.45)
                        .opacity(0.45)
                        .blendMode(.screen)
                        .clipped()
                } else {
                    Circle()
                        .fill(fallbackAccent.opacity(0.42))
                        .frame(width: min(w, 380), height: min(w, 380))
                        .blur(radius: 95)
                        .offset(x: -w * 0.16, y: -h * 0.18)

                    Circle()
                        .fill(Color(hex: 0x5B6CFF).opacity(0.28))
                        .frame(width: min(w, 340), height: min(w, 340))
                        .blur(radius: 95)
                        .offset(x: w * 0.22, y: h * 0.16)
                }

                // 轻量通透暗角，保留高光并保障白字可读性
                LinearGradient(
                    colors: [
                        Color.black.opacity(0.18),
                        Color.black.opacity(0.28),
                        Color.black.opacity(0.50)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(width: w, height: h)
            }
            .frame(width: w, height: h)
            .clipped()
        }
        .ignoresSafeArea()
        .task(id: coverUrl ?? "") {
            guard let raw = coverUrl, !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                withAnimation(.easeInOut(duration: 0.45)) {
                    loadedImage = nil
                }
                return
            }
            if let mem = MuneImageCache.shared.cachedMemoryImage(for: raw, targetPixelSize: 320) {
                withAnimation(.easeInOut(duration: 0.5)) {
                    loadedImage = mem
                }
                return
            }
            let img = await MuneImageCache.shared.image(for: raw, targetPixelSize: 320)
            guard !Task.isCancelled, let img = img else { return }
            withAnimation(.easeInOut(duration: 0.6)) {
                loadedImage = img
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
