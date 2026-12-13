import Foundation

/// One running process at one moment.
public struct ProcessSample: Identifiable, Equatable, Sendable {
    public var pid: Int32
    public var parentPID: Int32
    /// The process macOS holds responsible for this one (Safari for its web pages, for example).
    public var responsiblePID: Int32
    public var name: String
    public var path: String
    /// For node, python and the like: the script being run. Empty for everything else.
    public var script: String
    /// Start time in microseconds since 1970. Together with the pid it identifies a process even if the pid is reused.
    public var startKey: UInt64
    public var memory: UInt64
    /// Percent of one CPU core, like Activity Monitor (can go above 100).
    public var cpu: Double
    /// Bytes read plus written per second. Reads include memory coming back from swap.
    public var disk: Double
    /// Bytes written per second. Swapping doesn't count towards this, so it shows real work.
    public var diskWrites: Double
    /// True for processes owned by the logged-in user. Others can be seen but not stopped.
    public var isOwn: Bool

    public var id: String { "\(pid)-\(startKey)" }

    public init(
        pid: Int32, parentPID: Int32 = 1, responsiblePID: Int32? = nil, name: String, path: String = "",
        script: String = "", startKey: UInt64 = 0, memory: UInt64 = 0, cpu: Double = 0, disk: Double = 0,
        diskWrites: Double = 0, isOwn: Bool = true
    ) {
        self.pid = pid
        self.parentPID = parentPID
        self.responsiblePID = responsiblePID ?? pid
        self.name = name
        self.path = path
        self.script = script
        self.startKey = startKey
        self.memory = memory
        self.cpu = cpu
        self.disk = disk
        self.diskWrites = diskWrites
        self.isOwn = isOwn
    }
}

/// An app as macOS lists it: something with a Dock icon or a menu bar presence.
public struct RunningApp: Equatable, Sendable {
    public var pid: Int32
    public var name: String
    public var bundleID: String?
    public var bundlePath: String?
    /// True if it has a Dock icon, false for menu bar and background apps.
    public var hasDockIcon: Bool

    public init(pid: Int32, name: String, bundleID: String? = nil, bundlePath: String? = nil, hasDockIcon: Bool = true) {
        self.pid = pid
        self.name = name
        self.bundleID = bundleID
        self.bundlePath = bundlePath
        self.hasDockIcon = hasDockIcon
    }
}

public enum GroupKind: Sendable {
    /// A normal app with a Dock icon.
    case app
    /// The user's own menu bar apps, servers, command-line tools and helpers.
    case background
    /// Part of macOS, or owned by another user. Never offered for quitting.
    case system
}

