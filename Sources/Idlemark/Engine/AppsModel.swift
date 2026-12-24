import AppKit
import CoreServices
import IdlemarkCore
import Observation

enum AppsPage: String, CaseIterable, Identifiable {
    case installed, leftovers, startup
    var id: String { rawValue }
}

enum AppOrder: String, CaseIterable, Identifiable {
    case size, lastUsed, name
    var id: String { rawValue }

    var title: String {
        switch self {
        case .size: "Largest first"
        case .lastUsed: "Longest unused first"
        case .name: "Name"
        }
    }
}

/// State for the Apps section: installed apps, uninstalling, and leftovers of apps that are gone.
@MainActor
@Observable
final class AppsModel {
    static let shared = AppsModel()

    enum Phase: Equatable {
        case choosing, quitting, moving
        case failed(String)
    }

    var page = AppsPage.installed
    var search = ""
    var order = AppOrder.size
    private(set) var notice: String?

    // Installed apps
    private(set) var apps: [InstalledApp] = []
    private(set) var isLoading = false
    private(set) var isMeasuring = false

    // Uninstalling
    var target: InstalledApp?
    private(set) var files: [LeftoverFile] = []
    private(set) var systemFiles: [String] = []
    private(set) var isLooking = false
    private(set) var phase = Phase.choosing
    private var fileChoices: [String: Bool] = [:]

    // Leftovers
    private(set) var leftovers: [Leftover] = []
    private(set) var isChecking = false
    private(set) var isClearing = false
    private(set) var hasChecked = false
    private var leftoverChoices: [String: Bool] = [:]
    var confirmsClearing = false

    @ObservationIgnored private var hasOpened = false
    @ObservationIgnored private var isDemo = false
    @ObservationIgnored private var measuring: Task<Void, Never>?
    @ObservationIgnored private let noticeTimer = NoticeTimer()
    @ObservationIgnored let home = NSHomeDirectory()

    /// Smaller leftovers aren't worth a row.
    private static let smallestLeftover: UInt64 = 500_000

    private init() {}

    func appear() {
        guard !hasOpened else { return }
        hasOpened = true
        reload()
    }

    // MARK: - Installed apps

    func reload() {
        guard !isLoading, !isDemo else { return }
        isLoading = true
        measuring?.cancel()
        let folders = AppFinder.folders(home: home)
        let own = Bundle.main.bundleIdentifier
        let sizes = Dictionary(apps.map { ($0.path, $0.size) }, uniquingKeysWith: { first, _ in first })
        Task {
            let found = await Task.detached(priority: .userInitiated) {
                AppFinder.apps(in: folders).filter { $0.bundleID != own }.map { app -> InstalledApp in
                    var app = app
                    app.lastUsed = Self.lastUsed(app.path)
                    app.size = sizes[app.path] ?? 0
                    return app
                }
            }.value
            apps = found
            isLoading = false
            measure()
        }
    }

    /// Sizes arrive in small batches, so the list doesn't jump with every app.
    private func measure() {
        let paths = apps.filter { $0.size == 0 }.map(\.path)
        guard !paths.isEmpty else { return }
        isMeasuring = true
        measuring = Task {
            var waiting: [String: UInt64] = [:]
            var shownAt = Date()
            for path in paths {
                let size = await Task.detached(priority: .utility) { FolderScanner.size(of: path) }.value
                if Task.isCancelled { return }
                waiting[path] = size
                if Date().timeIntervalSince(shownAt) > 0.8 || path == paths.last {
                    apps = apps.map { app in
                        guard let size = waiting[app.path] else { return app }
                        var app = app
                        app.size = size
                        return app
                    }
                    waiting = [:]
                    shownAt = Date()
                }
            }
            isMeasuring = false
        }
    }

    /// When Spotlight last saw the app opened.
    nonisolated private static func lastUsed(_ path: String) -> Date? {
        guard let item = MDItemCreate(kCFAllocatorDefault, path as CFString) else { return nil }
        return MDItemCopyAttribute(item, kMDItemLastUsedDate) as? Date
    }

    var shownApps: [InstalledApp] {
        let matching = search.isEmpty ? apps : apps.filter {
            $0.name.localizedCaseInsensitiveContains(search) || ($0.bundleID?.localizedCaseInsensitiveContains(search) ?? false)
        }
        return matching.sorted { a, b in
            let byName = a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
            switch order {
            case .name: return byName
            case .size: return a.size == b.size ? byName : a.size > b.size
            case .lastUsed:
                // Apps macOS has no date for go last: unknown isn't the same as unused.
                let dates = (a.lastUsed ?? .distantFuture, b.lastUsed ?? .distantFuture)
                return dates.0 == dates.1 ? byName : dates.0 < dates.1
            }
        }
    }

    // MARK: - Uninstalling

    /// Opens the uninstall sheet and looks for the app's files.
    func prepare(_ app: InstalledApp) {
        guard phase != .moving, phase != .quitting else { return }
        target = app
        files = []
        systemFiles = []
        fileChoices = [:]
        phase = .choosing
        guard !isDemo else { return }
        isLooking = true
        let apps = self.apps
        let home = self.home
        Task {
            let found = await Task.detached(priority: .userInitiated) { () -> (files: [LeftoverFile], system: [String]) in
                let files = LeftoverRules.files(of: app, apps: apps, home: home).map { file -> LeftoverFile in
                    var file = file
                    file.size = FolderScanner.size(of: file.path)
                    return file
                }
                return (files.sorted { $0.size > $1.size }, LeftoverRules.systemFiles(of: app))
            }.value
            guard target?.path == app.path else { return }
            files = found.files
            systemFiles = found.system
            isLooking = false
        }
    }

