import Foundation

/// A folder in `~/Library` where apps keep their own files.
public enum LibraryPlace: String, CaseIterable, Sendable {
    case applicationSupport = "Application Support"
    case containers = "Containers"
    case groupContainers = "Group Containers"
    case applicationScripts = "Application Scripts"
    case caches = "Caches"
    case httpStorages = "HTTPStorages"
    case webKit = "WebKit"
    case preferences = "Preferences"
    case savedState = "Saved Application State"
    case launchAgents = "LaunchAgents"
    case cookies = "Cookies"
    case logs = "Logs"

    public var title: String {
        switch self {
        case .applicationSupport: "App data"
        case .containers: "App data and documents"
        case .groupContainers: "Data shared between its apps"
        case .applicationScripts: "Scripts"
        case .caches: "Caches"
        case .httpStorages, .cookies: "Website data and cookies"
        case .webKit: "Web view data"
        case .preferences: "Settings"
        case .savedState: "Window positions"
        case .launchAgents: "Startup item"
        case .logs: "Logs"
        }
    }

    /// May hold things a person made, not just settings and downloads.
    var mayHoldDocuments: Bool { self == .containers || self == .groupContainers }

    /// Where an app that's still in use may keep someone's work: Postgres keeps its databases in Application Support.
    public var holdsAppData: Bool { mayHoldDocuments || self == .applicationSupport }
}

/// One file or folder an app keeps in the Library.
public struct LeftoverFile: Identifiable, Equatable, Sendable {
    public var path: String
    public var place: LibraryPlace
    /// Found by the app's name rather than its identifier.
    public var isMatchedByName: Bool
    /// Ticked to begin with. Off for folders another app may be sharing.
    public var isSuggested: Bool
    public var size: UInt64

    public var id: String { path }

    public init(
        path: String, place: LibraryPlace, isMatchedByName: Bool = false, isSuggested: Bool = true, size: UInt64 = 0
    ) {
        self.path = path
        self.place = place
        self.isMatchedByName = isMatchedByName
        self.isSuggested = isSuggested
        self.size = size
    }
}

/// Files left by an app that isn't installed any more.
public struct Leftover: Identifiable, Equatable, Sendable {
    public var identifier: String
    public var files: [LeftoverFile]
    public var lastChanged: Date?
    /// Another app from the same maker is installed, and may still use these.
    public var sharesMaker: Bool

    public var id: String { identifier }
    public var size: UInt64 { files.reduce(0) { $0 + $1.size } }
    public var mayHoldDocuments: Bool { files.contains { $0.place.mayHoldDocuments } }

    /// Ticked to begin with only if it's old, nothing else could be using it, and it can't hold documents.
    public func isSuggested(now: Date) -> Bool {
        guard let lastChanged, !sharesMaker, !mayHoldDocuments else { return false }
        return now.timeIntervalSince(lastChanged) > 90 * 86_400
    }

    public init(identifier: String, files: [LeftoverFile], lastChanged: Date? = nil, sharesMaker: Bool = false) {
        self.identifier = identifier
        self.files = files
        self.lastChanged = lastChanged
        self.sharesMaker = sharesMaker
    }

    /// "com.acme.Paint-Pro" → "Paint Pro".
    public var title: String {
        let last = identifier.split(separator: ".").last.map(String.init) ?? identifier
        let words = last.replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: "_", with: " ")
        return words.prefix(1).uppercased() + words.dropFirst()
    }
}

/// Decides which files in the Library belong to which app. Anything it isn't sure about, it leaves out.
public enum LeftoverRules {
    // MARK: - Names

    /// The app identifier in a file name: "com.acme.app.savedState" → "com.acme.app".
    static func identifier(in name: String, place: LibraryPlace) -> String? {
        var name = name
        switch place {
        case .preferences, .launchAgents:
            guard name.hasSuffix(".plist") else { return nil }
            name.removeLast(6)
        case .savedState:
            guard name.hasSuffix(".savedState") else { return nil }
            name.removeLast(11)
        case .httpStorages, .cookies:
            if name.hasSuffix(".binarycookies") { name.removeLast(14) }
        case .groupContainers:
            // "group.com.acme.app", or "ABCDE12345.com.acme.app" with the maker's ten-character team code.
            let parts = name.split(separator: ".", maxSplits: 1)
            guard parts.count == 2 else { return nil }
            let isTeam = parts[0].count == 10 && parts[0].allSatisfy { $0.isNumber || ($0.isUppercase && $0.isASCII) }
            guard parts[0] == "group" || isTeam else { return nil }
            name = String(parts[1])
            if name.hasPrefix("group.") { name.removeFirst(6) }
        default: break
        }
        return name.isEmpty ? nil : name
    }

