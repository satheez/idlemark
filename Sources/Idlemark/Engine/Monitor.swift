import AppKit
import IdlemarkCore
import Observation
import UserNotifications

enum ListFilter: String, CaseIterable, Identifiable {
    case all, apps, idle, background
    var id: String { rawValue }
}

enum AppSection: String, CaseIterable, Identifiable {
    case memory, storage
    var id: String { rawValue }
}

/// Recent whole-Mac readings, oldest first.
struct History: Equatable {
    static let length = 60
    private(set) var memory: [Double] = []
    private(set) var cpu: [Double] = []
    private(set) var swap: [Double] = []

    mutating func add(_ stats: MemoryStats, cpu load: Double) {
        Self.append(stats.usedFraction, to: &memory)
        Self.append(load, to: &cpu)
        Self.append(Double(stats.swapUsed), to: &swap)
    }

    private static func append(_ value: Double, to values: inout [Double]) {
        values.append(value)
        if values.count > length { values.removeFirst(values.count - length) }
    }
}

/// Something the user asked to quit, waiting for a yes.
struct QuitRequest: Identifiable {
    enum Action { case quit, forceQuit, reopen }

    let id = UUID()
    var groups: [ProcessGroup]
    var action: Action
}

/// The app's single source of truth. Samples often while someone is looking, rarely otherwise.
@MainActor
@Observable
final class Monitor {
    static let shared = Monitor()

    private(set) var memory = MemoryStats()
    private(set) var cpu = 0.0
    private(set) var groups: [ProcessGroup] = []
    private(set) var suggestions: [ProcessGroup] = []
    private(set) var isReady = false
    /// Text next to the menu bar icon. Kept apart so the icon redraws only when the text changes.
    private(set) var menuTitle = ""
    private(set) var pressure = MemoryPressure.normal
    /// Result of the last quit, shown at the bottom of the window.
    private(set) var notice: String?

    /// The last minute, one reading a second, for the small graphs.
    private(set) var history = History()

    var section = AppSection.memory
    var filter = ListFilter.all
    var search = ""
    var showsFreeUp = false
    var pendingQuit: QuitRequest?
    private var checkOverrides: [String: Bool] = [:]

    @ObservationIgnored let startedAt = Date()
    @ObservationIgnored private let sampler = SystemSampler()
    @ObservationIgnored private var tracker = IdleTracker()
    @ObservationIgnored private var usedPIDs: Set<Int32> = []
    @ObservationIgnored private var viewers: Set<String> = []
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var liveLoop: Task<Void, Never>?
    @ObservationIgnored private var noticeTimer: Task<Void, Never>?
    @ObservationIgnored private var readings = 0
    @ObservationIgnored private var isObserving = false
    @ObservationIgnored private var lastAlert: Date?
    /// Set only by the screenshot tour: fixed sample data, and no readings of the real Mac.
    @ObservationIgnored private var demoStatuses: [String: ActivityStatus]?

    /// How often to check while no window or panel is visible.
    private static let backgroundSeconds = 30

    private init() {}

    // MARK: - Sampling

