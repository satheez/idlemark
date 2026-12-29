import Foundation

public enum CleanupCategory: Int, CaseIterable, Sendable {
    case apps, browsers, browsingData, developer, logs, installers

    public var title: String {
        switch self {
        case .apps: "App caches"
        case .browsers: "Browser caches"
        case .browsingData: "History and cookies"
        case .developer: "Developer caches"
        case .logs: "Logs"
        case .installers: "Installers in Downloads"
        }
    }
}

public enum CleanupMethod: Sendable {
    /// Delete what's inside a folder that fills itself again.
    case deleteContents
    /// Move the item to the Trash, where it can be put back.
    case trash
    /// Delete one browser file and the files that go with it. Not the Trash, because cookies are as good as passwords.
    case deleteFiles
}

public struct CleanupItem: Identifiable, Equatable, Sendable {
    public var path: String
    public var title: String
    public var detail: String
    public var category: CleanupCategory
    public var method: CleanupMethod
    /// Ticked to begin with. Only for things that come back by themselves at no real cost.
    public var isSuggested: Bool
    /// The open app or running program that is using this right now, if any.
    public var usedBy: String?
    /// Set when only the tool that owns the cache may clean it. Idlemark then leaves it alone.
    public var command: String?
    /// The bundle identifier the folder is named after, if it looks like one.
    public var bundleID: String?
    /// The app it belongs to, for the icon.
    public var appPath: String?
    public var isUpdateFiles = false
    public var size: UInt64 = 0

    public var id: String { path }
    public var isSelectable: Bool { usedBy == nil && command == nil }

    /// Made-up rows for screenshots. Nothing is cleaned from them: the cleaner checks every path again first.
    public static func sample(
        path: String, title: String, detail: String, category: CleanupCategory, method: CleanupMethod = .deleteContents,
        isSuggested: Bool, usedBy: String? = nil, command: String? = nil, appPath: String? = nil, size: UInt64
    ) -> CleanupItem {
        CleanupItem(
            path: path, title: title, detail: detail, category: category, method: method, isSuggested: isSuggested,
            usedBy: usedBy, command: command, appPath: appPath, size: size)
    }
}

/// Decides what may be cleaned. Nothing outside these rules is ever deleted.
public enum CleanupRules {
    struct Rule {
        var path: String
        var title: String
        var detail: String
        var isSuggested: Bool
        var bundleID: String?
    }

    /// Paths inside the home folder.
    static let developerRules: [Rule] = [
        Rule(path: "Library/Developer/Xcode/DerivedData", title: "Xcode build files",
             detail: "Made again the next time you build.", isSuggested: true, bundleID: "com.apple.dt.Xcode"),
        Rule(path: "Library/Developer/CoreSimulator/Caches", title: "Simulator caches",
             detail: "Made again when a simulator starts.", isSuggested: true,
             bundleID: "com.apple.iphonesimulator"),
        Rule(path: "Library/Developer/Xcode/iOS DeviceSupport", title: "Xcode device support",
             detail: "Copied again when you connect each device, which takes a while.", isSuggested: false,
             bundleID: "com.apple.dt.Xcode"),
        Rule(path: ".npm/_cacache", title: "npm downloads",
             detail: "Downloaded again when needed. Your projects aren't touched.", isSuggested: true),
        Rule(path: ".bun/install/cache", title: "Bun downloads",
             detail: "Downloaded again when needed. Your projects aren't touched.", isSuggested: true),
        Rule(path: ".composer/cache", title: "Composer downloads",
             detail: "Downloaded again when needed. Your projects aren't touched.", isSuggested: true),
        Rule(path: ".cargo/registry/cache", title: "Cargo downloads",
             detail: "Downloaded again when needed. Your projects aren't touched.", isSuggested: true),
        Rule(path: ".android/cache", title: "Android SDK downloads",
             detail: "Downloaded again when needed.", isSuggested: true),
        Rule(path: ".gradle/caches", title: "Gradle caches",
             detail: "Stop Gradle builds first. The next build downloads everything again and is slow.",
             isSuggested: false),
    ]