    /// True for the identifier itself and anything named under it: com.acme.app and com.acme.app.helper.
    static func belongs(_ name: String, to id: String) -> Bool {
        let name = name.lowercased(), id = id.lowercased()
        if name == id { return true }
        // "com.acme" alone would claim everything its maker ever shipped.
        return id.split(separator: ".").count >= 3 && name.hasPrefix(id + ".")
    }

    static func isApple(_ name: String) -> Bool {
        let name = name.lowercased()
        return name.hasPrefix("com.apple.") || name == "com.apple" || name.contains(".com.apple.")
            || name.hasPrefix("group.com.apple")
    }

    /// Names too general to say whose folder it is, and folders macOS itself keeps in Application Support.
    static let sharedNames: Set<String> = [
        "google", "microsoft", "adobe", "apple", "mozilla", "jetbrains", "oracle", "bravesoftware", "steam apps",
        "data", "default", "developer", "helper", "launcher", "update", "updater", "installer", "java", "python", "node",
        "app", "electron", "main", "desktop", "client", "common", "shared", "logs", "caches", "cache", "plugins",
        "addressbook", "accounts", "animoji", "assistant", "audio", "baseband", "calendar", "callhistorydb",
        "callhistorytransactions", "clouddocs", "cloudkit", "coreparsec", "crashreporter", "diskimages", "dock", "facetime",
        "fileprovider", "icdd", "icloud", "icons", "identityservices", "keychains", "knowledge", "mail", "messages",
        "metadata", "mobilesync", "music", "networkserviceproxy", "notes", "notificationcenter", "photos", "quick look",
        "reminders", "safari", "sesstorage", "siri", "spotlight", "stickers", "syncservices", "syspolicyd", "tipsd",
        "videosubscriptionsd", "diagnosticreports", "homebrew",
    ]

    // MARK: - One app

    /// Everything a given app keeps in the Library.
    /// - Parameter apps: all installed apps, so nothing another one uses is included.
    public static func files(of app: InstalledApp, apps: [InstalledApp], home: String) -> [LeftoverFile] {
        guard !app.isFromApple else { return [] }
        let others = apps.filter { $0.path != app.path }
        // A second copy of the same app uses the same files.
        if let id = app.bundleID?.lowercased(), others.contains(where: { $0.bundleID?.lowercased() == id }) { return [] }

        var files: [LeftoverFile] = []
        if let id = app.bundleID, id.split(separator: ".").count >= 2 {
            let hasSibling = maker(id).map { maker in others.contains { $0.bundleID.flatMap(self.maker) == maker } } ?? true
            for (path, place, name) in entries(home: home) where !isApple(name) {
                guard let found = identifier(in: name, place: place), belongs(found, to: id),
                      !others.contains(where: { claims(found, $0, over: id) }) else { continue }
                files.append(LeftoverFile(
                    path: path, place: place, isSuggested: place != .groupContainers || !hasSibling))
            }
        }
        let otherNames = Set(others.flatMap(\.folderNames).map { $0.lowercased() })
        for place in [LibraryPlace.applicationSupport, .caches, .logs] {
            for (path, name) in namedFolders(in: place, home: home) {
                let lowered = name.lowercased()
                guard app.folderNames.contains(where: { $0.lowercased() == lowered }), lowered.count >= 3,
                      !sharedNames.contains(lowered), !otherNames.contains(lowered),
                      !files.contains(where: { $0.path == path }) else { continue }
                files.append(LeftoverFile(path: path, place: place, isMatchedByName: true))
            }
        }
        return files.filter { mayTrash($0.path, home: home) }
    }

    /// Helpers an app installed for every user of the Mac. Only an administrator can remove these, so they're
    /// shown, never touched.
    public static func systemFiles(of app: InstalledApp, library: String = "/Library") -> [String] {
        guard let id = app.bundleID, !app.isFromApple, id.split(separator: ".").count >= 3 else { return [] }
        return ["LaunchAgents", "LaunchDaemons", "PrivilegedHelperTools", "Application Support"].flatMap { folder in
            ((try? FileManager.default.contentsOfDirectory(atPath: library + "/" + folder)) ?? []).sorted().filter { name in
                belongs(name.hasSuffix(".plist") ? String(name.dropLast(6)) : name, to: id)
            }.map { "\(library)/\(folder)/\($0)" }
        }
    }

    /// Another app's more exact claim on an identifier: com.acme.app.beta belongs to the beta, not to com.acme.app.
    private static func claims(_ name: String, _ other: InstalledApp, over id: String) -> Bool {
        if let otherID = other.bundleID, otherID.count > id.count, belongs(name, to: otherID) { return true }
        return other.innerIDs.contains { $0.count >= id.count && belongs(name, to: $0) }
    }

    // MARK: - Apps that are gone

