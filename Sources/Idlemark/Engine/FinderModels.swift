import AppKit
import IdlemarkCore
import Observation

/// Where a search that someone starts by hand has got to.
enum SearchState: Equatable {
    case notStarted, done
    case searching(String)

    var isSearching: Bool {
        if case .searching = self { true } else { false }
    }
}

/// Passes on only a few progress reports a second. Each search calls it from one thread.
private final class ProgressGate: @unchecked Sendable {
    private var last = Date.distantPast
    private let report: @MainActor @Sendable (String) -> Void

    init(_ report: @escaping @MainActor @Sendable (String) -> Void) { self.report = report }

    func send(_ text: @autoclosure () -> String) {
        let now = Date()
        guard now.timeIntervalSince(last) > 0.2 else { return }
        last = now
        let line = text()
        let report = self.report
        Task { @MainActor in report(line) }
    }
}

/// State for Storage › Duplicates.
@MainActor
@Observable
final class DuplicatesModel {
    static let shared = DuplicatesModel()

    private(set) var state = SearchState.notStarted
    private(set) var groups: [DuplicateGroup] = []
    private(set) var chosen: Set<String> = []
    private(set) var isRemoving = false
    private(set) var notice: String?
    var confirmsRemoval = false

    @ObservationIgnored private var isDemo = false
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private let noticeTimer = NoticeTimer()
    @ObservationIgnored private let home = NSHomeDirectory()

    private init() {}

    func search() {
        guard !state.isSearching, !isRemoving, !isDemo else { return }
        state = .searching("Listing files…")
        groups = []
        chosen = []
        let roots = DuplicateFinder.folders.map { home + "/" + $0 }
        let minimum = UInt64(Prefs.duplicateMegabytes) * 1_000_000
        let gate = ProgressGate { DuplicatesModel.shared.progressed($0) }
        task = Task {
            let work = Task.detached(priority: .utility) {
                DuplicateFinder.find(in: roots, minimumSize: minimum, isCancelled: { Task.isCancelled }) { stage in
                    switch stage {
                    case .listing(let files): gate.send("Listed \(files) files")
                    case .comparing(let done, let total): gate.send("Compared \(done) of \(total) files that share a size")
                    }
                }
            }
            let found = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
            groups = found ?? []
            state = found == nil ? .notStarted : .done
        }
    }

    func cancel() { task?.cancel() }

    private func progressed(_ text: String) {
        if state.isSearching { state = .searching(text) }
    }

    /// One copy always stays, so the last unticked one can't be ticked.
    func canChoose(_ file: DuplicateFile, in group: DuplicateGroup) -> Bool {
        chosen.contains(file.path) || group.files.filter { !chosen.contains($0.path) }.count > 1
    }

    func setChosen(_ file: DuplicateFile, in group: DuplicateGroup, _ value: Bool) {
        if !value {
            chosen.remove(file.path)
        } else if canChoose(file, in: group) {
            chosen.insert(file.path)
        }
    }

    /// Everything but the first file of each group, which looks most like the original.
    func chooseExtras() { chosen = Set(groups.flatMap { $0.files.dropFirst() }.map(\.path)) }
    func chooseNone() { chosen = [] }

    var chosenSize: UInt64 {
        groups.reduce(0) { sum, group in
            sum + group.size * UInt64(group.files.filter { chosen.contains($0.path) }.count)
        }
    }

    func remove() {
        guard !chosen.isEmpty, !isRemoving, !isDemo else { return }
        isRemoving = true
        let chosen = self.chosen
        let groups = self.groups
        let home = self.home
        Task {
            let outcome = await Task.detached(priority: .userInitiated) {
                DuplicateRemover.remove(chosen, from: groups, home: home)
            }.value
            isRemoving = false
            // What's still there stays in the list.
            self.groups = groups.compactMap { group in
                let left = group.files.filter { FileManager.default.fileExists(atPath: $0.path) }
                return left.count > 1 ? DuplicateGroup(files: left, size: group.size) : nil
            }
            self.chosen = []
            show(notice: StorageModel.trashSummary(outcome, reason: "changed since the search or protected by macOS"))
            StorageModel.shared.refreshVolume()
        }
    }

