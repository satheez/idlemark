import Foundation

/// An app in one of the Applications folders.
public struct InstalledApp: Identifiable, Equatable, Sendable {
    public var path: String
    public var name: String
    public var bundleID: String?
    public var version: String?
    /// Every name its folders in the Library may carry.
    public var folderNames: [String]
    /// Identifiers of the helpers and extensions inside it.
    public var innerIDs: Set<String>
    /// Set if Homebrew installed it.
    public var homebrewName: String?
    public var lastUsed: Date?
    public var size: UInt64

    public var id: String { path }
    /// Apple's own apps can go to the Trash, but macOS shares their files, so those are left alone.
    public var isFromApple: Bool { bundleID?.lowercased().hasPrefix("com.apple.") ?? false }

    public init(
        path: String, name: String, bundleID: String? = nil, version: String? = nil, folderNames: [String]? = nil,
        innerIDs: Set<String> = [], homebrewName: String? = nil, lastUsed: Date? = nil, size: UInt64 = 0
    ) {
        self.path = path
        self.name = name
        self.bundleID = bundleID
        self.version = version
        self.folderNames = folderNames ?? [name]
        self.innerIDs = innerIDs
        self.homebrewName = homebrewName
        self.lastUsed = lastUsed
        self.size = size
    }
}

/// Finds installed apps.
public enum AppFinder {
    public static func folders(home: String) -> [String] { ["/Applications", home + "/Applications"] }

    /// Where Homebrew keeps a folder for each app it installed.
    public static let homebrewFolders = ["/opt/homebrew/Caskroom", "/usr/local/Caskroom"]

    /// Apps in the given folders and in the folders directly inside them, such as Utilities. Without sizes.
    public static func apps(in folders: [String], homebrew: [String] = homebrewFolders) -> [InstalledApp] {
        let casks = homebrewNames(in: homebrew)
        var found: [InstalledApp] = []
        for folder in folders {
            for name in CleanupRules.folders(in: folder) where !name.hasPrefix(".") {
                let path = folder + "/" + name
                if name.hasSuffix(".app") {
                    found.append(app(at: path, casks: casks))
                } else {
                    found += CleanupRules.folders(in: path).filter { $0.hasSuffix(".app") && !$0.hasPrefix(".") }
                        .map { app(at: path + "/" + $0, casks: casks) }
                }
            }
        }
        return found
    }

    static func app(at path: String, casks: [String: String] = [:]) -> InstalledApp {
        let file = (path as NSString).lastPathComponent
        let name = (file as NSString).deletingPathExtension
        let info = infoPlist(of: path) ?? [:]
        func text(_ key: String) -> String? {
            (info[key] as? String).flatMap { $0.isEmpty || $0.contains("$(") ? nil : $0 }
        }
        var names: [String] = []
        for candidate in [name, text("CFBundleDisplayName"), text("CFBundleName"), text("CFBundleExecutable")] {
            if let candidate, !names.contains(where: { $0.lowercased() == candidate.lowercased() }) {
                names.append(candidate)
            }
        }
        return InstalledApp(
            path: path, name: name, bundleID: text("CFBundleIdentifier"),
            version: text("CFBundleShortVersionString") ?? text("CFBundleVersion"), folderNames: names,
            innerIDs: innerIDs(of: path), homebrewName: casks[file])
    }

    static func infoPlist(of bundle: String) -> [String: Any]? {
        guard let data = FileManager.default.contents(atPath: bundle + "/Contents/Info.plist") else { return nil }
        return (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any]
    }

    private static func innerIDs(of path: String) -> Set<String> {
        var ids: Set<String> = []
        for folder in ["PlugIns", "XPCServices", "Library/LoginItems", "Library/LaunchServices", "Frameworks", "Helpers",
                       "Extensions", "Library/SystemExtensions", "MacOS", "Resources"] {
            let inside = path + "/Contents/" + folder
            for name in CleanupRules.folders(in: inside)
            where ["app", "appex", "xpc", "systemextension"].contains((name as NSString).pathExtension) {
                if let id = infoPlist(of: inside + "/" + name)?["CFBundleIdentifier"] as? String { ids.insert(id) }
            }
        }
        return ids
    }

    /// App file name → Homebrew's name for it. Homebrew leaves a link to each app in its Caskroom.
    static func homebrewNames(in folders: [String]) -> [String: String] {
        var names: [String: String] = [:]
        for folder in folders {
            for cask in CleanupRules.folders(in: folder) where !cask.hasPrefix(".") {
                for version in CleanupRules.folders(in: folder + "/" + cask) {
                    let inside = (try? FileManager.default.contentsOfDirectory(atPath: "\(folder)/\(cask)/\(version)")) ?? []
                    for file in inside where file.hasSuffix(".app") { names[file] = cask }
                }
            }
        }
        return names
    }

    /// The last check before an app is moved to the Trash, made on the path alone: an app directly inside an
    /// Applications folder, or one folder deeper.
    static func mayTrash(_ path: String, folders: [String]) -> Bool {
        guard path.hasSuffix(".app"), let folder = folders.first(where: { path.hasPrefix($0 + "/") }) else { return false }
        let parts = path.dropFirst(folder.count + 1).split(separator: "/", omittingEmptySubsequences: false)
        return (1...2).contains(parts.count) && !parts.contains { $0.isEmpty || $0.hasPrefix(".") }
            && !parts.dropLast().contains { $0.hasSuffix(".app") }
    }
}