    /// Identifiers of command-line tools and shared parts of macOS, which never have an app.
    static let withoutApps = [
        "org.cups.", "org.swift.", "org.llvm.", "org.python.", "org.nodejs.", "org.x.", "org.videolan.libdvdcss",
        "com.oracle.java", "net.java.", "org.sparkle-project.", "com.crashlytics", "com.google.keystone",
        "com.microsoft.autoupdate", "com.microsoft.oneauth", "com.adobe.", "com.plausiblelabs.",
    ]

    private static let domains: Set<String> = [
        "com", "org", "net", "io", "co", "dev", "app", "me", "us", "uk", "de", "fr", "jp", "ch", "ru", "cn", "eu", "info",
        "tv", "ai", "so", "xyz", "in", "nl", "se", "it", "pl", "br", "au", "ca", "lk", "design", "software", "tech", "cc",
        "company", "at", "be", "cz", "dk", "es", "fi", "kr", "no", "nz", "tw", "fm", "gg", "im", "is", "sh", "to", "studio",
    ]

    static func looksLikeIdentifier(_ name: String) -> Bool {
        let parts = name.split(separator: ".", omittingEmptySubsequences: false)
        return parts.count >= 3 && domains.contains(parts[0].lowercased())
            && parts.allSatisfy { !$0.isEmpty && $0.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") } }
    }

    /// Files whose app isn't installed. Without sizes.
    /// - Parameter isKnown: asks macOS whether an app with this identifier exists anywhere, such as on another disk.
    public static func orphans(
        home: String, apps: [InstalledApp], isKnown: (String) -> Bool = { _ in false }
    ) -> [Leftover] {
        var byIdentifier: [String: [LeftoverFile]] = [:]
        for (path, place, name) in entries(home: home) where place != .groupContainers {
            guard !isApple(name), let id = identifier(in: name, place: place), looksLikeIdentifier(id),
                  !withoutApps.contains(where: { id.lowercased().hasPrefix($0) }), mayTrash(path, home: home)
            else { continue }
            byIdentifier[id.lowercased(), default: []].append(LeftoverFile(path: path, place: place))
        }

        // Shortest first, so com.acme.app.helper joins com.acme.app.
        var groups: [(id: String, files: [LeftoverFile])] = []
        for (id, files) in byIdentifier.sorted(by: { ($0.key.count, $0.key) < ($1.key.count, $1.key) }) {
            if let index = groups.firstIndex(where: { belongs(id, to: $0.id) }) {
                groups[index].files += files
            } else {
                groups.append((id, files))
            }
        }

        let installed = Set(apps.flatMap { app in app.innerIDs.union(app.bundleID.map { [$0] } ?? []) }.map { $0.lowercased() })
        let makers = Set(installed.compactMap(maker))
        return groups.compactMap { id, files in
            // Related in either direction counts as installed.
            guard !installed.contains(where: { belongs(id, to: $0) || belongs($0, to: id) }) else { return nil }
            // A startup item whose program is still there belongs to something, even without an app.
            let agents = files.filter { $0.place == .launchAgents }
            guard !agents.contains(where: { StartupItems.programExists(plist: $0.path) }) else { return nil }
            let written = writtenIdentifier(files) ?? id
            guard !isKnown(written) else { return nil }
            return Leftover(
                identifier: written, files: files, lastChanged: files.compactMap { lastChange(of: $0.path) }.max(),
                sharesMaker: maker(id).map(makers.contains) ?? false)
        }
    }

    /// "com.acme.app" → "com.acme". Nil for hosts that many makers share.
    static func maker(_ id: String) -> String? {
        let parts = id.lowercased().split(separator: ".").prefix(2)
        let maker = parts.joined(separator: ".")
        return parts.count < 2 || ["com.github", "io.github", "com.electron", "com.yourcompany"].contains(maker) ? nil : maker
    }

    /// Identifiers are compared in lower case, but shown the way the app wrote them.
    private static func writtenIdentifier(_ files: [LeftoverFile]) -> String? {
        files.compactMap { identifier(in: ($0.path as NSString).lastPathComponent, place: $0.place) }
            .min { $0.count < $1.count }
    }

    /// When a file, a folder or anything directly inside it last changed.
    static func lastChange(of path: String) -> Date? {
        func date(_ path: String) -> Date? {
            (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date
        }
        let inside = CleanupRules.isPlainFolder(path)
            ? ((try? FileManager.default.contentsOfDirectory(atPath: path)) ?? []).filter { $0 != ".DS_Store" } : []
        return ([path] + inside.prefix(500).map { path + "/" + $0 }).compactMap(date).max()
    }

    // MARK: - Files

    /// Every item in the Library places, links left out.
    static func entries(home: String) -> [(path: String, place: LibraryPlace, name: String)] {
        var entries: [(path: String, place: LibraryPlace, name: String)] = []
        func add(_ folder: String, _ place: LibraryPlace) {
            guard CleanupRules.isPlainFolder(folder) else { return }
            for name in ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []).sorted()
            where !name.hasPrefix(".") {
                let path = folder + "/" + name
                guard CleanupRules.isPlainFolder(path) || CleanupRules.isPlainFile(path) else { continue }
                entries.append((path, place, name))
            }
        }
        for place in LibraryPlace.allCases { add(home + "/Library/" + place.rawValue, place) }
        add(home + "/Library/Preferences/ByHost", .preferences)
        return entries
    }

    /// Folders by name. "Google/Chrome" is listed as "Google Chrome", because some makers use one folder for all.
    private static func namedFolders(in place: LibraryPlace, home: String) -> [(path: String, name: String)] {
        let root = home + "/Library/" + place.rawValue
        return CleanupRules.folders(in: root).filter { !$0.hasPrefix(".") && !isApple($0) }.flatMap { name in
            var found = [(path: root + "/" + name, name: name)]
            if makersWithOneFolder.contains(name) {
                for product in CleanupRules.folders(in: root + "/" + name) {
                    found.append((path: "\(root)/\(name)/\(product)", name: "\(name) \(product)"))
                }
            }
            return found
        }
    }

    /// Makers whose apps each get a folder inside one shared folder.
    private static let makersWithOneFolder: Set<String> = ["Google", "Microsoft", "Mozilla", "Adobe"]

    /// The last check before anything in the Library is moved to the Trash, made on the path alone.
    static func mayTrash(_ path: String, home: String) -> Bool {
        guard path.hasPrefix(home + "/Library/") else { return false }
        let parts = path.dropFirst(home.count + 9).split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard parts.count >= 2, let place = LibraryPlace(rawValue: parts[0]),
              !parts.contains(where: { $0.isEmpty || $0.hasPrefix(".") || isApple($0) }) else { return false }
        let name = parts[1].lowercased()
        if parts.count == 2 {
            return !sharedNames.contains(name) && !(place == .preferences && name == "byhost")
        }
        guard parts.count == 3 else { return false }
        switch place {
        case .preferences: return parts[1] == "ByHost" && parts[2].hasSuffix(".plist")
        case .applicationSupport, .caches, .logs: return makersWithOneFolder.contains(parts[1])
        default: return false
        }
    }
}

/// Moves apps and their files to the Trash.
public enum Uninstaller {
    public struct Outcome: Sendable {
        /// False if the app itself couldn't be moved. Its files are then left alone too.
        public var isAppGone = false
        public var trashed: UInt64 = 0
        public var skipped: [String] = []

