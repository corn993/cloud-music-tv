import SwiftUI

/// 全局 Apple Music (tvOS) 设计语言：
/// 纯黑背景 + 系统深灰卡片 + Apple Music 标志红 + 白色焦点高亮（无彩色发光描边）
enum Theme {
    static let bgTop = Color(red: 0.035, green: 0.035, blue: 0.043)        // #09090B
    static let bgBottom = Color.black                                      // #000000
    static let surface = Color(red: 0.110, green: 0.110, blue: 0.118)      // #1C1C1E
    static let surfaceLight = Color.white.opacity(0.08)
    static let surfaceElevated = Color(red: 0.173, green: 0.173, blue: 0.188) // #2C2C2E
    static let border = Color.white.opacity(0.08)
    static let accent = Color(red: 0.988, green: 0.235, blue: 0.267)       // #FC3C44 Apple Music Red
    static let accentDeep = Color(red: 0.78, green: 0.09, blue: 0.18)      // #C7172E
    static let gold = Color(red: 1.0, green: 0.62, blue: 0.20)             // #FF9F33 系统橙
    static let text = Color.white
    static let textSecondary = Color.white.opacity(0.6)
    static let danger = Color(red: 1.0, green: 0.32, blue: 0.36)

    static var backgroundGradient: LinearGradient {
        LinearGradient(colors: [bgTop, bgBottom], startPoint: .top, endPoint: .bottom)
    }

    static func card(_ focused: Bool = false) -> some View {
        RoundedRectangle(cornerRadius: 18)
            .fill(focused ? surfaceElevated : surface.opacity(0.85))
            .overlay(
                RoundedRectangle(cornerRadius: 18)
                    .stroke(focused ? Color.white.opacity(0.35) : border, lineWidth: focused ? 1.5 : 1)
            )
    }
}

/// Apple Music tvOS 胶囊按钮：聚焦时白底黑字，主按钮常态 Music 红，无彩色发光
struct TVPillButtonStyle: ButtonStyle {
    @Environment(\.isFocused) private var isFocused
    var primary = false
    var destructive = false
    var compact = false

    func makeBody(configuration: Configuration) -> some View {
        return configuration.label
            .font(compact ? .caption.weight(.semibold) : .subheadline.weight(.semibold))
            .foregroundColor(isFocused ? Color.black : Color.white)
            .padding(.horizontal, compact ? 14 : 26)
            .padding(.vertical, compact ? 6 : 12)
            .background(
                isFocused
                    ? Color.white
                    : (primary ? Theme.accent
                       : (destructive ? Theme.danger.opacity(0.18) : Theme.surfaceElevated)),
                in: Capsule()
            )
            .scaleEffect(isFocused ? 1.04 : 1.0)
            .shadow(color: isFocused ? Color.black.opacity(0.25) : .clear, radius: 8)
            .animation(.easeOut(duration: 0.15), value: isFocused)
    }
}

/// Apple Music 风格列表行按钮：聚焦时浅灰提亮，无彩色描边
struct AMListRowButtonStyle: ButtonStyle {
    @Environment(\.isFocused) private var isFocused

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                RoundedRectangle(cornerRadius: 14)
                    .fill(isFocused ? Color.white.opacity(0.16) : Theme.surface.opacity(0.65))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(isFocused ? Color.white.opacity(0.28) : Color.clear,
                            lineWidth: isFocused ? 1 : 0)
            )
            .scaleEffect(isFocused ? 1.008 : 1.0)
    }
}
