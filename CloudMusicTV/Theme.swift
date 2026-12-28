import SwiftUI

/// 全局配色：深空午夜蓝 + 青蓝主色 + 琥珀金点缀
enum Theme {
    static let bgTop = Color(red: 0.043, green: 0.063, blue: 0.125)      // #0B1020
    static let bgBottom = Color(red: 0.078, green: 0.110, blue: 0.200)   // #141C33
    static let surface = Color(red: 0.098, green: 0.137, blue: 0.235)    // #19233C
    static let surfaceLight = Color.white.opacity(0.075)
    static let border = Color.white.opacity(0.12)
    static let accent = Color(red: 0.298, green: 0.784, blue: 0.941)     // #4CC9F0
    static let accentDeep = Color(red: 0.263, green: 0.380, blue: 0.933) // #4361EE
    static let gold = Color(red: 0.957, green: 0.635, blue: 0.380)       // #F4A261
    static let text = Color(red: 0.96, green: 0.97, blue: 1.0)
    static let textSecondary = Color(red: 0.68, green: 0.75, blue: 0.87)
    static let danger = Color(red: 1.0, green: 0.42, blue: 0.45)

    static var backgroundGradient: LinearGradient {
        LinearGradient(colors: [bgTop, bgBottom], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    static func card(_ focused: Bool = false) -> some View {
        RoundedRectangle(cornerRadius: 18)
            .fill(focused ? surface.opacity(0.95) : surface.opacity(0.62))
            .overlay(
                RoundedRectangle(cornerRadius: 18)
                    .stroke(focused ? accent : border, lineWidth: focused ? 2 : 1)
            )
    }
}

/// tvOS 胶囊按钮：聚焦时青蓝发光描边并轻微放大
struct TVPillButtonStyle: ButtonStyle {
    @Environment(\.isFocused) private var isFocused
    var primary = false
    var destructive = false
    var compact = false

    func makeBody(configuration: Configuration) -> some View {
        let tint = destructive ? Theme.danger : (primary ? Theme.accent : Theme.text)
        return configuration.label
            .font(compact ? .caption.weight(.semibold) : .subheadline.weight(.semibold))
            .foregroundColor(isFocused ? .white : tint)
            .padding(.horizontal, compact ? 14 : 26)
            .padding(.vertical, compact ? 6 : 12)
            .background(
                isFocused
                    ? (destructive ? Theme.danger.opacity(0.75) : Theme.accent.opacity(0.55))
                    : (primary ? Theme.accent.opacity(0.18) : Theme.surfaceLight),
                in: Capsule()
            )
            .overlay(
                Capsule()
                    .stroke(isFocused ? Theme.accent : (primary ? Theme.accent.opacity(0.45) : Theme.border),
                            lineWidth: isFocused ? 2.5 : 1)
            )
            .scaleEffect(isFocused ? 1.05 : 1.0)
            .shadow(color: isFocused ? Theme.accent.opacity(0.45) : .clear, radius: 12)
    }
}
