import Foundation

/// Something macOS starts by itself, described by a property list in a LaunchAgents or LaunchDaemons folder.
public struct StartupItem: Identifiable, Equatable, Sendable {
    public enum Scope: Sendable {
        /// In the home folder. Can be switched off or removed.
        case user
        /// In /Library, started for whoever logs in. Can be switched off for this user.
        case everyone
        /// In /Library/LaunchDaemons, run by macOS itself. Needs an administrator, so it's only shown.
        case system
    }

    public enum Timing: Equatable, Sendable {
        case alwaysRunning, atLogin, every(TimeInterval), scheduled, onDemand
    }

    public var plist: String
    public var label: String
    public var program: String?
    /// The script, when the program is something like node or python.
    public var script: String?
    public var scope: Scope
    public var timing: Timing
    public var isProgramMissing: Bool
    public var isOn = true
    public var isRunning = false

    public var id: String { plist }
    /// The app it belongs to, if its program is inside one.
    public var appPath: String? { program.flatMap(Grouping.outermostBundle) }

    /// The app's name, or else something readable made from the program or label.
    public var title: String {
        if let appPath { return ((appPath as NSString).lastPathComponent as NSString).deletingPathExtension }
        if label.hasPrefix("homebrew.mxcl.") { return String(label.dropFirst(14)) }
        if let script { return (script as NSString).lastPathComponent }
        let shells: Set<String> = ["sh", "bash", "zsh", "env", "open", "osascript", "node", "python3", "python", "ruby"]
        if let program {
            let name = (program as NSString).lastPathComponent
            if !shells.contains(name), !name.isEmpty { return name }
        }
        return label
    }

    public init(
        plist: String, label: String, program: String? = nil, script: String? = nil, scope: Scope = .user,
        timing: Timing = .atLogin, isProgramMissing: Bool = false, isOn: Bool = true, isRunning: Bool = false
    ) {
        self.plist = plist
        self.label = label
        self.program = program
        self.script = script
        self.scope = scope
        self.timing = timing
        self.isProgramMissing = isProgramMissing
        self.isOn = isOn
        self.isRunning = isRunning
    }
}

/// Reads startup items. macOS's own are left out.
public enum StartupItems {
    public static func all(home: String, library: String = "/Library") -> [StartupItem] {
        let folders: [(String, StartupItem.Scope)] = [
            (home + "/Library/LaunchAgents", .user), (library + "/LaunchAgents", .everyone),
            (library + "/LaunchDaemons", .system),
        ]
        return folders.flatMap { folder, scope in
            ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []).sorted()
                .filter { $0.hasSuffix(".plist") && !$0.hasPrefix(".") }
                .compactMap { read(folder + "/" + $0, scope: scope) }
        }
    }

    static func read(_ path: String, scope: StartupItem.Scope) -> StartupItem? {
        guard let data = FileManager.default.contents(atPath: path),
              let plist = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any],
              let label = plist["Label"] as? String, !label.isEmpty, !label.lowercased().hasPrefix("com.apple.")
        else { return nil }
        let arguments = plist["ProgramArguments"] as? [String] ?? []
        let program = (plist["Program"] as? String) ?? arguments.first
        let script = arguments.dropFirst().first { $0.hasPrefix("/") && !$0.hasSuffix("/") }

        var item = StartupItem(
            plist: path, label: label, program: program, script: script, scope: scope, timing: timing(plist),
            isProgramMissing: false, isOn: !(plist["Disabled"] as? Bool ?? false))
        // Only a full path can be checked. "node" on its own is looked up when it runs.
        if let program, program.hasPrefix("/") { item.isProgramMissing = !FileManager.default.fileExists(atPath: program) }
        return item
    }

    private static func timing(_ plist: [String: Any]) -> StartupItem.Timing {
        if plist["KeepAlive"] as? Bool == true || plist["KeepAlive"] is [String: Any] { return .alwaysRunning }
        if let seconds = plist["StartInterval"] as? Int, seconds > 0 { return .every(TimeInterval(seconds)) }
        if plist["StartCalendarInterval"] != nil { return .scheduled }
        return plist["RunAtLoad"] as? Bool == true ? .atLogin : .onDemand
    }

    /// For telling whether a startup item still belongs to anything. True if it can't be read.
    static func programExists(plist: String) -> Bool {
        read(plist, scope: .user).map { !$0.isProgramMissing } ?? true
    }

    // MARK: - launchctl

    /// What the user switched on or off, from `launchctl print-disabled`: label → on. Older systems write
    /// true for disabled and false for enabled.
    public static func parseSwitches(_ text: String) -> [String: Bool] {
        var switches: [String: Bool] = [:]
        for line in text.split(separator: "\n") {
            let parts = line.components(separatedBy: "=>")
            guard parts.count == 2 else { continue }
            let label = parts[0].trimmingCharacters(in: CharacterSet(charactersIn: "\" \t"))
            switch parts[1].trimmingCharacters(in: .whitespaces) {
            case "disabled", "true": switches[label] = false
            case "enabled", "false": switches[label] = true
            default: continue
            }
        }
        return switches
    }

    /// Labels with a process right now, from `launchctl list`: process, last status, label.
    public static func parseRunning(_ text: String) -> Set<String> {
        Set(text.split(separator: "\n").compactMap { line in
            let columns = line.split(separator: "\t")
            return columns.count == 3 && Int(columns[0]) != nil ? String(columns[2]) : nil
        })
    }

    /// The launchctl steps for switching an item on or off. None for items only an administrator can change.
    public static func commands(for item: StartupItem, on: Bool, user: UInt32) -> [[String]] {
        guard item.scope != .system, isSafeLabel(item.label) else { return [] }
        let domain = "gui/\(user)", service = "\(domain)/\(item.label)"
        return on
            ? [["enable", service], ["bootstrap", domain, item.plist]]
            : [["disable", service], ["bootout", service]]
    }

    /// A slash would make launchctl read the rest as something else.
    static func isSafeLabel(_ label: String) -> Bool { !label.isEmpty && !label.contains("/") && !label.hasPrefix("-") }

    /// Only property lists directly inside the home folder's LaunchAgents may be moved to the Trash.
    public static func mayTrash(_ path: String, home: String) -> Bool {
        let folder = home + "/Library/LaunchAgents/"
        guard path.hasPrefix(folder), path.hasSuffix(".plist") else { return false }
        let name = path.dropFirst(folder.count)
        return !name.contains("/") && !name.hasPrefix(".") && !name.lowercased().hasPrefix("com.apple.")
    }

    /// Moves a startup item's property list to the Trash. The program itself stays.
    public static func remove(_ item: StartupItem, home: String) -> Bool {
        item.scope == .user && mayTrash(item.plist, home: home) && Cleaner.isReallyInside(item.plist, home: home)
            && Cleaner.moveToTrash(item.plist)
    }
}