    func isChecked(_ file: LeftoverFile) -> Bool { fileChoices[file.path] ?? file.isSuggested }
    func setChecked(_ file: LeftoverFile, _ value: Bool) { fileChoices[file.path] = value }

    /// The app and everything ticked under it.
    var uninstallSize: UInt64 {
        (target?.size ?? 0) + files.filter { isChecked($0) }.reduce(0) { $0 + $1.size }
    }

    func uninstall() {
        guard let app = target, !isLooking, !isDemo, phase != .moving, phase != .quitting else { return }
        let chosen = Set(files.filter { isChecked($0) }.map(\.path))
        let apps = self.apps
        let home = self.home
        phase = .quitting
        Task {
            guard await quit(app) else {
                phase = .failed("\(app.name) is still open. Save your work and quit it, then try again.")
                return
            }
            phase = .moving
            let agents = await Launchctl.items(home: home).filter { chosen.contains($0.plist) }
            let outcome = await Task.detached(priority: .userInitiated) {
                Uninstaller.uninstall(app, chosen: chosen, apps: apps, home: home)
            }.value
            guard outcome.isAppGone else {
                phase = .failed("macOS didn't let Idlemark move \(app.name). Nothing was removed. Allow Idlemark under "
                    + "App Management, or drag the app to the Trash in Finder.")
                return
            }
            for agent in agents { await Launchctl.run(["bootout", "gui/\(Launchctl.user)/\(agent.label)"]) }
            phase = .choosing
            target = nil
            self.apps.removeAll { $0.path == app.path }
            hasChecked = false
            show(notice: Self.summary(outcome, what: app.name))
        }
    }

    /// Asks the app to quit, so it can offer to save, and waits up to fifteen seconds.
    private func quit(_ app: InstalledApp) async -> Bool {
        func running() -> [NSRunningApplication] {
            NSWorkspace.shared.runningApplications.filter { $0.bundleURL?.standardizedFileURL.path == app.path }
        }
        for process in running() { process.terminate() }
        for _ in 0..<30 where !running().isEmpty { try? await Task.sleep(for: .milliseconds(500)) }
        return running().isEmpty
    }

    private static func summary(_ outcome: Uninstaller.Outcome, what: String) -> String {
        var text = "Moved \(what) to the Trash, \(Format.disk(outcome.trashed)) in all. Empty it to get the space back."
        if !outcome.skipped.isEmpty {
            var names = Array(outcome.skipped.prefix(3))
            if outcome.skipped.count > 3 { names.append("\(outcome.skipped.count - 3) more") }
            text += " macOS kept \(names.formatted(.list(type: .and)))."
        }
        return text
    }

    func openAppManagement() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AppBundles") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - Leftovers

    func checkLeftovers() {
        guard !isChecking, !isClearing, !isDemo else { return }
        isChecking = true
        let home = self.home
        let folders = AppFinder.folders(home: home)
        Task {
            let found = await Task.detached(priority: .userInitiated) {
                LeftoverRules.orphans(home: home, apps: AppFinder.apps(in: folders), isKnown: Self.isKnown)
                    .map { leftover -> Leftover in
                        var leftover = leftover
                        for index in leftover.files.indices {
                            leftover.files[index].size = FolderScanner.size(of: leftover.files[index].path)
                        }
                        return leftover
                    }
            }.value
            leftovers = found.filter { $0.size >= Self.smallestLeftover }.sorted { $0.size > $1.size }
            leftoverChoices = [:]
            isChecking = false
            hasChecked = true
        }
    }

    /// True if macOS knows an app with this identifier anywhere, such as in another folder or on another disk.
    nonisolated private static func isKnown(_ identifier: String) -> Bool {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: identifier) != nil
    }

    var shownLeftovers: [Leftover] {
        search.isEmpty ? leftovers : leftovers.filter { $0.identifier.localizedCaseInsensitiveContains(search) }
    }

    func isChecked(_ leftover: Leftover) -> Bool {
        leftoverChoices[leftover.id] ?? leftover.isSuggested(now: Date())
    }

    func setChecked(_ leftover: Leftover, _ value: Bool) { leftoverChoices[leftover.id] = value }

    var checkedLeftovers: [Leftover] { leftovers.filter { isChecked($0) } }

    func clearLeftovers() {
        let chosen = checkedLeftovers
        guard !chosen.isEmpty, !isClearing, !isChecking, !isDemo else { return }
        isClearing = true
        let home = self.home
        let folders = AppFinder.folders(home: home)
        Task {
            let outcome = await Task.detached(priority: .userInitiated) {
                Uninstaller.clear(chosen, home: home, apps: AppFinder.apps(in: folders), isKnown: Self.isKnown)
            }.value
            isClearing = false
            show(notice: Self.summary(outcome, what: chosen.count == 1 ? chosen[0].title : "\(chosen.count) leftovers"))
            checkLeftovers()
        }
    }

    // MARK: -

    private func show(notice text: String) {
        notice = text
        noticeTimer.restart { [weak self] in self?.notice = nil }
    }

    /// Shows sample data instead of this Mac's, for the README screenshots.
    func showDemo(apps: [InstalledApp], files: [LeftoverFile], leftovers: [Leftover]) {
        isDemo = true
        hasOpened = true
        hasChecked = true
        self.apps = apps
        self.files = files
        self.leftovers = leftovers
    }

    /// The uninstall sheet with sample files.
    func showDemoSheet(_ app: InstalledApp, files: [LeftoverFile]) {
        guard isDemo else { return }
        self.files = files
        target = app
    }
}
