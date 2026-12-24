import AppKit
import IdlemarkCore
import Observation
import SwiftUI

enum StoragePage: String, CaseIterable, Identifiable {
    case cleanUp, duplicates, projects, folders, files
    var id: String { rawValue }
}

/// State for the Storage section. Does nothing until the section is opened.
@MainActor
@Observable
final class StorageModel {
    static let shared = StorageModel()

    enum ScanState: Equatable { case notStarted, scanning(UInt64), done, failed }

    private(set) var total: UInt64 = 0
    private(set) var available: UInt64 = 0
    private(set) var notice: String?
    var page = StoragePage.cleanUp

    // Clean Up
    private(set) var items: [CleanupItem] = []
    private(set) var isChecking = false
    private(set) var isCleaning = false
    private var checkOverrides: [String: Bool] = [:]
    var confirmsCleanup = false

    // Folders and files
    private(set) var scan = ScanState.notStarted
    private(set) var root: StorageNode?
    private(set) var folder: StorageNode?
    private(set) var isGoingDeeper = true
    private(set) var largeFiles: [StorageNode] = []
    private(set) var unreadable = 0
    var pendingTrash: StorageNode?

    @ObservationIgnored private var hasOpened = false
    @ObservationIgnored private var isDemo = false
    @ObservationIgnored private var scanTask: Task<Void, Never>?
    @ObservationIgnored private var noticeTimer: Task<Void, Never>?
    @ObservationIgnored let home = NSHomeDirectory()

    /// Caches smaller than this aren't worth a row.
    private static let smallestItem: UInt64 = 5 << 20

    private init() {}

    func appear() {
        refreshVolume()
        guard !hasOpened else { return }
        hasOpened = true
        checkCleanup()
    }

    func refreshVolume() {
        guard !isDemo else { return }
        let keys: Set<URLResourceKey> = [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]
        guard let values = try? URL(fileURLWithPath: home).resourceValues(forKeys: keys) else { return }
        total = UInt64(max(0, values.volumeTotalCapacity ?? 0))
        available = UInt64(max(0, values.volumeAvailableCapacityForImportantUsage ?? 0))
    }

    // MARK: - Clean Up

    func checkCleanup() {
        guard !isChecking, !isCleaning, !isDemo else { return }
        isChecking = true
        let home = self.home
        let apps = Monitor.runningApps()
        let processes = Monitor.shared.groups.flatMap(\.processes)
        Task {
            let found = await Task.detached(priority: .utility) {
                CleanupRules.candidates(home: home, apps: apps, processes: processes).map { item -> CleanupItem in
                    var item = item
                    item.size = FolderScanner.size(of: item.path)
                    return item
                }
            }.value
            // History and cookies are listed whatever their size: they aren't cleared for the space.
            items = found.filter { $0.size >= Self.smallestItem || $0.category == .browsingData }
                .sorted { $0.size > $1.size }
                .map { Self.namedAfterApp($0) }
            let ids = Set(items.map(\.id))
            checkOverrides = checkOverrides.filter { ids.contains($0.key) }
            isChecking = false
        }
    }

    func isChecked(_ item: CleanupItem) -> Bool {
        item.isSelectable && (checkOverrides[item.id] ?? item.isSuggested)
    }

    func setChecked(_ item: CleanupItem, _ value: Bool) { checkOverrides[item.id] = value }

    /// Back to the ticks Idlemark started with.
    func checkSuggested() { checkOverrides = [:] }

    var isSuggestedSelection: Bool {
        items.allSatisfy { !$0.isSelectable || isChecked($0) == $0.isSuggested }
    }

