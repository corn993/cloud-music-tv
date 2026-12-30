import SwiftUI

/// tvOS 27「液态玻璃」高通透表面：
/// - Xcode 26+ 编译时自动采用系统原生 .glassEffect
/// - 当前 tvOS 17 SDK 编译时，以超薄模糊 + 极淡高光 + 细亮折射边还原同样的通透感
struct TVGlassSurface: ViewModifier {
    var cornerRadius: CGFloat = 24
    var tint: Color = .white
    var focused: Bool = false
    var strong: Bool = false

    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(tvOS 26.0, *) {
            content
                .glassEffect(
                    focused
                        ? .regular.tint(Color.white.opacity(0.20)).interactive()
                        : .regular.tint(tint.opacity(strong ? 0.08 : 0.04)).interactive(),
                    in: RoundedRectangle(cornerRadius: cornerRadius)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius)
                        .stroke(Color.white.opacity(focused ? 0.75 : 0.22),
                                lineWidth: focused ? 2 : 1)
                )
                .shadow(color: .black.opacity(0.16), radius: focused ? 20 : 12, y: 6)
        } else {
            glassFallback(content)
        }
        #else
        glassFallback(content)
        #endif
    }

    @ViewBuilder
    private func glassFallback(_ content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius)
        content
            .background(
                ZStack {
                    // 高通透材质：仅轻微模糊背景，不叠加发白的实色
                    shape.fill(.ultraThinMaterial)
                    shape.fill(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(focused ? 0.20 : (strong ? 0.09 : 0.05)),
                                tint.opacity(focused ? 0.10 : (strong ? 0.05 : 0.02)),
                                Color.white.opacity(0.01)
                            ],
                            startPoint: .topLeading, endPoint: .bottomTrailing
                        )
                    )
                    // 上沿极淡镜面高光：保留玻璃轮廓，不产生黑底或白雾
                    shape.fill(
                        LinearGradient(
                            colors: [Color.white.opacity(0.16), Color.white.opacity(0.0)],
                            startPoint: .top, endPoint: .center
                        )
                    )
                    .padding(1)
                }
            )
            .overlay(
                shape.stroke(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(focused ? 0.85 : 0.34),
                            Color.white.opacity(0.06),
                            Color.white.opacity(focused ? 0.50 : 0.14)
                        ],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    ),
                    lineWidth: focused ? 1.8 : 1
                )
            )
            .shadow(color: .black.opacity(0.16), radius: focused ? 20 : 12, y: 6)
    }
}

extension View {
    func tvGlass(cornerRadius: CGFloat = 24, tint: Color = .white,
                 focused: Bool = false, strong: Bool = false) -> some View {
        modifier(TVGlassSurface(cornerRadius: cornerRadius, tint: tint,
                                focused: focused, strong: strong))
    }
}
