import IdlemarkCore
import SwiftUI

extension StatKind {
    /// The figure's symbol, used in the menu bar, Settings and the preview.
    var symbol: String {
        switch self {
        case .memory: "memorychip"
        case .cpu: "cpu"
        case .gpu: "rectangle.3.group"
        case .network: "arrow.up.arrow.down"
        case .diskActivity: "waveform.path.ecg"
        case .storage: "internaldrive"
        case .swap: "arrow.left.arrow.right"
        case .battery: "battery.75percent"
        }
    }

    /// The tile color behind the symbol in Settings.
    var tint: Color {
        switch self {
        case .memory: Color(red: 0.18, green: 0.48, blue: 0.90)
        case .cpu: Color(red: 0.0, green: 0.62, blue: 0.53)
        case .gpu: Color(red: 0.76, green: 0.34, blue: 0.61)
        case .network: Color(red: 0.56, green: 0.36, blue: 0.84)
        case .diskActivity: Color(red: 0.69, green: 0.48, blue: 0.17)
        case .storage: Color(red: 0.42, green: 0.43, blue: 0.45)
        case .swap: Color(red: 0.91, green: 0.40, blue: 0.14)
        case .battery: Color(red: 0.20, green: 0.66, blue: 0.33)
        }
    }
}

extension StatLevel {
    var color: Color {
        switch self {
        case .normal: .green
        case .warning: .orange
        case .critical: .red
        }
    }
}

/// One figure as it sits in the menu bar: a small label on top and a light number underneath, like the
/// figures macOS itself shows. Rates show two lines, marked with a red dot for up and a blue one for down.
@MainActor
struct StatItemView: View {
    let stat: StatConfig
    var textSize = MenuBarLayout.TextSize.regular
    private var stats: MenuBarStats { .shared }

    private var valueSize: CGFloat { textSize == .small ? 10 : 11.5 }
    private static let labelSize: CGFloat = 7
    private static let pairSize: CGFloat = 9

    var body: some View {
        let readings = stats.readings
        let lines = StatText.lines(stat, readings)
        let level = StatText.level(stat.kind, readings)
        HStack(spacing: 4) {
            if stat.label == .icon {
                Image(systemName: stat.kind.symbol).font(.system(size: valueSize))
            }
            switch stat.style {
            case .text:
                titled { value(lines, level: level) }
            case .ring:
                ring(fraction(readings), level: level)
                titled { value(lines, level: level) }
            case .bar:
                titled { bar(fraction(readings), level: level) }
            case .graph:
                titled {
                    Sparkline(
                        values: stats.graph(of: stat.kind), color: graphicColor(level),
                        fixedLength: MenuBarStats.historyLength
                    )
                    .frame(width: 34, height: stat.label == .text ? 10 : 14)
                }
            }
        }
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(stat.kind.title) \(spoken(lines))")
    }

    private func fraction(_ readings: StatReadings) -> Double {
        StatText.fraction(stat.kind, readings, peak: stats.peak(of: stat.kind))
    }

    /// With a text label, the label sits above the figure; otherwise the figure stands alone.
    @ViewBuilder
    private func titled<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        if stat.label == .text {
            VStack(alignment: .leading, spacing: 0) {
                Text(stat.kind.shortLabel)
                    .font(.system(size: Self.labelSize, weight: .medium))
                    .tracking(0.3)
                content()
            }
        } else {
            content()
        }
    }

    /// Each line sits over invisible copies of its widest possible value, so the item keeps one width and
    /// nothing beside it in the menu bar moves as the figure changes.
    @ViewBuilder
    private func value(_ lines: [String], level: StatLevel) -> some View {
        let color = textColor(level)
        let widest = StatText.widest(stat)
        if lines.count > 1 {
            VStack(alignment: .trailing, spacing: -1) {
                ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                    HStack(spacing: 4) {
                        Circle().fill(index == 0 ? Self.upColor : Palette.apps).frame(width: 5, height: 5)
                        reserved(line, templates: index < widest.count ? widest[index] : [])
                    }
                }
            }
            .font(.system(size: Self.pairSize).monospacedDigit())
            .foregroundStyle(color)
        } else {
            reserved(lines.first ?? "", templates: widest.first ?? [])
                .font(.system(size: stat.label == .text ? valueSize : valueSize + 0.5).monospacedDigit())
                .foregroundStyle(color)
        }
    }

    private static let upColor = Color(red: 1.0, green: 0.37, blue: 0.34)

    private func reserved(_ line: String, templates: [String]) -> some View {
        ZStack(alignment: .trailing) {
            ForEach(templates, id: \.self) { Text($0).hidden() }
            Text(line)
        }
        .lineLimit(1)
        .fixedSize()
    }

    private func spoken(_ lines: [String]) -> String {
        guard lines.count == 2 else { return lines.joined(separator: ", ") }
        let names = stat.kind == .network ? ("up", "down") : ("write", "read")
        return "\(names.0) \(lines[0]), \(names.1) \(lines[1])"
    }

    private func ring(_ fraction: Double, level: StatLevel) -> some View {
        ZStack {
            Circle().stroke(Color.primary.opacity(0.22), lineWidth: 2.2)
            Circle()
                .trim(from: 0, to: fraction)
                .stroke(graphicColor(level), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: 13, height: 13)
    }

    private func bar(_ fraction: Double, level: StatLevel) -> some View {
        ZStack(alignment: .leading) {
            Capsule().fill(Color.primary.opacity(0.22))
            Capsule().fill(graphicColor(level)).frame(width: max(3, 32 * fraction))
        }
        .frame(width: 32, height: 5)
        .padding(.vertical, stat.label == .text ? 2 : 0)
    }

    private func graphicColor(_ level: StatLevel) -> Color {
        switch stat.color {
        case .byLevel: level.color
        case .accent: Palette.apps
        case .plain: .primary
        }
    }

    /// Text stays the menu bar's own color unless a figure needs attention.
    private func textColor(_ level: StatLevel) -> Color {
        stat.color == .byLevel && level > .normal ? level.color : .primary
    }
}

/// Everything that's switched on, side by side. Used for the single combined item and the preview in Settings.
@MainActor
struct StatStrip: View {
    let stats: [StatConfig]
    var textSize = MenuBarLayout.TextSize.regular

    var body: some View {
        HStack(spacing: 10) {
            ForEach(stats) { StatItemView(stat: $0, textSize: textSize) }
        }
        .fixedSize()
    }
}
