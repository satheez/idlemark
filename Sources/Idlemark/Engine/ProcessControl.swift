import AppKit
import Darwin
import IdlemarkCore

/// Quits apps and stops processes.
@MainActor
enum ProcessControl {
    /// Asks politely unless `force` is set. Apps get the same request as ⌘Q, so they can offer to save.
    /// For helpers, everything they started is stopped too. Otherwise those would be left behind in turn.
    static func stop(_ group: ProcessGroup, force: Bool = false) {
        for process in targets(of: group) {
            // The pid may have been handed to another process since the last reading.
            guard process.pid > 1, process.pid != getpid(), isRunning(process) else { continue }
            if let app = application(process.pid) {
                _ = force ? app.forceTerminate() : app.terminate()
            } else {
                _ = kill(process.pid, force ? SIGKILL : SIGTERM)
            }
        }
    }

    /// True until everything `stop` aims at has gone.
    static func isRunning(_ group: ProcessGroup) -> Bool {
        targets(of: group).contains { isRunning($0) }
    }

    /// Opens an app again after it has quit, without bringing it to the front.
    static func reopen(_ group: ProcessGroup) async {
        guard let path = group.bundlePath else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        _ = try? await NSWorkspace.shared.openApplication(
            at: URL(fileURLWithPath: path), configuration: configuration)
    }

    private static func targets(of group: ProcessGroup) -> [ProcessSample] {
        // An app closes its own helpers. So does a menu bar app.
        if group.kind == .app || group.bundleID != nil { return group.roots }
        let rootPIDs = Set(group.roots.map(\.pid))
        return group.processes.filter {
            $0.isOwn && (rootPIDs.contains($0.pid) || !Grouping.isSystemPath($0.path))
        }
    }

    private static func isRunning(_ process: ProcessSample) -> Bool {
        SystemSampler.startKey(of: process.pid) == process.startKey
    }

    private static func application(_ pid: pid_t) -> NSRunningApplication? {
        guard let app = NSRunningApplication(processIdentifier: pid), app.activationPolicy != .prohibited else {
            return nil
        }
        return app
    }
}
