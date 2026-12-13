import Foundation

/// Reads `ps -axww -o pid,ppid,uid,rss,%cpu,comm`. The header line has no numbers, so it drops out by itself.
///
/// macOS only lets an app read detailed figures for the user's own processes. `ps` is allowed to
/// see the rest, so it fills in macOS's processes.
public enum PSParser {
    public static func parse(_ output: String, excludingUID ownUID: UInt32) -> [ProcessSample] {
        output.split(separator: "\n").compactMap { line in
            let fields = line.split(separator: " ", maxSplits: 5, omittingEmptySubsequences: true)
            guard fields.count == 6,
                  let pid = Int32(fields[0]), let parent = Int32(fields[1]),
                  let uid = UInt32(fields[2]), uid != ownUID,
                  let kilobytes = UInt64(fields[3]), let cpu = Double(fields[4])
            else { return nil }
            let path = fields[5].trimmingCharacters(in: .whitespaces)
            return ProcessSample(
                pid: pid, parentPID: parent, name: displayName(path: path),
                path: path, memory: kilobytes * 1024, cpu: cpu, isOwn: false
            )
        }
    }

    public static func displayName(path: String) -> String {
        path.split(separator: "/").last.map(String.init) ?? path
    }
}

/// Reads the block returned by `sysctl(KERN_PROCARGS2)`: argument count, executable path,
/// padding zeros, then the arguments.
public enum ArgumentParser {
    public static func parse(_ bytes: [UInt8]) -> [String] {
        guard bytes.count > 4 else { return [] }
        let count = Int(bytes[0]) | Int(bytes[1]) << 8 | Int(bytes[2]) << 16 | Int(bytes[3]) << 24
        var index = 4
        while index < bytes.count, bytes[index] != 0 { index += 1 }
        while index < bytes.count, bytes[index] == 0 { index += 1 }

        var arguments: [String] = []
        while arguments.count < count, index < bytes.count {
            let start = index
            while index < bytes.count, bytes[index] != 0 { index += 1 }
            arguments.append(String(decoding: bytes[start..<index], as: UTF8.self))
            index += 1
        }
        return arguments
    }

    static let interpreters = ["node", "python", "ruby", "php", "java", "bun", "deno", "perl"]

    public static func isInterpreter(_ name: String) -> Bool {
        let lowered = name.lowercased()
        return interpreters.contains { lowered.hasPrefix($0) }
    }
}

/// Finds a name a person would recognize.
public enum ProcessNamer {
    /// - Returns: the name to show, and the script for interpreters (empty for other programs).
    public static func identify(name: String, arguments: [String]) -> (name: String, script: String) {
        let rest = Array(arguments.dropFirst())
        // `python -m package` and `java -jar file` name the program in the next argument.
        if let flag = rest.firstIndex(where: { $0 == "-m" || $0 == "-jar" }), flag + 1 < rest.count,
           !rest[..<flag].contains(where: { !$0.hasPrefix("-") && !$0.isEmpty }) {
            return ("\(name) · \(shortened(script: rest[flag + 1]))", rest[flag + 1])
        }
        if let script = rest.first(where: { !$0.hasPrefix("-") && !$0.isEmpty }) {
            return ("\(name) · \(shortened(script: script))", script)
        }
        // Some tools replace their command line with a title, such as "npm exec some-server".
        if let title = arguments.first, title.contains(" "), !title.hasPrefix("/") {
            return (String(title.trimmingCharacters(in: .whitespaces).prefix(48)), title)
        }
        return (name, "")
    }

    private static let genericFiles: Set<String> = [
        "index", "main", "server", "cli", "app", "start", "run", "bin", "worker", "__main__", "launcher",
    ]
    private static let genericFolders: Set<String> = [
        "dist", "build", "src", "lib", "bin", "out", "server", "cjs", "esm", "js", "package", "scripts", "versions",
        "current", "latest",
    ]

    /// "index.js" says nothing, so use the package it belongs to.
    static func shortened(script: String) -> String {
        let parts = script.split(separator: "/").map(String.init)
        guard let file = parts.last else { return script }
        let stem = file.split(separator: ".").first.map(String.init) ?? file
        guard genericFiles.contains(stem.lowercased()) else { return String(file.prefix(48)) }

        if let modules = parts.lastIndex(of: "node_modules"), modules + 1 < parts.count - 1 {
            let package = parts[modules + 1]
            if package.hasPrefix("@"), modules + 2 < parts.count - 1 { return package + "/" + parts[modules + 2] }
            return package
        }
        return owner(of: parts.dropLast()) ?? file
    }

    /// Some programs are stored under their version number: `claude/versions/2.1.0` → "claude 2.1.0".
    public static func displayName(path: String) -> String {
        let base = PSParser.displayName(path: path)
        guard isVersion(base) else { return base }
        let parts = path.split(separator: "/").map(String.init)
        return owner(of: parts.dropLast()).map { "\($0) \(base)" } ?? base
    }

    private static func owner(of folders: ArraySlice<String>) -> String? {
        folders.last { !genericFolders.contains($0.lowercased()) && !isVersion($0) }
    }

    static func isVersion(_ text: String) -> Bool {
        // Also covers builds such as 2026.12.04-3564be9.
        let number = text.hasPrefix("v") ? text.dropFirst() : Substring(text)
        let digits = number.prefix(while: { $0 != "-" && $0 != "+" })
        return digits.contains(".") && digits.first?.isNumber == true
            && digits.allSatisfy { $0.isNumber || $0 == "." }
    }
}
