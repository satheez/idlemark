import Foundation

/// The browsers Idlemark knows, and which of their files hold caches, history and cookies.
public enum Browsers {
    struct Browser {
        var name: String
        var bundleID: String
        /// Where its profiles are, inside `~/Library/Application Support`.
        var data: String
        /// Its folder inside `~/Library/Caches`.
        var cache: String
        var engine: Engine
    }

    enum Engine { case chromium, firefox }

    /// What can be cleared besides caches.
    enum Kind: CaseIterable {
        case history, cookies
    }

    static let all: [Browser] = [
        Browser(name: "Chrome", bundleID: "com.google.Chrome", data: "Google/Chrome", cache: "Google/Chrome",
                engine: .chromium),
        Browser(name: "Edge", bundleID: "com.microsoft.edgemac", data: "Microsoft Edge", cache: "Microsoft Edge",
                engine: .chromium),
        Browser(name: "Brave", bundleID: "com.brave.Browser", data: "BraveSoftware/Brave-Browser",
                cache: "BraveSoftware", engine: .chromium),
        Browser(name: "Vivaldi", bundleID: "com.vivaldi.Vivaldi", data: "Vivaldi", cache: "Vivaldi", engine: .chromium),
        Browser(name: "Arc", bundleID: "company.thebrowser.Browser", data: "Arc/User Data", cache: "Arc",
                engine: .chromium),
        Browser(name: "Chromium", bundleID: "org.chromium.Chromium", data: "Chromium", cache: "Chromium",
                engine: .chromium),
        Browser(name: "Firefox", bundleID: "org.mozilla.firefox", data: "Firefox/Profiles", cache: "Firefox",
                engine: .firefox),
    ]

    /// The browser a folder in `~/Library/Caches` belongs to.
    static func owner(ofCache name: String, vendor: String?) -> Browser? {
        let folder = (vendor.map { $0 + "/" } ?? "") + name
        return all.first { $0.cache == folder || $0.bundleID == name }
    }

    /// The main file of each kind, inside a profile. Firefox keeps history and bookmarks in one file, so its
    /// history is never offered.
    static func files(_ kind: Kind, _ engine: Engine) -> [String] {
        switch (engine, kind) {
        case (.chromium, .history): ["History"]
        case (.chromium, .cookies): ["Cookies", "Network/Cookies"]
        case (.firefox, .history): []
        case (.firefox, .cookies): ["cookies.sqlite"]
        }
    }

    /// Files that go with a main file: its journals, and for history the lists made from it.
    static func companions(of path: String) -> [String] {
        let folder = (path as NSString).deletingLastPathComponent
        var paths = [path] + ["-journal", "-wal", "-shm"].map { path + $0 }
        if (path as NSString).lastPathComponent == "History" {
            paths += ["Visited Links", "Top Sites", "Top Sites-journal"].map { folder + "/" + $0 }
        }
        return paths
    }

    static func isProfile(_ name: String, _ engine: Engine) -> Bool {
        guard !name.hasPrefix(".") else { return false }
        return engine == .firefox || name == "Default" || name.hasPrefix("Profile ")
    }

    /// History and cookies of every profile. Never ticked to begin with.
    static func browsingData(home: String, apps: [RunningApp]) -> [CleanupItem] {
        var items: [CleanupItem] = []
        for browser in all {
            let root = home + "/Library/Application Support/" + browser.data
            let profiles = CleanupRules.folders(in: root).filter { isProfile($0, browser.engine) }
            let names = profiles.count > 1 ? profileNames(root: root, engine: browser.engine) : [:]
            let isOpen = apps.contains { $0.bundleID?.lowercased() == browser.bundleID.lowercased() }
            for profile in profiles {
                for kind in Kind.allCases {
                    for file in files(kind, browser.engine) {
                        let path = "\(root)/\(profile)/\(file)"
                        guard CleanupRules.isPlainFile(path) else { continue }
                        let which = profiles.count > 1 ? " (\(names[profile] ?? profile))" : ""
                        items.append(CleanupItem(
                            path: path,
                            title: browser.name + (kind == .history ? " history" : " cookies") + which,
                            detail: kind == .history
                                ? "Pages you visited. If the browser syncs, they may come back."
                                : "Signs you out of websites.",
                            category: .browsingData, method: .deleteFiles, isSuggested: false,
                            usedBy: isOpen ? browser.name : nil, bundleID: browser.bundleID))
                    }
                }
            }
        }
        return items
    }

    /// "Profile 1" is called something friendlier in the browser itself.
    private static func profileNames(root: String, engine: Engine) -> [String: String] {
        guard engine == .chromium, let data = FileManager.default.contents(atPath: root + "/Local State"),
              let state = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let profile = state["profile"] as? [String: Any],
              let cache = profile["info_cache"] as? [String: [String: Any]] else { return [:] }
        return cache.compactMapValues { $0["name"] as? String }.filter { !$0.value.isEmpty }
    }

    /// The last check before a history or cookie file is deleted, made on the path alone.
    static func mayDelete(_ path: String, home: String) -> Bool {
        for browser in all {
            let root = home + "/Library/Application Support/" + browser.data + "/"
            guard path.hasPrefix(root) else { continue }
            let parts = path.dropFirst(root.count).split(separator: "/", omittingEmptySubsequences: false)
            guard parts.count >= 2, isProfile(String(parts[0]), browser.engine), parts[0] != ".." else { return false }
            let file = parts.dropFirst().joined(separator: "/")
            return Kind.allCases.contains { files($0, browser.engine).contains(file) }
        }
        return false
    }
}
