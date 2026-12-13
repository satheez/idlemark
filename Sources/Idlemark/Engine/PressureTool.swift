import Foundation

/// Runs Apple's own `memory_pressure` tool in its simulate mode, which tells apps memory is short
/// without using any. It needs administrator rights, so macOS shows its standard password window.
/// Idlemark never sees the password.
enum PressureTool {
    enum Outcome { case done, cancelled, failed }

    private static let script = """
        do shell script "/usr/bin/memory_pressure -S -l warn -s 6 >/dev/null 2>&1" \
        with prompt "Idlemark wants to ask open apps to release spare memory. Nothing will be closed." \
        with administrator privileges
        """

    static func run() async -> Outcome {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: runAndWait())
            }
        }
    }

    private static func runAndWait() -> Outcome {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", script]
        process.standardOutput = FileHandle.nullDevice
        let errors = Pipe()
        process.standardError = errors
        do {
            try process.run()
        } catch {
            return .failed
        }
        let message = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        if process.terminationStatus == 0 { return .done }
        // -128 is AppleScript's "user cancelled".
        return message.contains("-128") ? .cancelled : .failed
    }
}