    /// Cache folders that belong to command-line tools.
    static let developerCaches: [String: String] = [
        "homebrew": "Homebrew downloads", "pip": "pip downloads", "cocoapods": "CocoaPods downloads",
        "yarn": "Yarn downloads", "go-build": "Go build files", "composer": "Composer downloads",
        "node-gyp": "node-gyp headers", "typescript": "TypeScript type downloads", "pnpm": "pnpm cache",
        "org.swift.swiftpm": "Swift package downloads", "bun": "Bun cache", "deno": "Deno cache",
        "ms-playwright": "Playwright browsers", "ms-playwright-mcp": "Playwright MCP browsers",
        "huggingface": "Hugging Face models", "puppeteer": "Puppeteer browsers", "uv": "uv Python packages",
    ]

    /// Tools whose cache breaks if anything else edits it. uv's documentation says so outright.
    static let selfManaged: [String: String] = ["uv": "uv cache clean"]

    /// These sit in the cache folder, but tools stop working until they're downloaded again.
    static let costlyCaches = ["playwright", "puppeteer", "cypress", "huggingface", "whisper", "model", "torch"]

    /// Cache folders macOS looks after itself.
    static func isManagedByMacOS(_ name: String) -> Bool {
        let lowered = name.lowercased()
        return lowered.hasPrefix("com.apple.") || lowered.hasPrefix(".")
            || ["cloudkit", "geoservices", "passkit", "familycircle", "askpermission", "familycircled"].contains(lowered)
    }

    /// Everything that could be cleaned, without sizes.
    /// - Parameter processes: what is running now. A cache that a program is running from is marked as in use.
    public static func candidates(
        home: String, apps: [RunningApp], processes: [ProcessSample] = []
    ) -> [CleanupItem] {
        listed(home: home, apps: apps).map { item in
            var item = item
            let folder = PSParser.displayName(path: item.path)
            if item.method == .deleteContents, let command = selfManaged[folder.lowercased()] {
                item.command = command
                item.isSuggested = false
                item.usedBy = nil
                item.detail = "Only uv should clean this. Copy the command and run it in Terminal."
            } else if item.method == .deleteContents, item.command == nil, item.usedBy == nil {
                item.usedBy = program(using: item.path, folder: folder, processes: processes)
            }
            return item
        }
    }

    static func program(using path: String, folder: String, processes: [ProcessSample]) -> String? {
        let inside = path + "/"
        return processes.first { process in
            process.path.hasPrefix(inside) || process.script.hasPrefix(inside)
                || PSParser.displayName(path: process.path).lowercased() == folder.lowercased()
        }?.name
    }

    private static func listed(home: String, apps: [RunningApp]) -> [CleanupItem] {
        var items: [CleanupItem] = []

        items += Browsers.browsingData(home: home, apps: apps)
        if let docker = dockerDisk(home: home) { items.append(docker) }

        for rule in developerRules where isPlainFolder(home + "/" + rule.path) {
            items.append(CleanupItem(
                path: home + "/" + rule.path, title: rule.title, detail: rule.detail, category: .developer,
                method: .deleteContents, isSuggested: rule.isSuggested,
                usedBy: rule.bundleID.flatMap { id in apps.first { $0.bundleID == id }?.name }
            ))
        }

        let caches = home + "/Library/Caches"
        for name in folders(in: caches) where !isManagedByMacOS(name) {
            // Google's folder holds several products, so treat each one separately.
            if name == "Google" {
                for product in folders(in: caches + "/Google") {
                    items += cacheItem(path: caches + "/Google/" + product, name: product, vendor: "Google", apps: apps)
                }
            } else {
                items += cacheItem(path: caches + "/" + name, name: name, vendor: nil, apps: apps)
            }
        }

        for name in folders(in: home + "/.cache") where !name.hasPrefix(".") {
            let path = home + "/.cache/" + name
            guard !holdsLocalHistory(path) else { continue }
            items.append(CleanupItem(
                path: path, title: developerCaches[name.lowercased()] ?? name,
                detail: "May hold downloaded tools or AI models. Check before cleaning.",
                category: .developer, method: .deleteContents, isSuggested: false, usedBy: nil
            ))
        }

        if isPlainFolder(home + "/Library/Logs") {
            items.append(CleanupItem(
                path: home + "/Library/Logs", title: "App logs", detail: "Only useful for tracking down a problem.",
                category: .logs, method: .deleteContents, isSuggested: true, usedBy: nil
            ))
        }

        let downloads = home + "/Downloads"
        for name in (try? FileManager.default.contentsOfDirectory(atPath: downloads)) ?? [] where isInstaller(name) {
            items.append(CleanupItem(
                path: downloads + "/" + name, title: name, detail: "Not needed once the app is installed.",
                category: .installers, method: .trash, isSuggested: false, usedBy: nil
            ))
        }
        return items
    }

