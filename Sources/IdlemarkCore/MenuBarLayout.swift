import Foundation

/// One figure that can sit in the menu bar.
public enum StatKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case memory, cpu, gpu, network, diskActivity, storage, swap, battery

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .memory: "Memory"
        case .cpu: "CPU"
        case .gpu: "GPU"
        case .network: "Network"
        case .diskActivity: "Disk activity"
        case .storage: "Storage"
        case .swap: "Swap"
        case .battery: "Battery"
        }
    }

    /// The short label shown when Label is set to text.
    public var shortLabel: String {
        switch self {
        case .memory: "RAM"
        case .cpu: "CPU"
        case .gpu: "GPU"
        case .network: "NET"
        case .diskActivity: "I/O"
        case .storage: "SSD"
        case .swap: "SWP"
        case .battery: "BAT"
        }
    }

    /// Ways this figure can be drawn. The first is the default.
    public var styles: [StatStyle] {
        switch self {
        case .memory, .cpu, .gpu: [.text, .ring, .bar, .graph]
        case .network, .diskActivity: [.text, .graph]
        case .storage, .battery: [.text, .ring, .bar]
        case .swap: [.text, .bar, .graph]
        }
    }

    /// What can be shown as the number. The first is the default.
    public var values: [StatValue] {
        switch self {
        case .memory: [.usedPercent, .usedAmount, .freeAmount]
        case .cpu, .gpu, .battery: [.percent]
        case .network: [.upAndDown, .downOnly, .combined]
        case .diskActivity: [.readAndWrite, .combined]
        case .storage: [.freeAmount, .usedPercent]
        case .swap: [.usedAmount]
        }
    }
}

public enum StatStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case text, ring, bar, graph
    public var id: String { rawValue }
    public var title: String { rawValue.capitalized }
}

public enum StatValue: String, Codable, CaseIterable, Identifiable, Sendable {
    case percent, usedPercent, usedAmount, freeAmount, upAndDown, downOnly, readAndWrite, combined
    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .percent: "Percent"
        case .usedPercent: "Used %"
        case .usedAmount: "Used"
        case .freeAmount: "Free"
        case .upAndDown: "Up and down"
        case .downOnly: "Down only"
        case .readAndWrite: "Read and write"
        case .combined: "Combined"
        }
    }
}

public enum StatLabel: String, Codable, CaseIterable, Identifiable, Sendable {
    case icon, text, none
    public var id: String { rawValue }
}

public enum StatColor: String, Codable, CaseIterable, Identifiable, Sendable {
    /// Green, orange or red depending on how high the figure is.
    case byLevel
    case accent
    /// The menu bar's own text color.
    case plain
    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .byLevel: "By level"
        case .accent: "Accent"
        case .plain: "Plain"
        }
    }
}

/// How one figure looks in the menu bar.
public struct StatConfig: Codable, Equatable, Identifiable, Sendable {
    public var kind: StatKind
    public var isEnabled: Bool
    public var style: StatStyle
    public var value: StatValue
    public var label: StatLabel
    public var color: StatColor

    public var id: StatKind { kind }

    public init(
        kind: StatKind, isEnabled: Bool = false, style: StatStyle? = nil, value: StatValue? = nil,
        label: StatLabel = .text, color: StatColor = .byLevel
    ) {
        self.kind = kind
        self.isEnabled = isEnabled
        self.style = style ?? kind.styles[0]
        self.value = value ?? kind.values[0]
        self.label = label
        self.color = color
    }

    /// Replaces anything this kind doesn't support with its default.
    public var normalized: StatConfig {
        var copy = self
        if !kind.styles.contains(style) { copy.style = kind.styles[0] }
        if !kind.values.contains(value) { copy.value = kind.values[0] }
        return copy
    }
}

/// Everything about the menu bar items, saved as one value.
public struct MenuBarLayout: Codable, Equatable, Sendable {
    public enum Grouping: String, Codable, CaseIterable, Identifiable, Sendable {
        case separate, combined
        public var id: String { rawValue }
    }

    public enum TextSize: String, Codable, CaseIterable, Identifiable, Sendable {
        case regular, small
        public var id: String { rawValue }
    }

