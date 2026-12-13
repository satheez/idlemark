import IdlemarkCore
import Observation
import SwiftUI

/// Runs the Free Up Memory panel: a fixed list to choose from, then live progress for each line.
@MainActor
@Observable
final class FreeUpModel {
    static let shared = FreeUpModel()

    enum Phase { case choosing, working, finished }
    enum Progress: Equatable { case waiting, running, done(String), kept(String) }

    private(set) var phase = Phase.choosing
    private(set) var items: [FreeUpItem] = []
    private(set) var progress: [String: Progress] = [:]
    /// Memory that had been used by everything closed so far, plus what apps released.
    private(set) var freed: UInt64 = 0
    private(set) var swapBefore: UInt64 = 0
    private var checked: Set<String> = []

    private var monitor: Monitor { .shared }

    private init() {}

    /// The list is fixed while the panel is open, so nothing moves under the pointer.
    func prepare() {
        guard phase != .working else { return }
        phase = .choosing
        items = monitor.freeUpItems()
        checked = Set(items.filter(\.isSuggested).map(\.id))
        progress = [:]
        freed = 0
    }

    func isChecked(_ item: FreeUpItem) -> Bool { checked.contains(item.id) }

    func toggle(_ item: FreeUpItem) {
        guard phase == .choosing else { return }
        if checked.contains(item.id) { checked.remove(item.id) } else { checked.insert(item.id) }
    }

    var chosen: [FreeUpItem] { items.filter { checked.contains($0.id) } }
    var expectedGain: UInt64 { chosen.reduce(0) { $0 + $1.gain } }

    func run() {
        let selected = chosen
        guard phase == .choosing, !selected.isEmpty else { return }
        swapBefore = monitor.memory.swapUsed
        withAnimation(Motion.smooth) {
            phase = .working
            items = selected
            for item in selected { progress[item.id] = .waiting }
        }
        Task {
            await close(selected.filter { $0.kind != .restart && $0.kind != .release })
            for item in selected where item.kind == .restart { await restart(item) }
            for item in selected where item.kind == .release { await release(item) }
            await monitor.refresh()
            withAnimation(Motion.smooth) { phase = .finished }
        }
    }

    // MARK: - Steps

    private func close(_ targets: [FreeUpItem]) async {
        for item in targets {
            mark(item, .running)
            if let group = item.group { ProcessControl.stop(group) }
        }
        var remaining = targets
        // Up to ten seconds. Leftovers that ignore a polite request are stopped for good after three.
        for step in 1...40 where !remaining.isEmpty {
            try? await Task.sleep(for: .milliseconds(250))
            remaining = remaining.filter { item in
                guard let group = item.group, ProcessControl.isRunning(group) else {
                    withAnimation(Motion.smooth) { freed += item.gain }
                    mark(item, .done("Closed"))
                    return false
                }
                if step == 12, item.kind == .leftover { ProcessControl.stop(group, force: true) }
                return true
            }
        }
        for item in remaining {
            mark(item, .kept(item.kind == .app ? "Still open. Check for a save prompt." : "Still running."))
        }
    }

    private func restart(_ item: FreeUpItem) async {
        guard let group = item.group else { return }
        mark(item, .running)
        ProcessControl.stop(group)
        // Half a minute, in case there's a save prompt to answer.
        for _ in 0..<60 where ProcessControl.isRunning(group) {
            try? await Task.sleep(for: .milliseconds(500))
        }
        guard !ProcessControl.isRunning(group) else {
            mark(item, .kept("Still open. Check for a save prompt."))
            return
        }
        await ProcessControl.reopen(group)
        // Not added to the total: the app fills up again as it loads.
        mark(item, .done("Restarted"))
    }

    private func release(_ item: FreeUpItem) async {
        mark(item, .running)
        await monitor.refresh()
        let before = monitor.ownMemoryByProcess()
        switch await PressureTool.run() {
        case .cancelled: mark(item, .kept("Cancelled"))
        case .failed: mark(item, .kept("macOS didn't allow it"))
        case .done:
            try? await Task.sleep(for: .seconds(3))
            await monitor.refresh()
            let after = monitor.ownMemoryByProcess()
            // Compare only processes that were there both times.
            var released: Int64 = 0
            for (id, size) in before {
                if let now = after[id] { released += Int64(size) - Int64(now) }
            }
            let amount = UInt64(max(0, released))
            withAnimation(Motion.smooth) { freed += amount }
            mark(item, .done(amount == 0 ? "Nothing to spare" : Format.bytes(amount)))
        }
    }

    private func mark(_ item: FreeUpItem, _ value: Progress) {
        withAnimation(Motion.snappy) { progress[item.id] = value }
    }
}
