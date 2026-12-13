import Foundation

public struct IdlePolicy: Equatable, Sendable {
    /// Unused for this long before an app counts as idle.
    public var idleAfter: TimeInterval
    /// Apps smaller than this aren't worth suggesting.
    public var minimumMemory: UInt64
    /// Average CPU (percent of one core) above which an app is working, not idle.
    public var busyCPU: Double
    /// Average disk writes (bytes per second) above which an app is working, not idle.
    /// Reads don't count: when memory is short, even an idle app's pages are read back from swap.
    public var busyDisk: Double
    /// `ProcessGroup.ruleKey`s that are never suggested.
    public var protectedKeys: Set<String>

    public init(
        idleAfter: TimeInterval = 30 * 60, minimumMemory: UInt64 = 100 << 20,
        busyCPU: Double = 3, busyDisk: Double = 500_000, protectedKeys: Set<String> = []
    ) {
        self.idleAfter = idleAfter
        self.minimumMemory = minimumMemory
        self.busyCPU = busyCPU
        self.busyDisk = busyDisk
        self.protectedKeys = protectedKeys
    }
}

public enum ActivityStatus: Equatable, Sendable {
    /// The app in front right now.
    case inUse
    /// Not in front, but playing, downloading, or computing.
    case working
    /// Not doing anything, but not for long enough to call idle.
    case quiet(TimeInterval)
    case idle(TimeInterval)

    public var isIdle: Bool {
        if case .idle = self { return true }
        return false
    }
}

/// Remembers how long each app has gone without being used or doing any work.
///
/// Time is added up between checks instead of read off the clock, and one check can add at most
/// `maximumStep`. Hours spent asleep therefore don't make every app look idle in the morning.
public struct IdleTracker: Sendable {
    struct Record: Sendable {
        var idleSeconds: TimeInterval = 0
        var averageCPU: Double = 0
        var averageDisk: Double = 0
        var status: ActivityStatus = .quiet(0)
    }

    static let maximumStep: TimeInterval = 60
    /// Averages settle over about a minute, so a brief blip doesn't reset the idle timer.
    static let smoothing: TimeInterval = 60

    private var records: [String: Record] = [:]
    private var lastUpdate: Date?

    public init() {}

    /// - Parameters:
    ///   - usedPIDs: apps that were in front at any point since the last update.
    ///   - awakePIDs: processes asking macOS to stay awake (playing media, in a call, downloading).
    public mutating func update(
        groups: [ProcessGroup], frontPID: Int32?, usedPIDs: Set<Int32> = [],
        awakePIDs: Set<Int32> = [], policy: IdlePolicy, now: Date
    ) {
        let elapsed = max(0, lastUpdate.map { now.timeIntervalSince($0) } ?? 0)
        let step = min(elapsed, Self.maximumStep)
        let weight = 1 - exp(-elapsed / Self.smoothing)
        lastUpdate = now

        var next: [String: Record] = [:]
        next.reserveCapacity(groups.count)
        for group in groups where group.kind != .system {
            var record = records[group.id] ?? Record()
            // Judge repeated helpers one by one. Ten that each do nothing aren't "working" together.
            let copies = Double(max(1, group.copies))
            record.averageCPU += (group.cpu / copies - record.averageCPU) * weight
            record.averageDisk += (group.diskWrites / copies - record.averageDisk) * weight

            let isFront = frontPID == group.mainPID
            let isAwake = group.processes.contains { awakePIDs.contains($0.pid) }
            if isFront || usedPIDs.contains(group.mainPID) {
                record.idleSeconds = 0
                record.status = isFront ? .inUse : .quiet(0)
            } else if isAwake || record.averageCPU >= policy.busyCPU || record.averageDisk >= policy.busyDisk {
                record.idleSeconds = 0
                record.status = .working
            } else {
                record.idleSeconds += step
                record.status = record.idleSeconds >= policy.idleAfter
                    ? .idle(record.idleSeconds) : .quiet(record.idleSeconds)
            }
            next[group.id] = record
        }
        records = next
    }

    /// Nil for macOS's own processes, which are never judged.
    public func status(of group: ProcessGroup) -> ActivityStatus? {
        records[group.id]?.status
    }

    /// Apps and background processes worth quitting, largest first.
    public func suggestions(in groups: [ProcessGroup], policy: IdlePolicy) -> [ProcessGroup] {
        groups
            .filter { group in
                group.kind != .system
                    && group.memory >= policy.minimumMemory
                    && !policy.protectedKeys.contains(group.ruleKey)
                    && (status(of: group)?.isIdle ?? false)
            }
            .sorted { $0.memory > $1.memory }
    }
}
