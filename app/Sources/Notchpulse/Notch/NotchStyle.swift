import SwiftUI

/// Shared look for content inside the black notch panel.
enum NotchStyle {
    static let cardFill = Color.white.opacity(0.07)
    static let cardStroke = Color.white.opacity(0.06)
    static let secondary = Color.white.opacity(0.55)
    static let tertiary = Color.white.opacity(0.35)
    static let cardRadius: CGFloat = 12
}

struct NotchCard: ViewModifier {
    var padding: CGFloat = 10
    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: NotchStyle.cardRadius, style: .continuous)
                    .fill(NotchStyle.cardFill)
                    .overlay(RoundedRectangle(cornerRadius: NotchStyle.cardRadius, style: .continuous)
                        .strokeBorder(NotchStyle.cardStroke, lineWidth: 1))
            )
    }
}

extension View {
    func notchCard(padding: CGFloat = 10) -> some View { modifier(NotchCard(padding: padding)) }
}

/// Small ring gauge used for temperatures.
struct RingGauge: View {
    let fraction: Double
    let color: Color
    let value: String
    let label: String

    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.1), lineWidth: 4)
            Circle()
                .trim(from: 0, to: max(0.02, min(fraction, 1)))
                .stroke(color, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 0) {
                Text(value).font(.system(size: 13, weight: .semibold, design: .rounded).monospacedDigit())
                Text(label).font(.system(size: 8, weight: .medium)).foregroundStyle(NotchStyle.secondary)
            }
        }
        .frame(width: 50, height: 50)
    }

    /// Color for a temperature in °C.
    static func color(forCelsius c: Double) -> Color {
        switch c {
        case ..<50: return Color(red: 0.2, green: 0.82, blue: 0.4)
        case ..<70: return Color(red: 1.0, green: 0.8, blue: 0.2)
        case ..<85: return Color(red: 1.0, green: 0.55, blue: 0.15)
        default: return Color(red: 1.0, green: 0.27, blue: 0.23)
        }
    }
}