/// An app together with all of its helper processes.
public struct ProcessGroup: Identifiable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var kind: GroupKind
    public var mainPID: Int32
    /// What to stop to make the group go away. Usually one process; several for repeated helpers.
    public var roots: [ProcessSample]
    public var bundleID: String?
    public var bundlePath: String?
    /// Largest first.
    public var processes: [ProcessSample]
    public var memory: UInt64
    public var cpu: Double
    public var disk: Double
    public var diskWrites: Double

    /// How many times the same helper is running.
    public var copies: Int { roots.count }

    /// True for helpers whose starter is gone, so macOS has taken them over (their parent is process 1).
    /// Services that macOS starts on purpose look the same, but only once each, so a single process
    /// counts only if it's an `npm exec` helper, which is always started by something else.
    public var isLeftBehind: Bool {
        guard kind == .background else { return false }
        let orphans = roots.filter { $0.parentPID == 1 }
        return orphans.count > 1 || orphans.contains { $0.script.hasPrefix("npm exec") }
    }

    public var isEntirelyLeftBehind: Bool { isLeftBehind && roots.allSatisfy { $0.parentPID == 1 } }

    /// Only the left-behind copies and what they started. A copy that something open still owns isn't included.
    public var leftBehindPart: ProcessGroup? {
        guard isLeftBehind else { return nil }
        if isEntirelyLeftBehind { return self }
        let orphans = roots.filter { $0.parentPID == 1 }
        var included = Set(orphans.map(\.pid))
        // Add children, then their children, until nothing new turns up.
        var sizeBefore = 0
        while included.count != sizeBefore {
            sizeBefore = included.count
            for process in processes where included.contains(process.parentPID) { included.insert(process.pid) }
        }
        guard let main = orphans.first else { return nil }
        return ProcessGroup(
            id: id, name: name, kind: kind, mainPID: main.pid, bundleID: bundleID, bundlePath: bundlePath,
            processes: processes.filter { included.contains($0.pid) }, roots: orphans)
    }

    /// Identifies the app across launches. Used for the "never suggest" list.
    public var ruleKey: String {
        if let bundleID { return bundleID }
        guard let main = processes.first(where: { $0.pid == mainPID }) else { return name }
        return main.script.isEmpty ? main.path : main.path + " " + main.script
    }

    /// True if an app has other programs running inside it: a dev server in a terminal, a language server
    /// in an editor, a virtual machine in Docker. Quitting the app would take those down too.
    public var hostsTools: Bool {
        guard kind == .app else { return false }
        return processes.contains { process in
            guard process.pid != mainPID, !process.path.isEmpty else { return false }
            if process.path.contains("Virtualization.VirtualMachine") { return true }
            return !Grouping.isSystemPath(process.path)
                && !Self.shellPaths.contains { process.path.hasPrefix($0) }
                && !Self.shellNames.contains(process.name)
                && (bundlePath == nil || Grouping.outermostBundle(in: process.path) != bundlePath)
        }
    }

    /// A bare shell prompt isn't doing anything.
    private static let shellPaths = ["/bin/", "/usr/bin/login"]
    static let shellNames: Set<String> = ["zsh", "bash", "fish", "sh", "nu"]

    public init(
        id: String, name: String, kind: GroupKind, mainPID: Int32,
        bundleID: String? = nil, bundlePath: String? = nil, processes: [ProcessSample],
        roots: [ProcessSample]? = nil
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.mainPID = mainPID
        self.bundleID = bundleID
        self.bundlePath = bundlePath
        self.processes = processes.sorted { $0.memory > $1.memory }
        self.roots = roots ?? processes.filter { $0.pid == mainPID }
        self.memory = processes.reduce(0) { $0 + $1.memory }
        self.cpu = processes.reduce(0) { $0 + $1.cpu }
        self.disk = processes.reduce(0) { $0 + $1.disk }
        self.diskWrites = processes.reduce(0) { $0 + $1.diskWrites }
    }
}

/// macOS's own judgement of how short memory is. A better signal than "percent used",
/// because macOS deliberately fills spare memory with cached files.
public enum MemoryPressure: Int, Comparable, Sendable {
    case normal = 1
    case warning = 2
    case critical = 4

    public static func < (a: MemoryPressure, b: MemoryPressure) -> Bool { a.rawValue < b.rawValue }
}

/// Whole-Mac memory, split the same way Activity Monitor splits it.
public struct MemoryStats: Equatable, Sendable {
    public var total: UInt64
    public var apps: UInt64
    public var wired: UInt64
    public var compressed: UInt64
    public var cached: UInt64
    public var swapUsed: UInt64
    public var pressure: MemoryPressure

    public var used: UInt64 { min(total, apps + wired + compressed) }
    public var free: UInt64 { total - min(total, used + cached) }
    public var usedFraction: Double { total == 0 ? 0 : Double(used) / Double(total) }

    public init(
        total: UInt64 = 0, apps: UInt64 = 0, wired: UInt64 = 0, compressed: UInt64 = 0,
        cached: UInt64 = 0, swapUsed: UInt64 = 0, pressure: MemoryPressure = .normal
    ) {
        self.total = total
        self.apps = apps
        self.wired = wired
        self.compressed = compressed
        self.cached = cached
        self.swapUsed = swapUsed
        self.pressure = pressure
    }
}
