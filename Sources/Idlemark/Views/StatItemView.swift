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

/// One figure as it sits in the menu bar.
@MainActor
struct StatItemView: View {
    let stat: StatConfig
    var textSize = MenuBarLayout.TextSize.regular
    private var stats: MenuBarStats { .shared }

    var body: some View {
        let readings = stats.readings
        let lines = StatText.lines(stat, readings)
        let level = StatText.level(stat.kind, readings)
        HStack(spacing: 4) {
            label
            switch stat.style {
            case .text:
                text(lines, level: level)
            case .ring:
                ring(fraction(readings), level: level)
                text(lines, level: level)
            case .bar:
                bar(fraction(readings), level: level)
            case .graph:
                Sparkline(values: stats.graph(of: stat.kind), color: graphicColor(level), fixedLength: MenuBarStats.historyLength)
                    .frame(width: 34, height: 14)
            }
        }
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(stat.kind.title) \(lines.joined(separator: ", "))")
    }

    private func fraction(_ readings: StatReadings) -> Double {
        StatText.fraction(stat.kind, readings, peak: stats.peak(of: stat.kind))
    }

    @ViewBuilder
    private var label: some View {
        switch stat.label {
        case .icon:
            Image(systemName: stat.kind.symbol)
                .font(.system(size: textSize == .small ? 10 : 12, weight: .medium))
        case .text:
            Text(stat.kind.shortLabel)
                .font(.system(size: 8, weight: .bold))
                .foregroundStyle(.secondary)
        case .none:
            EmptyView()
        }
    }

    @ViewBuilder
    private func text(_ lines: [String], level: StatLevel) -> some View {
        let color = textColor(level)
        if lines.count > 1 {
            VStack(alignment: .leading, spacing: -1) {
                ForEach(lines, id: \.self) { Text($0) }
            }
            .font(.system(size: 9, weight: .semibold).monospacedDigit())
            .foregroundStyle(color)
        } else {
            Text(lines.first ?? "")
                .font(.system(size: textSize == .small ? 10 : 12, weight: .semibold).monospacedDigit())
                .foregroundStyle(color)
        }
    }

    private func ring(_ fraction: Double, level: StatLevel) -> some View {
        ZStack {
            Circle().stroke(Color.primary.opacity(0.22), lineWidth: 2.4)
            Circle()
                .trim(from: 0, to: fraction)
                .stroke(graphicColor(level), style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: 12, height: 12)
    }

    private func bar(_ fraction: Double, level: StatLevel) -> some View {
        ZStack(alignment: .leading) {
            Capsule().fill(Color.primary.opacity(0.22))
            Capsule().fill(graphicColor(level)).frame(width: max(3, 32 * fraction))
        }
        .frame(width: 32, height: 6)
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
