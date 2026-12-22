import IdlemarkCore
import SwiftUI

/// The round Free Up button. The ring around it fills with memory in use and takes the current state's color.
@MainActor
struct FreeUpButton: View {
    let fraction: Double
    let color: Color
    /// What the suggested choices would give back. Zero when nothing is suggested.
    let ready: UInt64
    var size: CGFloat = 176
    let action: () -> Void

    var body: some View {
        RoundActionButton(
            fraction: fraction, color: color, symbol: "bolt.fill", title: "Free Up",
            caption: ready > 0 ? "\(Format.bytes(ready)) ready" : "See options", size: size,
            help: "Free Up Memory (⇧⌘F)", label: "Free Up Memory",
            value: "\(Int((fraction * 100).rounded())) percent of memory in use"
                + (ready > 0 ? ", \(Format.bytes(ready)) ready to free" : ""),
            action: action)
    }
}

/// A big round button inside a ring. The ring shows how full something is; the button acts on it.
@MainActor
struct RoundActionButton: View {
    let fraction: Double
    let color: Color
    let symbol: String
    let title: String
    let caption: String
    var size: CGFloat = 176
    var isEnabled = true
    let help: String
    let label: String
    let value: String
    let action: () -> Void

    private var ringWidth: CGFloat { size * 0.045 }
    private var buttonSize: CGFloat { size - ringWidth * 2 - size * 0.08 }

    var body: some View {
        ZStack {
            Circle().stroke(Palette.track, lineWidth: ringWidth)
            Circle()
                .trim(from: 0, to: min(1, max(0, fraction)))
                .stroke(color, style: StrokeStyle(lineWidth: ringWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(Motion.smooth, value: fraction)
                .animation(Motion.smooth, value: color)
            Button(action: action) {
                VStack(spacing: size * 0.02) {
                    Image(systemName: symbol)
                        .font(.system(size: size * 0.13, weight: .semibold))
                    Text(title)
                        .font(.system(size: size * 0.1, weight: .bold))
                    RollingText(caption)
                        .font(.system(size: size * 0.068, weight: .medium))
                        .opacity(0.9)
                }
                .foregroundStyle(.white)
                .frame(width: buttonSize, height: buttonSize)
            }
            .buttonStyle(RoundButtonStyle())
            .disabled(!isEnabled)
            .opacity(isEnabled ? 1 : 0.55)
            .help(help)
            .accessibilityLabel(label)
            .accessibilityValue(value)
        }
        .frame(width: size, height: size)
        .overlay(alignment: .bottomLeading) { percentBadge }
    }

    private var percentBadge: some View {
        RollingText("\(Int((fraction * 100).rounded()))%")
            .font(.system(size: max(11, size * 0.068), weight: .semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            .background(.regularMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(Palette.track))
            .accessibilityHidden(true)
    }
}

/// Blue disc that lifts on hover and sinks when pressed.
private struct RoundButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        RoundButtonBody(label: configuration.label, isPressed: configuration.isPressed)
    }
}

@MainActor
private struct RoundButtonBody<Label: View>: View {
    let label: Label
    let isPressed: Bool
    @State private var isHovered = false

    var body: some View {
        label
            .background(
                Circle().fill(LinearGradient(
                    colors: [Color(red: 0.24, green: 0.55, blue: 0.97), Color(red: 0.13, green: 0.43, blue: 0.87)],
                    startPoint: .top, endPoint: .bottom))
            )
            .overlay(Circle().strokeBorder(.white.opacity(0.22), lineWidth: 1))
            .shadow(color: Color(red: 0.18, green: 0.48, blue: 0.9).opacity(isHovered ? 0.5 : 0.32),
                    radius: isHovered ? 16 : 10, y: 6)
            .contentShape(Circle())
            .scaleEffect(isPressed ? 0.95 : isHovered ? 1.03 : 1)
            .animation(Motion.snappy, value: isPressed)
            .animation(Motion.hover, value: isHovered)
            .onHover { isHovered = $0 }
    }
}
