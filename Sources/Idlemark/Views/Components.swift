import AppKit
import IdlemarkCore
import SwiftUI

/// Chart colors, checked for color-blind readers in light and dark mode.
enum Palette {
    static let apps = adaptive(light: 0x257DE0, dark: 0x338CED)
    static let system = adaptive(light: 0xF47230, dark: 0xE76624)
    static let compressed = adaptive(light: 0x00B894, dark: 0x00A888)
    static let cached = Color.secondary.opacity(0.45)
    static let track = Color.secondary.opacity(0.16)
    static let card = Color.secondary.opacity(0.08)

    private static func adaptive(light: UInt32, dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            let hex = isDark ? dark : light
            return NSColor(
                srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255,
                alpha: 1
            )
        })
    }
}

extension MemoryPressure {
    var title: String {
        switch self {
        case .normal: "Memory is fine"
        case .warning: "Memory is getting tight"
        case .critical: "Memory is running low"
        }
    }

    var symbol: String {
        switch self {
        case .normal: "checkmark.circle.fill"
        case .warning: "exclamationmark.circle.fill"
        case .critical: "exclamationmark.triangle.fill"
        }
    }

    var color: Color {
        switch self {
        case .normal: .green
        case .warning: .orange
        case .critical: .red
        }
    }
}

extension View {
    /// The soft rounded panel used throughout the app.
    func card(padding: CGFloat = 12) -> some View {
        self.padding(padding)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

/// Shared timings. All motion stops when Reduce Motion is on in System Settings.
@MainActor
enum Motion {
    private static var isReduced: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    /// For values that change by themselves.
    static var smooth: Animation? { isReduced ? nil : .smooth(duration: 0.5) }
    /// For responses to a click.
    static var snappy: Animation? { isReduced ? nil : .snappy(duration: 0.28) }
    static var hover: Animation? { isReduced ? nil : .easeOut(duration: 0.12) }
}

/// Text whose digits roll when the value changes.
struct RollingText: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .monospacedDigit()
            .contentTransition(.numericText())
            .animation(Motion.smooth, value: text)
    }
}

/// The last minute as a small graph, newest on the right.
struct Sparkline: View {
    /// Each 0...1.
    let values: [Double]
    let color: Color
    /// Points across the full width.
    var fixedLength = History.length

    var body: some View {
        ZStack {
            SparkShape(values: values, length: fixedLength, isFilled: true)
                .fill(LinearGradient(
                    colors: [color.opacity(0.28), color.opacity(0.02)], startPoint: .top, endPoint: .bottom))
            SparkShape(values: values, length: fixedLength, isFilled: false)
                .stroke(color, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
        }
        .accessibilityHidden(true)
    }
}

private struct SparkShape: Shape {
    let values: [Double]
    let length: Int
    let isFilled: Bool

    func path(in rect: CGRect) -> Path {
        guard values.count > 1 else { return Path() }
        let step = rect.width / CGFloat(max(2, length) - 1)
        let start = rect.maxX - step * CGFloat(values.count - 1)
        var path = Path()
        for (index, value) in values.enumerated() {
            let point = CGPoint(
                x: start + step * CGFloat(index),
                y: rect.maxY - rect.height * CGFloat(min(1, max(0, value)))
            )
            if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        if isFilled {
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            path.addLine(to: CGPoint(x: start, y: rect.maxY))
            path.closeSubpath()
        }
        return path
    }
}

/// One live figure with its last minute underneath.
struct StatTile: View {
    let label: String
    let value: String
    let history: [Double]
    let color: Color
    let help: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            RollingText(value).font(.title3.weight(.semibold)).lineLimit(1)
            Sparkline(values: history, color: color).frame(height: 24).padding(.top, 4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 10)
        .help(help + " The graph shows the last minute.")
        .accessibilityElement(children: .combine)
    }
}

/// A ring that fills with use and takes the color of the current state.
struct GaugeRing: View {
    let fraction: Double
    let color: Color
    var size: CGFloat = 58

    var body: some View {
        ZStack {
            Circle().stroke(Palette.track, lineWidth: 6)
            Circle()
                .trim(from: 0, to: min(1, max(0, fraction)))
                .stroke(color, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(Motion.smooth, value: fraction)
                .animation(Motion.smooth, value: color)
            RollingText("\(Int((fraction * 100).rounded()))%").font(.callout.weight(.semibold))
        }
        .padding(3)
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(Int((fraction * 100).rounded())) percent used")
    }
}

/// How large a row is compared with the largest one.
struct ShareBar: View {
    let fraction: Double
    var width: CGFloat = 64

