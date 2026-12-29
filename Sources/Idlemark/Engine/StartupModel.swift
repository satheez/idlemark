import AppKit
import IdlemarkCore
import Observation

/// State for the Startup Items list.
@MainActor
@Observable
final class StartupModel {
    static let shared = StartupModel()

    private(set) var items: [StartupItem] = []
    private(set) var isLoading = false
    /// Items being switched right now.
    private(set) var changing: Set<String> = []
    private(set) var notice: String?
    var pendingRemoval: StartupItem?

    @ObservationIgnored private var isDemo = false
    @ObservationIgnored private let noticeTimer = NoticeTimer()
    @ObservationIgnored private let home = NSHomeDirectory()

    private init() {}

    func reload() {
        guard !isLoading, !isDemo else { return }
        isLoading = true
        Task {
            items = await Launchctl.items(home: home)
            isLoading = false
        }
    }

    func setOn(_ item: StartupItem, _ on: Bool) {
        let commands = StartupItems.commands(for: item, on: on, user: Launchctl.user)
        guard !commands.isEmpty, !isDemo, changing.insert(item.id).inserted else { return }
        Task {
            // The second step fails harmlessly if the item is already loaded or already stopped.
            for command in commands { await Launchctl.run(command) }
            items = await Launchctl.items(home: home)
            changing.remove(item.id)
            if items.first(where: { $0.id == item.id })?.isOn == on {
                show(notice: on ? "\(item.title) is on again." : "\(item.title) won't start by itself any more.")
            } else {
                show(notice: "macOS didn't change \(item.title). It may be managed by your organization.")
            }
        }
    }

    func remove(_ item: StartupItem) {
        guard !isDemo, item.scope == .user else { return }
        Task {
            await Launchctl.run(["bootout", "gui/\(Launchctl.user)/\(item.label)"])
            let isGone = StartupItems.remove(item, home: home)
            show(notice: isGone
                ? "Moved \(item.title)'s startup file to the Trash." : "macOS didn't let Idlemark remove \(item.title).")
            items = await Launchctl.items(home: home)
        }
    }

    func openLoginItems() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    private func show(notice text: String) {
        notice = text
        noticeTimer.restart { [weak self] in self?.notice = nil }
    }

    /// Shows sample data instead of this Mac's, for the README screenshots.
    func showDemo(_ items: [StartupItem]) {
        isDemo = true
        self.items = items
    }
}
