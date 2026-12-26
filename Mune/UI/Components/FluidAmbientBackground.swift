import SwiftUI

struct FluidAmbientBackground: View {
    let coverUrl: String?
    let fallbackAccent: Color

    var body: some View {
        GeometryReader { geo in
            ZStack {
                LinearGradient(
                    colors: [Color(hex: 0x0B0E17), Color(hex: 0x121626), Color(hex: 0x080A10)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .frame(width: geo.size.width, height: geo.size.height)

                if let raw = coverUrl, let url = URL(string: raw), !raw.isEmpty {
                    AsyncImage(url: url) { phase in
                        if case .success(let image) = phase {
                            image
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                                .frame(width: geo.size.width, height: geo.size.height)
                                .scaleEffect(1.32)
                                .blur(radius: 60)
                                .opacity(0.55)
                                .clipped()
                        }
                    }
                    .frame(width: geo.size.width, height: geo.size.height)
                    .clipped()
                } else {
                    Circle()
                        .fill(fallbackAccent.opacity(0.32))
                        .frame(width: min(geo.size.width, 340), height: min(geo.size.width, 340))
                        .blur(radius: 90)
                        .offset(x: -40, y: -120)
                }

                LinearGradient(
                    colors: [Color.black.opacity(0.25), Color.black.opacity(0.45), Color.black.opacity(0.75)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(width: geo.size.width, height: geo.size.height)
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
        }
        .ignoresSafeArea()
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