    var body: some View {
        ZStack(alignment: .leading) {
            Capsule().fill(Palette.track)
            Capsule().fill(Palette.apps)
                .frame(width: max(4, width * min(1, max(0, fraction))))
                .animation(Motion.smooth, value: fraction)
        }
        .frame(width: width, height: 5)
        .accessibilityHidden(true)
    }
}

/// The result line at the bottom of the window, with an optional action beside it.
struct FooterBar<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 12) { content }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
        }
    }
}

/// The whole of the Mac's memory as one bar.
struct MemoryBar: View {
    struct Part: Identifiable {
        var id: String { name }
        var name: String
        var bytes: UInt64
        var color: Color
        var help: String
    }

    let memory: MemoryStats
    var showsLegend = true

    private var parts: [Part] {
        [
            Part(name: "Apps", bytes: memory.apps, color: Palette.apps,
                 help: "Used by apps and their helpers."),
            Part(name: "System", bytes: memory.wired, color: Palette.system,
                 help: "Used by macOS itself. Can't be freed."),
            Part(name: "Compressed", bytes: memory.compressed, color: Palette.compressed,
                 help: "Squeezed by macOS to make room."),
            Part(name: "Cached", bytes: memory.cached, color: Palette.cached,
                 help: "Recently used files. macOS hands this back as soon as an app needs it."),
        ]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            GeometryReader { proxy in
                HStack(spacing: 2) {
                    ForEach(parts) { part in
                        Rectangle()
                            .fill(part.color)
                            .frame(width: width(of: part, in: proxy.size.width))
                            .help("\(part.name): \(Format.bytes(part.bytes)). \(part.help)")
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .background(Palette.track)
                .clipShape(Capsule())
                .animation(Motion.smooth, value: memory)
            }
            .frame(height: 10)

            if showsLegend {
                HStack(spacing: 16) {
                    ForEach(parts) { part in
                        legend(part.name, part.bytes, part.color).help(part.help)
                    }
                    legend("Free", memory.free, Palette.track)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Memory")
        .accessibilityValue(
            (parts.map { "\($0.name) \(Format.bytes($0.bytes))" } + ["Free \(Format.bytes(memory.free))"])
                .joined(separator: ", ")
        )
    }

    private func width(of part: Part, in total: CGFloat) -> CGFloat {
        guard memory.total > 0 else { return 0 }
        let available = max(0, total - CGFloat(parts.count) * 2)
        return available * min(1, CGFloat(part.bytes) / CGFloat(memory.total))
    }

    private func legend(_ name: String, _ bytes: UInt64, _ color: Color) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(name).foregroundStyle(.secondary)
            RollingText(Format.bytes(bytes))
        }
        .font(.caption)
        .lineLimit(1)
        .fixedSize()
    }
}

/// App and file icons. The cache empties itself when memory is short.
@MainActor
enum IconStore {
    private static let icons: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 200
        return cache
    }()

    static func icon(for path: String) -> NSImage {
        if let icon = icons.object(forKey: path as NSString) { return icon }
        let icon = NSWorkspace.shared.icon(forFile: path)
        icon.size = NSSize(width: 32, height: 32)
        icons.setObject(icon, forKey: path as NSString)
        return icon
    }
}

@MainActor
struct RowIcon: View {
    let path: String?
    let fallback: String
    var size: CGFloat = 28

    var body: some View {
        Group {
            if let path {
                Image(nsImage: IconStore.icon(for: path)).resizable()
            } else {
                Image(systemName: fallback)
                    .font(.system(size: size * 0.5))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Tells the monitor whether a window can actually be seen. Covered, minimized and closed windows
/// all count as hidden, which is what lets the app go quiet.
struct VisibilityReporter: NSViewRepresentable {
    let name: String

    func makeNSView(context: Context) -> ReporterView { ReporterView(name: name) }
    func updateNSView(_ view: ReporterView, context: Context) {}

    final class ReporterView: NSView {
        private let name: String

        init(name: String) {
            self.name = name
            super.init(frame: .zero)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("Not used") }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            NotificationCenter.default.removeObserver(self)
            if let window {
                NotificationCenter.default.addObserver(
                    self, selector: #selector(report),
                    name: NSWindow.didChangeOcclusionStateNotification, object: window
                )
            }
            report()
        }

        @objc private func report() {
            let visible = window?.occlusionState.contains(.visible) ?? false
            Monitor.shared.setViewer(name, visible: visible)
        }
    }
}
