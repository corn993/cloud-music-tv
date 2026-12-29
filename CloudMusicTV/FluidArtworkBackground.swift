import SwiftUI
import UIKit

/// Coda 风格「每张封面都是一种颜色」：
/// 专辑图模糊铺底 + 由封面取色驱动的缓慢流动色晕，播放时流动、暂停时静止
struct FluidArtworkBackground: View {
    let artwork: UIImage?
    let artworkURL: String?
    let colors: ArtworkColors
    var playing: Bool = true
    @State private var drift = false

    private var flowAnimation: Animation? {
        if playing { return .easeInOut(duration: 13).repeatForever(autoreverses: true) }
        return nil
    }

    var body: some View {
        ZStack {
            Theme.bgTop

            // 专辑封面模糊层
            Group {
                if let image = artwork {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .blur(radius: 95)
                        .scaleEffect(1.12)
                        .opacity(0.55)
                } else if let urlString = artworkURL, let url = URL(string: urlString) {
                    AsyncImage(url: url) { phase in
                        if let image = phase.image {
                            image.resizable()
                                .scaledToFill()
                                .blur(radius: 95)
                                .scaleEffect(1.12)
                                .opacity(0.55)
                        } else {
                            EmptyView()
                        }
                    }
                } else {
                    Theme.backgroundGradient
                }
            }

            // 取色流光：使用 RadialGradient 而非大半径 blur，电视端渲染更轻盈
            GeometryReader { geo in
                let w = geo.size.width
                let h = geo.size.height
                ZStack {
                    RadialGradient(
                        colors: [colors.primary.opacity(0.62), colors.primary.opacity(0.0)],
                        center: .center, startRadius: 20, endRadius: w * 0.44
                    )
                    .frame(width: w * 0.9, height: w * 0.9)
                    .offset(x: drift ? w * 0.16 : -w * 0.22,
                            y: drift ? -h * 0.26 : h * 0.14)

                    RadialGradient(
                        colors: [colors.secondary.opacity(0.78), colors.secondary.opacity(0.0)],
                        center: .center, startRadius: 20, endRadius: w * 0.40
                    )
                    .frame(width: w * 0.85, height: w * 0.85)
                    .offset(x: drift ? -w * 0.24 : w * 0.26,
                            y: drift ? h * 0.28 : -h * 0.22)

                    RadialGradient(
                        colors: [colors.primary.opacity(0.28), colors.primary.opacity(0.0)],
                        center: .center, startRadius: 10, endRadius: w * 0.30
                    )
                    .frame(width: w * 0.62, height: w * 0.62)
                    .offset(x: drift ? w * 0.28 : -w * 0.06,
                            y: drift ? h * 0.18 : -h * 0.30)
                }
                .animation(flowAnimation, value: drift)
            }

            // 暗角遮罩，保证全屏歌词始终可读
            LinearGradient(
                colors: [Color.black.opacity(0.38), Color.black.opacity(0.16), Color.black.opacity(0.54)],
                startPoint: .top, endPoint: .bottom
            )
            RadialGradient(
                colors: [Color.black.opacity(0.0), Color.black.opacity(0.32)],
                center: .center, startRadius: 180, endRadius: 1000
            )
        }
        .onAppear { if playing { drift = true } }
        .onChange(of: playing) { _, isPlaying in
            if isPlaying { drift = true }
        }
    }
}