    private static func cacheItem(path: String, name: String, vendor: String?, apps: [RunningApp]) -> [CleanupItem] {
        // JetBrains editors and Android Studio keep Local History, a record of your edits, in their cache folder.
        guard !holdsLocalHistory(path) else { return [] }
        let lowered = name.lowercased()
        let toolName = developerCaches[lowered]
        let browser = Browsers.owner(ofCache: name, vendor: vendor)
        let isCostly = costlyCaches.contains { lowered.contains($0) }
        let updateSuffix = [".shipit", "-updater"].first { lowered.hasSuffix($0) }
        let owner = String(name.dropLast(updateSuffix?.count ?? 0))
        let title = [vendor, owner].compactMap { $0 }.joined(separator: " ")
        var detail = "Made again when needed."
        if isCostly { detail = "Tools that use it won't work until they download it again." }
        if updateSuffix != nil { detail = "Downloaded app updates. Fetched again when needed." }
        return [CleanupItem(
            path: path,
            title: toolName ?? (updateSuffix == nil ? title : title + " update files"),
            detail: detail,
            category: toolName != nil || isCostly ? .developer : browser != nil ? .browsers : .apps,
            method: .deleteContents,
            isSuggested: !isCostly,
            usedBy: user(ofCache: name, vendor: vendor, apps: apps) ?? user(ofCache: owner, apps: apps)
                // Some browsers' cache folders carry their maker's name, such as BraveSoftware.
                ?? browser.flatMap { browser in
                    apps.first { $0.bundleID?.lowercased() == browser.bundleID.lowercased() }?.name
                },
            bundleID: browser?.bundleID
                ?? (toolName == nil && owner.split(separator: ".").count > 2 ? owner : nil),
            isUpdateFiles: updateSuffix != nil
        )]
    }

    /// Docker keeps images, containers and volumes in one disk file, which only Docker can shrink safely.
    static func dockerDisk(home: String) -> CleanupItem? {
        let path = home + "/Library/Containers/com.docker.docker/Data/vms/0/data/Docker.raw"
        guard isPlainFile(path) else { return nil }
        return CleanupItem(
            path: path, title: "Docker images and containers",
            detail: "Only Docker should clean this. Copy the command. It keeps your volumes.",
            category: .developer, method: .deleteContents, isSuggested: false, command: "docker system prune",
            bundleID: "com.docker.docker")
    }

    /// Finds an open app that a cache folder belongs to. Errs on the side of "in use".
    static func user(ofCache name: String, vendor: String? = nil, apps: [RunningApp]) -> String? {
        let folder = name.lowercased()
        return apps.first { app in
            let bundle = app.bundleID?.lowercased() ?? ""
            let appName = app.name.lowercased()
            if appName == folder || appName.hasPrefix(folder + " ")
                || (vendor.map { "\($0) \(name)".lowercased() == appName } ?? false) { return true }
            guard !bundle.isEmpty else { return false }
            return bundle == folder || folder.hasPrefix(bundle + ".") || bundle.hasPrefix(folder + ".")
                || bundle.split(separator: ".").contains { $0 == folder }
        }?.name
    }

    static func isInstaller(_ name: String) -> Bool {
        ["dmg", "pkg", "xip"].contains((name as NSString).pathExtension.lowercased())
    }

    /// The last check before anything is deleted, made on the path alone.
    public static func mayDeleteContents(of path: String, home: String) -> Bool {
        guard path.hasPrefix(home + "/"), !path.contains("//") else { return false }
        let relative = String(path.dropFirst(home.count + 1))
        let parts = relative.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard !parts.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." }) else { return false }
        if let last = parts.last, selfManaged[last.lowercased()] != nil { return false }

        if relative == "Library/Logs" || developerRules.contains(where: { $0.path == relative }) { return true }
        if parts.count == 2, parts[0] == ".cache" { return true }
        guard parts.count >= 3, parts[0] == "Library", parts[1] == "Caches", !isManagedByMacOS(parts[2]) else {
            return false
        }
        return parts.count == 3 ? parts[2] != "Google" : parts.count == 4 && parts[2] == "Google"
    }

