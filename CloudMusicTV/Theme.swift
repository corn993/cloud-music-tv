import SwiftUI

/// 全局 tvOS 27 设计语言（与正在播放页统一）：
/// 深灰近黑背景 + 高通透渐变玻璃卡片 + Apple Music 红 + 聚焦白底黑字（无系统材质层闪烁风险）
enum Theme {
    static let bgTop = Color(red: 0.055, green: 0.060, blue: 0.072)
    static let bgBottom = Color.black
    static let surface = Color(white: 0.11)
    static let surfaceLight = Color.white.opacity(0.08)
    static let surfaceElevated = Color(white: 0.15)
    static let border = Color.white.opacity(0.14)
    static let accent = Color(red: 0.988, green: 0.235, blue: 0.267)       // #FC3C44 Apple Music Red
    static let accentDeep = Color(red: 0.78, green: 0.09, blue: 0.18)
    static let gold = Color(red: 1.0, green: 0.62, blue: 0.20)
    static let text = Color.white
    static let textSecondary = Color.white.opacity(0.62)
    static let danger = Color(red: 1.0, green: 0.32, blue: 0.36)

    static var backgroundGradient: LinearGradient {
        LinearGradient(colors: [bgTop, bgBottom], startPoint: .top, endPoint: .bottom)
    }

    static func card(_ focused: Bool = false) -> some View {
        RoundedRectangle(cornerRadius: 18)
            .fill(LinearGradient(
                colors: [Color.white.opacity(focused ? 0.22 : 0.09),
                         Color.black.opacity(0.10)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            ))
            .overlay(
                RoundedRectangle(cornerRadius: 18)
                    .stroke(Color.white.opacity(focused ? 0.80 : 0.20),
                            lineWidth: focused ? 1.8 : 1)
            )
    }
}

/// tvOS 27 玻璃胶囊按钮：聚焦白底黑字，主按钮常态 Music 红
struct TVPillButtonStyle: ButtonStyle {
    @Environment(\.isFocused) private var isFocused
    var primary = false
    var destructive = false
    var compact = false

    func makeBody(configuration: Configuration) -> some View {
        return configuration.label
            .font(compact ? .caption.weight(.semibold) : .subheadline.weight(.semibold))
            .foregroundColor(isFocused ? Color.black
                             : (primary ? Color.white : (destructive ? Theme.danger : Color.white)))
            .padding(.horizontal, compact ? 16 : 26)
            .padding(.vertical, compact ? 8 : 12)
            .background(
                isFocused ? Color.white
                    : (primary ? Theme.accent : (destructive ? Theme.danger.opacity(0.16) : Color.white.opacity(0.10))),
                in: Capsule()
            )
            .overlay(
                Capsule().stroke(Color.white.opacity(isFocused ? 0.90 : 0.18), lineWidth: 1)
            )
            .scaleEffect(isFocused ? 1.05 : 1.0)
            .animation(.easeOut(duration: 0.15), value: isFocused)
    }
}

/// 液态玻璃列表行按钮：聚焦时高通透提亮与细亮描边
struct AMListRowButtonStyle: ButtonStyle {
    @Environment(\.isFocused) private var isFocused

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .tvGlass(cornerRadius: 18, focused: isFocused)
            .scaleEffect(isFocused ? 1.008 : 1.0)
    }
}