    public enum ClickAction: String, Codable, CaseIterable, Identifiable, Sendable {
        case panel, freeUp, openWindow
        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .panel: "Show the Idlemark panel"
            case .freeUp: "Free Up Memory"
            case .openWindow: "Open Idlemark"
            }
        }
    }

    public static let intervals = [1, 2, 3, 5, 10]

    /// In the order they appear, left to right.
    public var stats: [StatConfig]
    public var grouping: Grouping
    public var seconds: Int
    public var textSize: TextSize
    public var click: ClickAction

    public init(
        stats: [StatConfig], grouping: Grouping = .separate, seconds: Int = 2, textSize: TextSize = .regular,
        click: ClickAction = .panel
    ) {
        self.stats = stats
        self.grouping = grouping
        self.seconds = seconds
        self.textSize = textSize
        self.click = click
    }

    /// Only memory, as in Idlemark 1.0.
    public static let standard = MenuBarLayout(
        stats: StatKind.allCases.map { StatConfig(kind: $0, isEnabled: $0 == .memory) })

    public var enabled: [StatConfig] { stats.filter(\.isEnabled) }

    public func config(for kind: StatKind) -> StatConfig {
        stats.first { $0.kind == kind } ?? StatConfig(kind: kind)
    }

    /// Every kind exactly once, unknown values replaced, interval within range.
    public var normalized: MenuBarLayout {
        var seen = Set<StatKind>()
        var list: [StatConfig] = []
        for stat in stats where seen.insert(stat.kind).inserted {
            list.append(stat.normalized)
        }
        for kind in StatKind.allCases where !seen.contains(kind) {
            list.append(StatConfig(kind: kind))
        }
        var copy = self
        copy.stats = list
        copy.seconds = Self.intervals.contains(seconds) ? seconds : 2
        return copy
    }

    public mutating func update(_ kind: StatKind, _ change: (inout StatConfig) -> Void) {
        guard let index = stats.firstIndex(where: { $0.kind == kind }) else { return }
        change(&stats[index])
        stats[index] = stats[index].normalized
    }

    public mutating func move(from source: IndexSet, to destination: Int) {
        let moving = source.sorted().map { stats[$0] }
        var rest = stats.enumerated().filter { !source.contains($0.offset) }.map(\.element)
        let before = source.filter { $0 < destination }.count
        rest.insert(contentsOf: moving, at: min(rest.count, max(0, destination - before)))
        stats = rest
    }

    // MARK: - Saving

    public func encoded() -> Data? { try? JSONEncoder().encode(self) }

    /// A saved layout, or nil if there is none or it can't be read.
    public static func decode(_ data: Data?) -> MenuBarLayout? {
        guard let data, let layout = try? JSONDecoder().decode(MenuBarLayout.self, from: data) else { return nil }
        return layout.normalized
    }

    /// Idlemark 1.0 had a single "Display" choice: icon only, percent or amount.
    public static func migrating(legacyStyle: String?) -> MenuBarLayout {
        var layout = standard
        layout.update(.memory) { memory in
            switch legacyStyle {
            case "icon": memory.style = .ring
            case "amount": memory.value = .usedAmount
            default: break
            }
        }
        return layout
    }
}

/// The latest reading of every figure. Nil where it isn't known, such as GPU on a Mac that doesn't report it.
public struct StatReadings: Equatable, Sendable {
    public var memoryUsed: UInt64 = 0
    public var memoryTotal: UInt64 = 0
    public var memoryPressure = MemoryPressure.normal
    public var cpu = 0.0
    public var gpu: Double?
    public var networkUp = 0.0
    public var networkDown = 0.0
    public var diskRead = 0.0
    public var diskWrite = 0.0
    public var storageFree: UInt64 = 0
    public var storageTotal: UInt64 = 0
    public var swapUsed: UInt64 = 0
    public var battery: Double?
    public var isCharging = false

    public init() {}

    public var memoryFraction: Double {
        memoryTotal == 0 ? 0 : min(1, Double(memoryUsed) / Double(memoryTotal))
    }

    public var storageUsedFraction: Double {
        storageTotal == 0 ? 0 : min(1, Double(storageTotal - min(storageTotal, storageFree)) / Double(storageTotal))
    }
}

public enum StatLevel: Int, Comparable, Sendable {
    case normal, warning, critical
    public static func < (a: StatLevel, b: StatLevel) -> Bool { a.rawValue < b.rawValue }
}

