import SwiftUI

/// tvOS 27「液态玻璃」表面：
/// - 使用 Xcode 26+ 编译时自动采用系统原生 .glassEffect
/// - 当前 tvOS 17 SDK 编译时，以材质模糊 + 镜面高光 + 折射高光描边还原同样观感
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
                        ? .regular.tint(Color.white.opacity(0.32)).interactive()
                        : .regular.tint(tint.opacity(strong ? 0.18 : 0.10)).interactive(),
                    in: RoundedRectangle(cornerRadius: cornerRadius)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius)
                        .stroke(Color.white.opacity(focused ? 0.85 : 0.30),
                                lineWidth: focused ? 2 : 1)
                )
                .shadow(color: .black.opacity(0.25), radius: focused ? 24 : 14, y: 8)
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
                    shape.fill(.ultraThinMaterial)
                    shape.fill(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(focused ? 0.32 : (strong ? 0.22 : 0.14)),
                                tint.opacity(focused ? 0.20 : (strong ? 0.12 : 0.06)),
                                Color.white.opacity(0.03)
                            ],
                            startPoint: .topLeading, endPoint: .bottomTrailing
                        )
                    )
                    // 顶部镜面高光：模拟液态玻璃上沿的折射光带
                    shape.fill(
                        LinearGradient(
                            colors: [Color.white.opacity(0.34), Color.white.opacity(0.0)],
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
                            Color.white.opacity(focused ? 0.95 : 0.52),
                            Color.white.opacity(0.10),
                            Color.white.opacity(focused ? 0.72 : 0.26)
                        ],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    ),
                    lineWidth: focused ? 2.2 : 1.2
                )
            )
            .shadow(color: .black.opacity(0.30), radius: focused ? 26 : 16, y: 10)
    }
}

extension View {
    func tvGlass(cornerRadius: CGFloat = 24, tint: Color = .white,
                 focused: Bool = false, strong: Bool = false) -> some View {
        modifier(TVGlassSurface(cornerRadius: cornerRadius, tint: tint,
                                focused: focused, strong: strong))
    }
}
