import SwiftUI
import UIKit

/// Storybook palette: warm paper in light mode, ink-dark in dark mode.
enum Theme {
    static let paper = dynamic(light: (0.976, 0.957, 0.925), dark: (0.075, 0.071, 0.067))
    static let card = dynamic(light: (1.0, 0.992, 0.976), dark: (0.129, 0.122, 0.114))
    static let ink = dynamic(light: (0.149, 0.125, 0.106), dark: (0.937, 0.914, 0.875))
    static let mutedInk = dynamic(light: (0.443, 0.404, 0.365), dark: (0.639, 0.608, 0.565))
    static let accent = dynamic(light: (0.690, 0.302, 0.188), dark: (0.910, 0.549, 0.420))
    static let rule = dynamic(light: (0.878, 0.847, 0.800), dark: (0.231, 0.220, 0.208))

    static func title(_ size: CGFloat) -> Font { .system(size: size, weight: .semibold, design: .serif) }
    static let prose = Font.system(.body, design: .serif)
    static let caption = Font.system(.caption, design: .rounded).weight(.semibold)

    private static func dynamic(light: (Double, Double, Double), dark: (Double, Double, Double)) -> Color {
        Color(uiColor: UIColor { traits in
            let c = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: c.0, green: c.1, blue: c.2, alpha: 1)
        })
    }
}

struct CardBackground: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(Theme.card, in: .rect(cornerRadius: 20))
            .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(Theme.rule, lineWidth: 1))
    }
}

extension View {
    func card() -> some View { modifier(CardBackground()) }
}

/// Small uppercase label used above sections.
struct SectionLabel: View {
    let text: String

    var body: some View {
        Text(text.uppercased())
            .font(Theme.caption)
            .tracking(1.2)
            .foregroundStyle(Theme.mutedInk)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(Theme.accent.opacity(isEnabled ? 1 : 0.4), in: .capsule)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.snappy(duration: 0.15), value: configuration.isPressed)
    }
}