    /// "com.acme.tool" becomes "Acme Tool", with its icon, if the app is installed.
    private static func namedAfterApp(_ item: CleanupItem) -> CleanupItem {
        var item = item
        if let id = item.bundleID, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            let name = url.deletingPathExtension().lastPathComponent
            // "Chrome history" and "Docker images and containers" already say what they are.
            if item.category == .apps || item.category == .browsers {
                item.title = item.isUpdateFiles ? name + " update files" : name
            }
            item.appPath = url.path
        } else if item.category == .apps {
            let path = "/Applications/\(item.title).app"
            if FileManager.default.fileExists(atPath: path) { item.appPath = path }
        }
        return item
    }

    var checkedItems: [CleanupItem] { items.filter { isChecked($0) } }

    func clean() {
        let chosen = checkedItems
        guard !chosen.isEmpty, !isCleaning, !isChecking, !isDemo else { return }
        isCleaning = true
        notice = nil
        let home = self.home
        let apps = Monitor.runningApps()
        let processes = Monitor.shared.groups.flatMap(\.processes)
        Task {
            let outcome = await Task.detached(priority: .userInitiated) {
                Cleaner.clean(chosen, home: home, apps: apps, processes: processes)
            }.value
            isCleaning = false
            show(notice: Self.summary(outcome))
            refreshVolume()
            checkCleanup()
        }
    }

    private static func summary(_ outcome: Cleaner.Outcome) -> String {
        var parts: [String] = []
        if outcome.freed > 0 { parts.append("Cleaned \(Format.disk(outcome.freed)).") }
        if outcome.trashed > 0 {
            parts.append("Moved \(Format.disk(outcome.trashed)) to the Trash. Empty it to get the space back.")
        }
        if !outcome.skipped.isEmpty {
            parts.append("Skipped \(outcome.skipped.formatted(.list(type: .and))), in use or protected by macOS.")
        }
        return parts.isEmpty ? "There was nothing left to clean." : parts.joined(separator: " ")
    }

    /// For lists whose items all go to the Trash.
    static func trashSummary(_ outcome: Cleaner.Outcome, reason: String) -> String {
        var parts: [String] = []
        if outcome.trashed > 0 {
            parts.append("Moved \(Format.disk(outcome.trashed)) to the Trash. Empty it to get the space back.")
        }
        if !outcome.skipped.isEmpty {
            var names = Array(outcome.skipped.prefix(3))
            if outcome.skipped.count > 3 { names.append("\(outcome.skipped.count - 3) more") }
            parts.append("Skipped \(names.formatted(.list(type: .and))), \(reason).")
        }
        return parts.isEmpty ? "There was nothing left to move." : parts.joined(separator: " ")
    }

    // MARK: - Folders and files

    func startScan() {
        guard !isDemo else { return }
        if case .scanning = scan { return }
        scan = .scanning(0)
        root = nil
        folder = nil
        largeFiles = []
        let home = self.home
        let report: @Sendable (UInt64) -> Void = { bytes in
            Task { @MainActor in StorageModel.shared.scanned(bytes) }
        }
        scanTask = Task {
            let work = Task.detached(priority: .utility) { () -> (home: ScanResult?, apps: ScanResult?) in
                let homeResult = FolderScanner.scan(home, isCancelled: { Task.isCancelled }, progress: report)
                if Task.isCancelled { return (nil, nil) }
                return (homeResult, FolderScanner.scan("/Applications", isCancelled: { Task.isCancelled }))
            }
            let result = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
            finish(result.home, result.apps)
        }
    }

    func cancelScan() { scanTask?.cancel() }

    private func scanned(_ bytes: UInt64) {
        guard case .scanning(let shown) = scan, bytes >= shown + (1 << 28) else { return }
        scan = .scanning(bytes)
    }

    private func finish(_ homeResult: ScanResult?, _ appsResult: ScanResult?) {
        scanTask = nil
        guard let homeResult else {
            scan = .notStarted
            return
        }
        let parts = [homeResult.root, appsResult?.root].compactMap { $0 }
        let top = StorageNode(
            path: "/", name: "This Mac", isFolder: true, size: parts.reduce(0) { $0 + $1.size }, children: parts)
        root = top
        folder = top
        largeFiles = Array(homeResult.largeFiles.prefix(200))
        unreadable = homeResult.unreadable
        scan = .done
    }

    func show(folder node: StorageNode) {
        guard node.isFolder, node !== folder else { return }
        // Set the direction first, so the old folder leaves the right way.
        isGoingDeeper = node.parent === folder
        withAnimation(Motion.snappy) { folder = node }
    }

    /// From the top down to the folder on screen.
    var trail: [StorageNode] {
        var nodes: [StorageNode] = []
        var node = folder
        while let current = node {
            nodes.insert(current, at: 0)
            node = current.parent
        }
        return nodes
    }

    /// Shows sample data instead of this Mac's, for the README screenshots.
    func showDemo(
        total: UInt64, available: UInt64, items: [CleanupItem], root: StorageNode, folder: StorageNode,
        largeFiles: [StorageNode]
    ) {
        isDemo = true
        hasOpened = true
        self.total = total
        self.available = available
        self.items = items
        self.root = root
        self.folder = folder
        self.largeFiles = largeFiles
        scan = .done
    }

    func mayTrash(_ node: StorageNode) -> Bool { CleanupRules.mayTrash(node.path, home: home) }

    func trash(_ node: StorageNode) {
        guard mayTrash(node), !isDemo else { return }
        do {
            try FileManager.default.trashItem(at: URL(fileURLWithPath: node.path), resultingItemURL: nil)
        } catch {
            show(notice: "Couldn't move \(node.name) to the Trash: \(error.localizedDescription)")
            return
        }
        let current = folder
        node.detach()
        largeFiles.removeAll { $0.path == node.path || $0.path.hasPrefix(node.path + "/") }
        // The tree isn't observed, so set the folder again to redraw it.
        folder = nil
        folder = current
        show(notice: "Moved \(node.name) (\(Format.disk(node.size))) to the Trash. Empty it to get the space back.")
    }

    func openTrash() {
        NSWorkspace.shared.open(URL(fileURLWithPath: home + "/.Trash"))
    }

    func openFullDiskAccess() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
            NSWorkspace.shared.open(url)
        }
    }

    private func show(notice text: String) {
        notice = text
        noticeTimer?.cancel()
        noticeTimer = Task {
            try? await Task.sleep(for: .seconds(20))
            if !Task.isCancelled { notice = nil }
        }
    }
}