    func start() {
        guard !isObserving else { return }
        isObserving = true
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.didDeactivateApplicationNotification] {
            center.addObserver(forName: name, object: nil, queue: .main) { note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                guard let pid = app?.processIdentifier else { return }
                MainActor.assumeIsolated { _ = Monitor.shared.usedPIDs.insert(pid) }
            }
        }
        restartLoop()
    }

    /// Called by each window or panel as it appears or disappears from the screen.
    func setViewer(_ name: String, visible: Bool) {
        guard demoStatuses == nil else { return }
        let wasWatched = !viewers.isEmpty
        if visible { viewers.insert(name) } else { viewers.remove(name) }
        if !wasWatched, !viewers.isEmpty {
            restartLoop()
            startLiveLoop()
        } else if viewers.isEmpty {
            liveLoop?.cancel()
            liveLoop = nil
        }
    }

    /// Keeps the header moving once a second while someone is looking. The full list is read less often.
    private func startLiveLoop() {
        liveLoop?.cancel()
        liveLoop = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                let totals = await self.sampler.sampleTotals()
                if Task.isCancelled { return }
                self.memory = totals.memory
                // Blend with the last value so the number glides instead of jumping about.
                self.cpu = self.history.cpu.isEmpty ? totals.cpu : self.cpu * 0.5 + totals.cpu * 0.5
                self.history.add(totals.memory, cpu: self.cpu)
                self.updateMenuBar()
                try? await Task.sleep(for: .seconds(1), tolerance: .milliseconds(150))
            }
        }
    }

    private func restartLoop() {
        loop?.cancel()
        loop = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.refresh()
                let seconds = self.secondsUntilNextReading
                // Tolerance lets macOS group our wake-up with others, which saves power.
                try? await Task.sleep(for: .seconds(seconds), tolerance: .seconds(Double(seconds) / 5))
            }
        }
    }

    private var secondsUntilNextReading: Int {
        // CPU and disk need two readings, so take the second one quickly.
        if readings < 2 { return 1 }
        return viewers.isEmpty ? Self.backgroundSeconds : Prefs.refreshSeconds
    }

    func refresh() async {
        let snapshot = await sampler.sample(apps: Self.runningApps(), includeSystem: !viewers.isEmpty)
        // The screenshot tour may have taken over while this reading was under way.
        guard demoStatuses == nil else { return }
        readings += 1

        let policy = Prefs.idlePolicy
        tracker.update(
            groups: snapshot.groups,
            frontPID: NSWorkspace.shared.frontmostApplication?.processIdentifier,
            usedPIDs: usedPIDs,
            awakePIDs: snapshot.awakePIDs,
            policy: policy,
            now: Date()
        )
        usedPIDs.removeAll()

        if liveLoop == nil {
            memory = snapshot.memory
            cpu = snapshot.cpu
        }
        groups = snapshot.groups
        updateSuggestions()
        isReady = true
        updateMenuBar()
        alertIfNeeded()
    }

    static func runningApps() -> [RunningApp] {
        NSWorkspace.shared.runningApplications.compactMap { app in
            guard app.activationPolicy != .prohibited, app.processIdentifier > 0 else { return nil }
            return RunningApp(
                pid: app.processIdentifier,
                name: app.localizedName ?? "Unknown",
                bundleID: app.bundleIdentifier,
                bundlePath: app.bundleURL?.path,
                hasDockIcon: app.activationPolicy == .regular
            )
        }
    }

    private func updateSuggestions() {
        suggestions = tracker.suggestions(in: groups, policy: Prefs.idlePolicy)
        let ids = Set(suggestions.map(\.id))
        if checkOverrides.keys.contains(where: { !ids.contains($0) }) {
            checkOverrides = checkOverrides.filter { ids.contains($0.key) }
        }
    }

    func updateMenuBar() {
        let title: String
        switch Prefs.menuBarStyle {
        case .icon: title = ""
        case .percent: title = "\(Int((memory.usedFraction * 100).rounded()))%"
        case .amount: title = Format.bytes(memory.used)
        }
        if title != menuTitle { menuTitle = title }
        if memory.pressure != pressure { pressure = memory.pressure }
    }

    func group(id: String) -> ProcessGroup? { groups.first { $0.id == id } }

    /// What Free Up Memory offers right now.
    func freeUpItems() -> [FreeUpItem] {
        FreeUpPlan.items(
            groups: groups, policy: Prefs.idlePolicy, status: { self.status(of: $0) }, canQuit: { self.canQuit($0) })
    }

    /// Memory of each of the user's processes, to compare before and after.
    func ownMemoryByProcess() -> [String: UInt64] {
        var sizes: [String: UInt64] = [:]
        for process in groups.flatMap(\.processes) where process.isOwn { sizes[process.id] = process.memory }
        return sizes
    }

    /// Nil for macOS's own processes.
    func status(of group: ProcessGroup) -> ActivityStatus? {
        if let demoStatuses { return demoStatuses[group.id] }
        return tracker.status(of: group)
    }

    /// Shows sample data instead of this Mac's, for the README screenshots.
    func showDemo(
        memory: MemoryStats, cpu: Double, groups: [ProcessGroup], statuses: [String: ActivityStatus],
        history: [(MemoryStats, Double)]
    ) {
        loop?.cancel()
        liveLoop?.cancel()
        demoStatuses = statuses
        self.memory = memory
        self.cpu = cpu
        self.groups = groups
        var recent = History()
        for (stats, load) in history { recent.add(stats, cpu: load) }
        self.history = recent
        suggestions = groups
            .filter { group in
                group.kind != .system && group.memory >= Prefs.idlePolicy.minimumMemory
                    && (statuses[group.id]?.isIdle ?? false)
            }
            .sorted { $0.memory > $1.memory }
        isReady = true
        updateMenuBar()
    }

    // MARK: - Choosing what to quit

    /// Idle apps and left-behind helpers start ticked. Other background processes don't, and neither do terminals, editors or Docker
    /// with something running inside: a quiet server may still be wanted.
    func isChecked(_ group: ProcessGroup) -> Bool {
        checkOverrides[group.id] ?? (group.isEntirelyLeftBehind || (group.kind == .app && !group.hostsTools))
    }
    func setChecked(_ group: ProcessGroup, _ value: Bool) { checkOverrides[group.id] = value }

    var checkedSuggestions: [ProcessGroup] { suggestions.filter { isChecked($0) } }

    func neverSuggest(_ group: ProcessGroup) {
        Prefs.neverSuggest[group.ruleKey] = group.name
        updateSuggestions()
    }

    func allowSuggesting(key: String) {
        Prefs.neverSuggest[key] = nil
        updateSuggestions()
    }

    // MARK: - Quitting

    func canQuit(_ group: ProcessGroup) -> Bool {
        group.kind != .system && group.mainPID != getpid() && !Prefs.untouchable.contains(group.ruleKey)
    }

    /// Quitting one app works like ⌘Q, so it goes ahead. Anything else asks first.
    func requestQuit(_ targets: [ProcessGroup], action: QuitRequest.Action = .quit) {
        let targets = targets.filter { canQuit($0) }
        guard let first = targets.first else { return }
        let request = QuitRequest(groups: targets, action: action)
        if targets.count == 1, first.kind == .app, action == .quit {
            perform(request)
        } else {
            pendingQuit = request
        }
    }

    /// Stops one process inside a group, always after asking.
    func requestStop(_ process: ProcessSample, in group: ProcessGroup) {
        guard canQuit(group), process.isOwn else { return }
        let single = ProcessGroup(
            id: process.id, name: process.name, kind: .background, mainPID: process.pid, processes: [process])
        pendingQuit = QuitRequest(groups: [single], action: .quit)
    }

    func perform(_ request: QuitRequest) {
        let targets = request.groups
        for group in targets { ProcessControl.stop(group, force: request.action == .forceQuit) }
        let verb = request.action == .reopen ? "Restarting" : "Quitting"
        show(notice: targets.count == 1 ? "\(verb) \(targets[0].name)…" : "\(verb) \(targets.count) items…")
        Task {
            var remaining = targets
            // Someone restarting an app may need a moment to answer a save prompt.
            let checks = request.action == .reopen ? 60 : 16
            for _ in 0..<checks where !remaining.isEmpty {
                try? await Task.sleep(for: .milliseconds(500))
                remaining = remaining.filter { ProcessControl.isRunning($0) }
            }
            let remainingIDs = Set(remaining.map(\.id))
            let closed = targets.filter { !remainingIDs.contains($0.id) }
            if request.action == .reopen {
                for group in closed { await ProcessControl.reopen(group) }
            }
            show(notice: Self.summary(closed: closed, stillOpen: remaining, action: request.action), for: 12)
            restartLoop()
        }
    }

    private static func summary(
        closed: [ProcessGroup], stillOpen: [ProcessGroup], action: QuitRequest.Action
    ) -> String {
        var parts: [String] = []
        if !closed.isEmpty {
            let names = closed.count == 1 ? closed[0].name : "\(closed.count) items"
            let verb = action == .reopen ? "Restarted" : "Quit"
            parts.append("\(verb) \(names), which had been using \(Format.bytes(closed.reduce(0) { $0 + $1.memory })).")
        }
        if !stillOpen.isEmpty {
            let names = stillOpen.map(\.name).formatted(.list(type: .and))
            parts.append("Still open: \(names). Check for a save prompt.")
        }
        return parts.joined(separator: " ")
    }

    private func show(notice text: String, for seconds: Int? = nil) {
        notice = text
        noticeTimer?.cancel()
        guard let seconds else { return }
        noticeTimer = Task {
            try? await Task.sleep(for: .seconds(seconds))
            if !Task.isCancelled { notice = nil }
        }
    }

    // MARK: - Low memory alert

    private func alertIfNeeded() {
        guard memory.pressure == .critical, Prefs.pressureAlerts, viewers.isEmpty,
              Bundle.main.bundleIdentifier != nil,
              lastAlert.map({ Date().timeIntervalSince($0) > 15 * 60 }) ?? true else { return }
        lastAlert = Date()

        let content = UNMutableNotificationContent()
        content.title = "Memory is running low"
        let idle = suggestions.filter { $0.kind == .app }
        if !idle.isEmpty {
            let size = Format.bytes(idle.reduce(0) { $0 + $1.memory })
            content.body = "\(idle.count) idle \(idle.count == 1 ? "app is" : "apps are") using \(size)."
        } else if let largest = groups.max(by: { $0.memory < $1.memory }) {
            content.body = "\(largest.name) is using the most: \(Format.bytes(largest.memory))."
        }
        let request = UNNotificationRequest(identifier: "pressure", content: content, trigger: nil)
        Task { try? await UNUserNotificationCenter.current().add(request) }
    }
}
