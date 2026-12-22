import Darwin
import Foundation
import IdlemarkCore
import IOKit
import IOKit.ps
import Observation

/// Keeps the menu bar figures current. Only figures that are shown are read, so a hidden one costs nothing.
@Observable
@MainActor
final class MenuBarStats {
    static let shared = MenuBarStats()

    /// Points kept for graphs.
    static let historyLength = 30

    var layout = Prefs.menuBarLayout {
        didSet {
            guard layout != oldValue else { return }
            Prefs.menuBarLayout = layout
            restart()
            onLayoutChange?()
        }
    }

    /// Settings is showing every figure's preview, so read them all.
    var isPreviewing = false {
        didSet { if isPreviewing != oldValue { restart() } }
    }

    private(set) var readings = StatReadings()
    /// Raw values per figure, newest last. Rates are bytes per second; everything else is 0...1.
    private(set) var history: [StatKind: [Double]] = [:]

    /// Set by the menu bar controller, which rebuilds its items.
    @ObservationIgnored var onLayoutChange: (() -> Void)?
    @ObservationIgnored private let sampler = StatsSampler()
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var isDemo = false

    private init() {}

    /// The figures that need reading right now.
    private var needed: Set<StatKind> {
        if isPreviewing { return Set(StatKind.allCases) }
        return Prefs.showMenuBar ? Set(layout.enabled.map(\.kind)) : []
    }

    func restart() {
        loop?.cancel()
        loop = nil
        let kinds = needed
        guard !kinds.isEmpty, !isDemo else { return }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                let fresh = await self.sampler.read(kinds)
                if Task.isCancelled { return }
                self.record(fresh, kinds: kinds)
                let seconds = self.layout.seconds
                try? await Task.sleep(for: .seconds(seconds), tolerance: .milliseconds(seconds * 200))
            }
        }
    }

    private func record(_ fresh: StatReadings, kinds: Set<StatKind>) {
        readings = fresh
        for kind in kinds {
            var values = history[kind] ?? []
            values.append(StatText.rawValue(kind, fresh))
            if values.count > Self.historyLength { values.removeFirst(values.count - Self.historyLength) }
            history[kind] = values
        }
    }

    /// The highest rate in the graph's window, so a rate's ring, bar or graph has something to be measured against.
    func peak(of kind: StatKind) -> Double {
        max(history[kind]?.max() ?? 0, 64 * 1024)
    }

    /// Each 0...1, for a graph.
    func graph(of kind: StatKind) -> [Double] {
        let values = history[kind] ?? []
        switch kind {
        case .network, .diskActivity:
            let top = peak(of: kind)
            return values.map { $0 / top }
        default:
            return values
        }
    }

    /// Sample figures for the README screenshots.
    func showDemo() {
        isDemo = true
        loop?.cancel()
        var r = StatReadings()
        r.memoryTotal = 16 << 30
        r.memoryUsed = UInt64(11.1 * 1_073_741_824)
        r.memoryPressure = .warning
        r.cpu = 0.27
        r.gpu = 0.12
        r.networkUp = 12 * 1024
        r.networkDown = 1.4 * 1024 * 1024
        r.diskRead = 2.1 * 1024 * 1024
        r.diskWrite = 640 * 1024
        r.storageTotal = 994_000_000_000
        r.storageFree = 212_000_000_000
        r.swapUsed = UInt64(1.2 * 1_073_741_824)
        r.battery = 0.82
        readings = r
        let wave = (0..<Self.historyLength).map { Double($0) }
        history[.memory] = wave.map { 0.62 + 0.07 * sin($0 / 4) }
        history[.cpu] = wave.map { 0.2 + 0.15 * abs(sin($0 / 3)) }
        history[.gpu] = wave.map { 0.1 + 0.05 * abs(sin($0 / 5)) }
        history[.network] = wave.map { (0.4 + 0.6 * abs(sin($0 / 2))) * 1.4 * 1024 * 1024 }
        history[.diskActivity] = wave.map { (0.2 + 0.8 * abs(cos($0 / 3))) * 2.7 * 1024 * 1024 }
        history[.swap] = wave.map { _ in 0.075 }
        var layout = MenuBarLayout.standard
        layout.move(from: IndexSet(integer: layout.stats.firstIndex { $0.kind == .storage }!), to: 0)
        layout.update(.storage) { $0.isEnabled = true; $0.value = .usedPercent; $0.color = .plain }
        layout.update(.memory) { $0.color = .plain }
        layout.update(.cpu) { $0.isEnabled = true; $0.color = .plain }
        layout.update(.network) { $0.isEnabled = true; $0.label = .none }
        self.layout = layout
    }
}

/// Reads the figures from the kernel and IOKit, on its own queue.
final class StatsSampler: @unchecked Sendable {
    private let queue = DispatchQueue(label: "dev.satheez.idlemark.stats", qos: .utility)
    /// A separate sampler, so its CPU readings don't disturb the main window's.
    private let system = SystemSampler()

    private var lastNetwork: (counts: [String: (up: UInt32, down: UInt32)], time: UInt64)?
    private var lastDisk: (read: UInt64, write: UInt64, time: UInt64)?
    private var storage: (free: UInt64, total: UInt64, time: UInt64)?