        public init() {}
    }

    /// The app goes first. If that fails, nothing else is touched, so an app is never left without its settings.
    /// - Parameter chosen: paths ticked in the list. Only those that still belong to the app are moved.
    public static func uninstall(
        _ app: InstalledApp, chosen: Set<String>, apps: [InstalledApp], home: String, folders: [String]? = nil
    ) -> Outcome {
        var outcome = Outcome()
        let files = LeftoverRules.files(of: app, apps: apps, home: home)
        let folders = folders ?? AppFinder.folders(home: home)
        guard AppFinder.mayTrash(app.path, folders: folders), CleanupRules.isPlainFolder(app.path),
              // Something else may have taken its place since the list was made.
              AppFinder.app(at: app.path).bundleID == app.bundleID, Cleaner.moveToTrash(app.path) else { return outcome }
        outcome.isAppGone = true
        outcome.trashed = app.size
        let chosenFiles = files.filter { chosen.contains($0.path) }
        trash(chosenFiles, home: home, into: &outcome)
        return outcome
    }

    /// Clears files of apps that are gone. Each one is looked up again first.
    public static func clear(
        _ leftovers: [Leftover], home: String, apps: [InstalledApp], isKnown: (String) -> Bool = { _ in false }
    ) -> Outcome {
        var outcome = Outcome()
        let current = Set(LeftoverRules.orphans(home: home, apps: apps, isKnown: isKnown).flatMap(\.files).map(\.path))
        for leftover in leftovers {
            let files = leftover.files.filter { current.contains($0.path) }
            if files.isEmpty { outcome.skipped.append(leftover.title) }
            trash(files, home: home, into: &outcome)
        }
        return outcome
    }

    private static func trash(_ files: [LeftoverFile], home: String, into outcome: inout Outcome) {
        for file in files {
            guard LeftoverRules.mayTrash(file.path, home: home), Cleaner.isReallyInside(file.path, home: home),
                  Cleaner.moveToTrash(file.path) else {
                outcome.skipped.append((file.path as NSString).lastPathComponent)
                continue
            }
            outcome.trashed += file.size
        }
    }
}
