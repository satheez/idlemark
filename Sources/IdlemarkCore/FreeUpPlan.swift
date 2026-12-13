import Foundation

/// One line in the Free Up Memory list.
public struct FreeUpItem: Identifiable, Equatable, Sendable {
    public enum Kind: Sendable {
        /// Helpers still running after whatever started them has closed.
        case leftover
        case app
        case background
        /// Quit and open again.
        case restart
        /// Ask open apps to drop what they can spare.
        case release
    }

    public var id: String
    public var kind: Kind
    public var group: ProcessGroup?
    public var title: String
    public var detail: String
    /// Memory this gives back. Zero where it can't be known beforehand.
    public var gain: UInt64
    /// Ticked to begin with.
    public var isSuggested: Bool
}

/// Decides what to offer. Apps in front or doing something are never ticked.
public enum FreeUpPlan {
    static let smallestLeftover: UInt64 = 50 << 20
    static let largeApp: UInt64 = 1 << 30
    /// An app counts as a candidate after this long, though it's only ticked once it is idle.
    static let recentlyQuiet: TimeInterval = 5 * 60
    /// Leftovers must be seen doing nothing for this long before they're ticked.
    static let settled: TimeInterval = 60

    public static func items(
        groups: [ProcessGroup], policy: IdlePolicy, status: (ProcessGroup) -> ActivityStatus?,
        canQuit: (ProcessGroup) -> Bool
    ) -> [FreeUpItem] {
        var items: [FreeUpItem] = []
        var large: [ProcessGroup] = []

        for group in groups where group.kind != .system && canQuit(group) {
            guard let activity = status(group) else { continue }
            let isProtected = policy.protectedKeys.contains(group.ruleKey)
            let quiet = quietTime(activity)

            if let part = group.leftBehindPart, !isProtected, part.memory >= smallestLeftover {
                items.append(item(
                    part, .leftover, "Whatever started \(part.copies > 1 ? "these" : "this") has closed.",
                    isSuggested: (quiet ?? 0) >= settled))
            } else if group.kind == .app, let quiet, quiet >= recentlyQuiet, !isProtected,
                      group.memory >= policy.minimumMemory {
                let unused = "Not used for \(Format.duration(quiet))."
                items.append(item(
                    group, .app, group.hostsTools ? unused + " Has other programs running inside." : unused,
                    isSuggested: activity.isIdle && !group.hostsTools))
            } else if group.kind == .background, activity.isIdle, let quiet, !isProtected,
                      group.memory >= policy.minimumMemory {
                items.append(item(
                    group, .background, "Quiet for \(Format.duration(quiet)). Stop it only if you don't need it.",
                    isSuggested: false))
            } else if group.kind == .app, group.memory >= largeApp, !group.hostsTools, group.bundlePath != nil {
                large.append(group)
            }
        }
        items.sort { ($0.isSuggested ? 0 : 1, $1.gain) < ($1.isSuggested ? 0 : 1, $0.gain) }

        for group in large.sorted(by: { $0.memory > $1.memory }).prefix(3) {
            items.append(FreeUpItem(
                id: "restart " + group.id, kind: .restart, group: group, title: "Restart \(group.name)",
                detail: "Using \(Format.bytes(group.memory)). Often uses less after a restart.",
                gain: 0, isSuggested: false))
        }
        items.append(FreeUpItem(
            id: "release", kind: .release, group: nil, title: "Ask open apps to release memory",
            detail: "Nothing closes. Usually a small gain, and macOS asks for your password.",
            gain: 0, isSuggested: false))
        return items
    }

    private static func item(
        _ group: ProcessGroup, _ kind: FreeUpItem.Kind, _ detail: String, isSuggested: Bool
    ) -> FreeUpItem {
        FreeUpItem(
            id: group.id, kind: kind, group: group,
            title: group.copies > 1 ? "\(group.name)  ×\(group.copies)" : group.name,
            detail: detail, gain: group.memory, isSuggested: isSuggested)
    }

    /// Nil for an app that is in front or working.
    private static func quietTime(_ status: ActivityStatus) -> TimeInterval? {
        switch status {
        case .inUse, .working: nil
        case .quiet(let seconds), .idle(let seconds): seconds
        }
    }
}