/// Turns readings into what the menu bar shows.
public enum StatText {
    /// One line, or two for rates: up then down, or write then read.
    public static func lines(_ stat: StatConfig, _ r: StatReadings) -> [String] {
        switch (stat.kind, stat.value) {
        case (.memory, .usedAmount): [Format.bytes(r.memoryUsed)]
        case (.memory, .freeAmount): [Format.bytes(r.memoryTotal - min(r.memoryTotal, r.memoryUsed))]
        case (.memory, _): [percent(r.memoryFraction)]
        case (.cpu, _): [percent(r.cpu)]
        case (.gpu, _): [r.gpu.map(percent) ?? "–"]
        case (.network, .downOnly): [rate(r.networkDown)]
        case (.network, .combined): [rate(r.networkUp + r.networkDown)]
        case (.network, _): [rate(r.networkUp), rate(r.networkDown)]
        case (.diskActivity, .combined): [rate(r.diskRead + r.diskWrite)]
        case (.diskActivity, _): [rate(r.diskWrite), rate(r.diskRead)]
        case (.storage, .usedPercent): [percent(r.storageUsedFraction)]
        case (.storage, _): [Format.disk(r.storageFree)]
        case (.swap, _): [Format.bytes(r.swapUsed)]
        case (.battery, _): [r.battery.map(percent) ?? "–"]
        }
    }

    /// The widest text each line can ever show, so the menu bar can reserve that much room and items don't shift
    /// as values change. Digits are drawn equal-width, so 8s stand in for any digit.
    public static func widest(_ stat: StatConfig) -> [[String]] {
        let percent = ["100%"]
        let bytes = ["888 KB", "888 MB", "88.8 GB", "888 GB"]
        let rates = ["888 KB/s", "88.8 MB/s", "888 MB/s", "8.8 GB/s"]
        let disk = ["888 KB", "888 MB", "88.8 GB", "8888 GB"]
        switch (stat.kind, stat.value) {
        case (.memory, .usedAmount), (.memory, .freeAmount), (.swap, _): return [bytes]
        case (.storage, .freeAmount): return [disk]
        case (.network, .downOnly), (.network, .combined), (.diskActivity, .combined): return [rates]
        case (.network, _), (.diskActivity, _): return [rates, rates]
        default: return [percent]
        }
    }

    /// 0...1, for rings, bars and graphs. Rates have no top, so they're measured against `peak`.
    public static func fraction(_ kind: StatKind, _ r: StatReadings, peak: Double = 1) -> Double {
        let value: Double
        switch kind {
        case .memory: value = r.memoryFraction
        case .cpu: value = r.cpu
        case .gpu: value = r.gpu ?? 0
        case .network: value = (r.networkUp + r.networkDown) / max(peak, 1)
        case .diskActivity: value = (r.diskRead + r.diskWrite) / max(peak, 1)
        case .storage: value = r.storageUsedFraction
        case .swap: value = r.memoryTotal == 0 ? 0 : Double(r.swapUsed) / Double(r.memoryTotal)
        case .battery: value = r.battery ?? 0
        }
        return min(1, max(0, value))
    }

    /// The raw amount a graph plots before scaling. Rates are bytes per second.
    public static func rawValue(_ kind: StatKind, _ r: StatReadings) -> Double {
        switch kind {
        case .network: r.networkUp + r.networkDown
        case .diskActivity: r.diskRead + r.diskWrite
        default: fraction(kind, r)
        }
    }

    public static func level(_ kind: StatKind, _ r: StatReadings) -> StatLevel {
        switch kind {
        case .memory:
            switch r.memoryPressure {
            case .normal: return .normal
            case .warning: return .warning
            case .critical: return .critical
            }
        case .cpu, .gpu:
            let value = fraction(kind, r)
            return value >= 0.9 ? .critical : value >= 0.7 ? .warning : .normal
        case .storage:
            let free = 1 - r.storageUsedFraction
            return free < 0.05 ? .critical : free < 0.15 ? .warning : .normal
        case .swap:
            let share = fraction(.swap, r)
            return share >= 0.5 ? .critical : share >= 0.25 ? .warning : .normal
        case .battery:
            guard let level = r.battery, !r.isCharging else { return .normal }
            return level < 0.1 ? .critical : level < 0.2 ? .warning : .normal
        case .network, .diskActivity:
            return .normal
        }
    }

    public static func percent(_ value: Double) -> String { "\(Int((min(1, max(0, value)) * 100).rounded()))%" }

    /// Compact, for the menu bar: 0 KB/s, 340 KB/s, 1.2 MB/s.
    public static func rate(_ bytesPerSecond: Double) -> String {
        let kilobytes = max(0, bytesPerSecond) / 1024
        if kilobytes < 1000 { return "\(Int(kilobytes.rounded())) KB/s" }
        let megabytes = kilobytes / 1024
        if megabytes < 100 { return String(format: "%.1f MB/s", megabytes) }
        if megabytes < 1000 { return "\(Int(megabytes.rounded())) MB/s" }
        return String(format: "%.1f GB/s", megabytes / 1024)
    }
}