    func read(_ kinds: Set<StatKind>) async -> StatReadings {
        var readings = StatReadings()
        if !kinds.isDisjoint(with: [.memory, .cpu, .swap]) {
            let totals = await system.sampleTotals()
            readings.memoryUsed = totals.memory.used
            readings.memoryTotal = totals.memory.total
            readings.memoryPressure = totals.memory.pressure
            readings.swapUsed = totals.memory.swapUsed
            readings.cpu = totals.cpu
        }
        let rest = await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: self.readOthers(kinds)) }
        }
        readings.gpu = rest.gpu
        readings.networkUp = rest.networkUp
        readings.networkDown = rest.networkDown
        readings.diskRead = rest.diskRead
        readings.diskWrite = rest.diskWrite
        readings.storageFree = rest.storageFree
        readings.storageTotal = rest.storageTotal
        readings.battery = rest.battery
        readings.isCharging = rest.isCharging
        return readings
    }

    private func readOthers(_ kinds: Set<StatKind>) -> StatReadings {
        var r = StatReadings()
        if kinds.contains(.gpu) { r.gpu = Self.gpuUtilization() }
        if kinds.contains(.network) { (r.networkUp, r.networkDown) = networkRates() }
        if kinds.contains(.diskActivity) { (r.diskRead, r.diskWrite) = diskRates() }
        if kinds.contains(.storage) { (r.storageFree, r.storageTotal) = storageSpace() }
        if kinds.contains(.battery) { (r.battery, r.isCharging) = Self.battery() }
        return r
    }

    private static var now: UInt64 { clock_gettime_nsec_np(CLOCK_UPTIME_RAW) }

    // MARK: - Network

    /// Wi-Fi, Ethernet and cellular only. Tunnels and AirDrop links would count the same traffic twice.
    private static func isCounted(_ name: String) -> Bool {
        name.hasPrefix("en") || name.hasPrefix("pdp_ip")
    }

    private func networkRates() -> (up: Double, down: Double) {
        var first: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&first) == 0, let first else { return (0, 0) }
        defer { freeifaddrs(first) }

        var counts: [String: (up: UInt32, down: UInt32)] = [:]
        var pointer: UnsafeMutablePointer<ifaddrs>? = first
        while let entry = pointer {
            defer { pointer = entry.pointee.ifa_next }
            guard let address = entry.pointee.ifa_addr, address.pointee.sa_family == UInt8(AF_LINK),
                  let data = entry.pointee.ifa_data else { continue }
            let name = String(cString: entry.pointee.ifa_name)
            guard Self.isCounted(name) else { continue }
            let stats = data.assumingMemoryBound(to: if_data.self).pointee
            counts[name] = (stats.ifi_obytes, stats.ifi_ibytes)
        }

        let time = Self.now
        defer { lastNetwork = (counts, time) }
        guard let last = lastNetwork, time > last.time else { return (0, 0) }
        let seconds = Double(time - last.time) / 1e9
        var up: UInt64 = 0
        var down: UInt64 = 0
        for (name, count) in counts {
            guard let before = last.counts[name] else { continue }
            // The counters are 32-bit and wrap around; subtracting with wrap-around still gives the change.
            up += UInt64(count.up &- before.up)
            down += UInt64(count.down &- before.down)
        }
        return (Double(up) / seconds, Double(down) / seconds)
    }

    // MARK: - Disk activity

    private func diskRates() -> (read: Double, write: Double) {
        var read: UInt64 = 0
        var write: UInt64 = 0
        Self.forEachService("IOBlockStorageDriver") { entry in
            guard let stats = Self.property(entry, "Statistics") as? [String: Any] else { return }
            read += (stats["Bytes (Read)"] as? NSNumber)?.uint64Value ?? 0
            write += (stats["Bytes (Write)"] as? NSNumber)?.uint64Value ?? 0
        }
        let time = Self.now
        defer { lastDisk = (read, write, time) }
        guard let last = lastDisk, time > last.time, read >= last.read, write >= last.write else { return (0, 0) }
        let seconds = Double(time - last.time) / 1e9
        return (Double(read - last.read) / seconds, Double(write - last.write) / seconds)
    }

    // MARK: - GPU

    private static func gpuUtilization() -> Double? {
        var highest: Double?
        forEachService("IOAccelerator") { entry in
            guard let stats = property(entry, "PerformanceStatistics") as? [String: Any],
                  let value = (stats["Device Utilization %"] as? NSNumber)?.doubleValue else { return }
            highest = max(highest ?? 0, value / 100)
        }
        return highest
    }

    // MARK: - Storage

    /// Space on the startup disk. Changes slowly, so it's read at most every 15 seconds.
    private func storageSpace() -> (free: UInt64, total: UInt64) {
        let time = Self.now
        if let storage, time - storage.time < 15_000_000_000 { return (storage.free, storage.total) }
        let keys: Set<URLResourceKey> = [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]
        let values = try? URL(fileURLWithPath: "/").resourceValues(forKeys: keys)
        let free = UInt64(max(0, values?.volumeAvailableCapacityForImportantUsage ?? 0))
        let total = UInt64(max(0, values?.volumeTotalCapacity ?? 0))
        storage = (free, total, time)
        return (free, total)
    }

    // MARK: - Battery

    private static func battery() -> (level: Double?, charging: Bool) {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return (nil, false) }
        for source in sources {
            guard let description = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  description[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let current = description[kIOPSCurrentCapacityKey] as? Int,
                  let maximum = description[kIOPSMaxCapacityKey] as? Int, maximum > 0 else { continue }
            let charging = description[kIOPSIsChargingKey] as? Bool ?? false
            return (Double(current) / Double(maximum), charging)
        }
        return (nil, false)
    }

    // MARK: - IOKit

    private static func forEachService(_ className: String, _ body: (io_registry_entry_t) -> Void) {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(className), &iterator) == KERN_SUCCESS
        else { return }
        defer { IOObjectRelease(iterator) }
        while case let entry = IOIteratorNext(iterator), entry != 0 {
            body(entry)
            IOObjectRelease(entry)
        }
    }

    private static func property(_ entry: io_registry_entry_t, _ key: String) -> Any? {
        IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }
}
