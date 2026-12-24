import Darwin
import Foundation
import IdlemarkCore

/// Runs macOS's own `launchctl`, which looks after startup items. Only for this user, never as administrator.
enum Launchctl {
    static let user = getuid()

    /// What the command printed, or nil if it couldn't run.
    @discardableResult
    static func run(_ arguments: [String]) async -> String? {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
                process.arguments = arguments
                process.standardError = FileHandle.nullDevice
                let output = Pipe()
                process.standardOutput = output
                do {
                    try process.run()
                } catch {
                    continuation.resume(returning: nil)
                    return
                }
                let data = output.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                continuation.resume(returning: String(decoding: data, as: UTF8.self))
            }
        }
    }

    /// Every startup item, with whether it's on and running.
    static func items(home: String) async -> [StartupItem] {
        async let mine = run(["print-disabled", "gui/\(user)"])
        async let system = run(["print-disabled", "system"])
        async let list = run(["list"])
        let switches = StartupItems.parseSwitches(await mine ?? "")
        let systemSwitches = StartupItems.parseSwitches(await system ?? "")
        let running = StartupItems.parseRunning(await list ?? "")
        return StartupItems.all(home: home).map { item in
            var item = item
            item.isOn = (item.scope == .system ? systemSwitches : switches)[item.label] ?? item.isOn
            item.isRunning = item.scope != .system && running.contains(item.label)
            return item
        }
    }
}

/// Clears a message at the bottom of the window after a while.
@MainActor
final class NoticeTimer {
    private var task: Task<Void, Never>?

    func restart(seconds: Int = 20, clear: @escaping @MainActor () -> Void) {
        task?.cancel()
        task = Task {
            try? await Task.sleep(for: .seconds(seconds))
            if !Task.isCancelled { clear() }
        }
    }
}