    private func show(notice text: String) {
        notice = text
        noticeTimer.restart { [weak self] in self?.notice = nil }
    }

    /// Shows sample data instead of this Mac's, for the README screenshots.
    func showDemo(_ groups: [DuplicateGroup]) {
        isDemo = true
        self.groups = groups
        state = .done
        chooseExtras()
    }
}

/// State for Storage › Projects.
@MainActor
@Observable
final class ProjectsModel {
    static let shared = ProjectsModel()

    private(set) var state = SearchState.notStarted
    private(set) var projects: [CodeProject] = []
    private(set) var isCleaning = false
    private(set) var notice: String?
    private var choices: [String: Bool] = [:]
    var confirmsCleaning = false

    @ObservationIgnored private var isDemo = false
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private let noticeTimer = NoticeTimer()
    @ObservationIgnored private let home = NSHomeDirectory()

    /// Smaller projects aren't worth a row.
    private static let smallest: UInt64 = 5_000_000

    private init() {}

    func search() {
        guard !state.isSearching, !isCleaning, !isDemo else { return }
        state = .searching("Looking for projects…")
        projects = []
        choices = [:]
        let home = self.home
        let processes = Monitor.shared.groups.flatMap(\.processes)
        let gate = ProgressGate { ProjectsModel.shared.progressed($0) }
        task = Task {
            let work = Task.detached(priority: .utility) { () -> [CodeProject]? in
                guard var found = ProjectScanner.find(
                    home: home, processes: processes, isCancelled: { Task.isCancelled },
                    progress: { gate.send("Found \($0) projects so far") }) else { return nil }
                for index in found.indices {
                    for folder in found[index].folders.indices {
                        if Task.isCancelled { return nil }
                        found[index].folders[folder].size = FolderScanner.size(of: found[index].folders[folder].path)
                    }
                    gate.send("Measured \(index + 1) of \(found.count) projects")
                }
                return found
            }
            let found = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
            projects = (found ?? []).filter { $0.size >= Self.smallest }.sorted { $0.size > $1.size }
            state = found == nil ? .notStarted : .done
        }
    }

    func cancel() { task?.cancel() }

    private func progressed(_ text: String) {
        if state.isSearching { state = .searching(text) }
    }

    func isChecked(_ project: CodeProject) -> Bool {
        project.usedBy == nil && (choices[project.id] ?? project.isSuggested(now: Date(), after: Prefs.projectDays))
    }

    func setChecked(_ project: CodeProject, _ value: Bool) { choices[project.id] = value }

    var checked: [CodeProject] { projects.filter { isChecked($0) } }

    func clean() {
        let chosen = checked
        guard !chosen.isEmpty, !isCleaning, !isDemo else { return }
        isCleaning = true
        let home = self.home
        let processes = Monitor.shared.groups.flatMap(\.processes)
        Task {
            let outcome = await Task.detached(priority: .userInitiated) {
                ProjectCleaner.clean(chosen, home: home, processes: processes)
            }.value
            isCleaning = false
            projects = projects.compactMap { project in
                var project = project
                project.folders.removeAll { !FileManager.default.fileExists(atPath: $0.path) }
                return project.folders.isEmpty ? nil : project
            }
            show(notice: StorageModel.trashSummary(outcome, reason: "in use, changed or protected by macOS"))
            StorageModel.shared.refreshVolume()
        }
    }

    private func show(notice text: String) {
        notice = text
        noticeTimer.restart { [weak self] in self?.notice = nil }
    }

    /// Shows sample data instead of this Mac's, for the README screenshots.
    func showDemo(_ projects: [CodeProject]) {
        isDemo = true
        self.projects = projects
        state = .done
    }
}