    /// Whether an item found by a scan may be moved to the Trash from the app. Settings, app data and the
    /// standard folders themselves are left to Finder, because losing them breaks things.
    public static func mayTrash(_ path: String, home: String) -> Bool {
        guard path.hasPrefix(home + "/") else { return false }
        let parts = path.dropFirst(home.count + 1).split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count >= 2, !parts.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." }) else { return false }
        // Never reach inside a hidden folder (.git) or a package (a Photos library): that would corrupt it.
        let isInsideSomething = parts.dropLast().contains { part in
            part.hasPrefix(".") || FolderScanner.packages.contains((String(part) as NSString).pathExtension.lowercased())
        }
        return parts[0] != "Library" && !isInsideSomething
    }

    // MARK: - Files

    static func holdsLocalHistory(_ path: String) -> Bool {
        if isPlainFolder(path + "/LocalHistory") { return true }
        return folders(in: path).contains { first in
            isPlainFolder("\(path)/\(first)/LocalHistory")
                || first.hasPrefix("AndroidStudio")
        } || path.contains("/AndroidStudio") || path.hasSuffix("/JetBrains")
    }

    /// Real folders only. A symbolic link could lead anywhere.
    static func isPlainFolder(_ path: String) -> Bool {
        let type = try? FileManager.default.attributesOfItem(atPath: path)[.type] as? FileAttributeType
        return type == .typeDirectory
    }

    static func isPlainFile(_ path: String) -> Bool {
        let type = try? FileManager.default.attributesOfItem(atPath: path)[.type] as? FileAttributeType
        return type == .typeRegular
    }

    static func folders(in path: String) -> [String] {
        guard isPlainFolder(path) else { return [] }
        return ((try? FileManager.default.contentsOfDirectory(atPath: path)) ?? [])
            .filter { isPlainFolder(path + "/" + $0) }
            .sorted()
    }
}

/// Carries out a cleanup.
public enum Cleaner {
    public struct Outcome: Sendable {
        public var freed: UInt64 = 0
        public var trashed: UInt64 = 0
        public var skipped: [String] = []

        public init() {}
    }

    /// Checks every item again, because an app may have opened since the list was made.
    public static func clean(
        _ items: [CleanupItem], home: String, apps: [RunningApp], processes: [ProcessSample] = []
    ) -> Outcome {
        var outcome = Outcome()
        let current = Dictionary(
            CleanupRules.candidates(home: home, apps: apps, processes: processes).map { ($0.path, $0) },
            uniquingKeysWith: { first, _ in first })
        for item in items {
            guard let fresh = current[item.path], fresh.isSelectable, fresh.method == item.method else {
                outcome.skipped.append(item.title)
                continue
            }
            switch fresh.method {
            case .trash:
                if moveToTrash(item.path) {
                    outcome.trashed += item.size
                } else {
                    outcome.skipped.append(item.title)
                }
            case .deleteFiles:
                guard Browsers.mayDelete(item.path, home: home), isReallyInside(item.path, home: home) else {
                    outcome.skipped.append(item.title)
                    continue
                }
                for path in Browsers.companions(of: item.path) where CleanupRules.isPlainFile(path) {
                    let size = FolderScanner.size(of: path)
                    if (try? FileManager.default.removeItem(atPath: path)) != nil { outcome.freed += size }
                }
                if CleanupRules.isPlainFile(item.path) { outcome.skipped.append(item.title) }
            case .deleteContents:
                guard CleanupRules.mayDeleteContents(of: item.path, home: home), isReallyInside(item.path, home: home)
                else {
                    outcome.skipped.append(item.title)
                    continue
                }
                let before = FolderScanner.size(of: item.path)
                // `removeItem` deletes a symbolic link itself, never what it points to.
                for name in (try? FileManager.default.contentsOfDirectory(atPath: item.path)) ?? [] {
                    try? FileManager.default.removeItem(atPath: item.path + "/" + name)
                }
                let after = FolderScanner.size(of: item.path)
                outcome.freed += before - min(before, after)
                if before > 0, after >= before { outcome.skipped.append(item.title) }
            }
        }
        return outcome
    }

    static func moveToTrash(_ path: String) -> Bool {
        (try? FileManager.default.trashItem(at: URL(fileURLWithPath: path), resultingItemURL: nil)) != nil
    }

    /// False if any folder along the way is a link to somewhere else.
    static func isReallyInside(_ path: String, home: String) -> Bool {
        guard let realPath = realpath(path, nil), let realHome = realpath(home, nil) else { return false }
        defer { free(realPath); free(realHome) }
        return String(cString: realPath) == String(cString: realHome) + String(path.dropFirst(home.count))
    }
}
