import XCTest
@testable import IdlemarkCore

/// Uninstalling, leftovers, duplicates, projects, startup items and browser data.
/// These run against a throwaway home folder, never the real one.
final class CleanerTests: XCTestCase {
    private var home = ""
    private let day: TimeInterval = 86_400

    override func setUpWithError() throws {
        home = NSTemporaryDirectory() + "idlemark-" + UUID().uuidString
        try FileManager.default.createDirectory(atPath: home, withIntermediateDirectories: true)
        if let real = realpath(home, nil) {
            home = String(cString: real)
            free(real)
        }
    }

    override func tearDownWithError() throws { try FileManager.default.removeItem(atPath: home) }

    // MARK: - Helpers

    private func write(_ path: String, _ text: String = "x") throws { try write(path, data: Data(text.utf8)) }

    private func write(_ path: String, data: Data) throws {
        let full = home + "/" + path
        try FileManager.default.createDirectory(
            atPath: (full as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try data.write(to: URL(fileURLWithPath: full))
    }

    private func exists(_ path: String) -> Bool { FileManager.default.fileExists(atPath: home + "/" + path) }

    private func age(_ path: String, days: Double) throws {
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSinceNow: -days * day)], ofItemAtPath: home + "/" + path)
    }

    private func makePlist(_ path: String, _ values: [String: Any]) throws {
        try write(path, data: PropertyListSerialization.data(fromPropertyList: values, format: .xml, options: 0))
    }

    private func install(_ name: String, id: String, in folder: String = "Applications") throws {
        try makePlist("\(folder)/\(name).app/Contents/Info.plist", ["CFBundleIdentifier": id, "CFBundleName": name])
    }

    private var folders: [String] { [home + "/Applications"] }
    private func apps() -> [InstalledApp] { AppFinder.apps(in: folders, homebrew: [home + "/Caskroom"]) }
    private func app(_ name: String) throws -> InstalledApp { try XCTUnwrap(apps().first { $0.name == name }) }
    private func short(_ files: [LeftoverFile]) -> Set<String> {
        Set(files.map { String($0.path.dropFirst(home.count + 9)) })
    }

    // MARK: - Apps

    func testFindsApps() throws {
        try install("Paint", id: "com.acme.Paint")
        try install("Tool", id: "org.tools.Tool", in: "Applications/Utilities")
        try makePlist("Applications/Paint.app/Contents/PlugIns/Share.appex/Contents/Info.plist",
                      ["CFBundleIdentifier": "com.acme.Paint.Share"])
        try FileManager.default.createSymbolicLink(
            atPath: home + "/Applications/Linked.app", withDestinationPath: home + "/Applications/Paint.app")
        try FileManager.default.createDirectory(
            atPath: home + "/Caskroom/paint-app/1.0", withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(
            atPath: home + "/Caskroom/paint-app/1.0/Paint.app", withDestinationPath: home + "/Applications/Paint.app")

        XCTAssertEqual(Set(apps().map(\.name)), ["Paint", "Tool"])
        XCTAssertEqual(try app("Paint").innerIDs, ["com.acme.Paint.Share"])
        XCTAssertEqual(try app("Paint").homebrewName, "paint-app")
        XCTAssertNil(try app("Tool").homebrewName)
    }

    func testFilesOfAnApp() throws {
        try install("Paint", id: "com.acme.Paint")
        try install("Paint Beta", id: "com.acme.Paint.beta")
        try install("Sketchy", id: "com.acme.Sketchy")
        let mine = [
            "Application Support/com.acme.Paint/data", "Application Support/Paint/data", "Caches/com.acme.Paint/x",
            "Containers/com.acme.Paint/x", "Containers/com.acme.Paint.Share/x", "Preferences/com.acme.Paint.plist",
            "Preferences/ByHost/com.acme.Paint.0A1B.plist", "HTTPStorages/com.acme.Paint.binarycookies",
            "Saved Application State/com.acme.Paint.savedState/x", "LaunchAgents/com.acme.Paint.helper.plist",
            "Group Containers/ABCDE12345.com.acme.Paint/x", "Logs/Paint/x",
        ]
        let others = [
            "Application Support/com.acme.Paint.beta/x", "Preferences/com.acme.Paint.beta.plist",
            "Preferences/com.acme.Sketchy.plist", "Preferences/com.acme.PaintPro.plist", "Preferences/com.acme.plist",
            "Preferences/com.apple.Paint.plist", "Group Containers/ABCDE12345.com.acme/x", "Application Support/Painter/x",
            "Application Support/Paint Beta/x",
        ]
        for path in mine + others { try write("Library/" + path) }

        let files = LeftoverRules.files(of: try app("Paint"), apps: apps(), home: home)
        XCTAssertEqual(short(files), [
            "Application Support/com.acme.Paint", "Application Support/Paint", "Caches/com.acme.Paint",
            "Containers/com.acme.Paint", "Containers/com.acme.Paint.Share", "Preferences/com.acme.Paint.plist",
            "Preferences/ByHost/com.acme.Paint.0A1B.plist", "HTTPStorages/com.acme.Paint.binarycookies",
            "Saved Application State/com.acme.Paint.savedState", "LaunchAgents/com.acme.Paint.helper.plist",
            "Group Containers/ABCDE12345.com.acme.Paint", "Logs/Paint",
        ])
        // Another app from the same maker is installed, so a shared container starts unticked.
        XCTAssertEqual(files.filter { !$0.isSuggested }.map(\.place), [.groupContainers])
    }

    func testWhichFilesMayBeSomeonesWork() throws {
        try install("Database", id: "com.acme.Database")
        try write("Library/Application Support/Database/data")
        try write("Library/Containers/com.acme.Database/x")
        try write("Library/Caches/com.acme.Database/x")
        try write("Library/Preferences/com.acme.Database.plist")
        let files = LeftoverRules.files(of: try app("Database"), apps: apps(), home: home)
        XCTAssertEqual(short(files.filter { $0.place.holdsAppData }),
                       ["Application Support/Database", "Containers/com.acme.Database"])
    }

    func testAppsThatShareFilesKeepThem() throws {
        try install("Paint", id: "com.acme.Paint")
        try install("Paint copy", id: "com.acme.Paint", in: "Applications/Old")
        try install("Pages", id: "com.apple.Pages")
        try write("Library/Preferences/com.acme.Paint.plist")
        try write("Library/Containers/com.apple.Pages/x")
        try write("Library/Application Support/Pages/x")
        XCTAssertEqual(LeftoverRules.files(of: try app("Paint"), apps: apps(), home: home), [])
        XCTAssertEqual(LeftoverRules.files(of: try app("Pages"), apps: apps(), home: home), [])
    }

    func testVagueNamesAreNotMatched() throws {
        try install("Notes", id: "com.acme.Notes")
        try install("MobileSync", id: "com.acme.sync")
        try write("Library/Application Support/Notes/x")
        try write("Library/Application Support/MobileSync/Backup/x")
        XCTAssertEqual(LeftoverRules.files(of: try app("Notes"), apps: apps(), home: home), [])
        XCTAssertEqual(LeftoverRules.files(of: try app("MobileSync"), apps: apps(), home: home), [])
    }

    func testAFolderTwoAppsCouldOwnIsLeftOut() throws {
        try install("Paint", id: "com.acme.Paint")
        try makePlist("Applications/Paint Studio.app/Contents/Info.plist",
                      ["CFBundleIdentifier": "net.studio.app", "CFBundleName": "Paint"])
        try write("Library/Application Support/Paint/x")
        XCTAssertEqual(LeftoverRules.files(of: try app("Paint"), apps: apps(), home: home), [])
    }

    func testMakersWithOneFolder() throws {
        try install("Google Chrome", id: "com.google.Chrome")
        try write("Library/Application Support/Google/Chrome/x")
        try write("Library/Application Support/Google/DriveFS/x")
        let files = LeftoverRules.files(of: try app("Google Chrome"), apps: apps(), home: home)
        XCTAssertEqual(short(files), ["Application Support/Google/Chrome"])
    }

    func testUninstall() throws {
        try install("Paint", id: "com.acme.Paint")
        try write("Library/Preferences/com.acme.Paint.plist")
        try write("Library/Application Support/Paint/art")
        try write("Documents/precious")
        let paint = try app("Paint")
        let chosen: Set = [home + "/Library/Preferences/com.acme.Paint.plist", home + "/Documents", home + "/Library"]

        let outcome = Uninstaller.uninstall(paint, chosen: chosen, apps: apps(), home: home, folders: folders)
        XCTAssertTrue(outcome.isAppGone)
        XCTAssertFalse(exists("Applications/Paint.app"))
        XCTAssertFalse(exists("Library/Preferences/com.acme.Paint.plist"))
        XCTAssertTrue(exists("Library/Application Support/Paint/art"), "Unticked, so it stays")
        XCTAssertTrue(exists("Documents/precious"), "Never part of the app")
    }

    func testNothingElseGoesIfTheAppStays() throws {
        try install("Paint", id: "com.acme.Paint")
        try write("Library/Preferences/com.acme.Paint.plist")
        let list = apps()
        let paint = try app("Paint")
        let file = home + "/Library/Preferences/com.acme.Paint.plist"
        // Outside the allowed folders.
        XCTAssertFalse(Uninstaller.uninstall(paint, chosen: [file], apps: list, home: home, folders: ["/Applications"]).isAppGone)
        // Replaced by something else since the list was made.
        try install("Paint", id: "com.other.Paint")
        XCTAssertFalse(Uninstaller.uninstall(paint, chosen: [file], apps: list, home: home, folders: folders).isAppGone)
        XCTAssertTrue(exists("Applications/Paint.app"))
        XCTAssertTrue(exists("Library/Preferences/com.acme.Paint.plist"))
    }

    func testAppPathRules() {
        func may(_ path: String) -> Bool { AppFinder.mayTrash(path, folders: ["/Applications", "/Users/me/Applications"]) }
        XCTAssertTrue(may("/Applications/Paint.app"))
        XCTAssertTrue(may("/Applications/Acme Suite/Paint.app"))
        XCTAssertTrue(may("/Users/me/Applications/Paint.app"))
        for path in [
            "/Applications", "/Applications/", "/Applications/Folder", "/System/Applications/Mail.app",
            "/Applications/../System/Applications/Mail.app", "/Applications/A.app/Contents/B.app", "/Applications/A.app/B.app",
            "/Applications/a/b/C.app", "/Users/me/Paint.app", "/Applications/.app",
        ] {
            XCTAssertFalse(may(path), path)
        }
    }

    func testLibraryPathRules() {
        func may(_ path: String) -> Bool { LeftoverRules.mayTrash("/Users/me/Library/" + path, home: "/Users/me") }
        for path in [
            "Preferences/com.acme.a.plist", "Preferences/ByHost/com.acme.a.X.plist", "Containers/com.acme.a",
            "Application Support/Acme", "Application Support/Google/Chrome",
        ] {
            XCTAssertTrue(may(path), path)
        }
        for path in [
            "", "Preferences", "Preferences/", "Preferences/ByHost", "Containers/com.apple.mail", "Mail/V10", "Keychains/x",
            "Mobile Documents/x", "Application Support/MobileSync", "Application Support/AddressBook",
            "Application Support/Google", "Application Support/Acme/data", "Application Support/../Mail",
            "Group Containers/group.com.apple.notes", "Group Containers/243LU875E5.groups.com.apple.podcasts",
            "Caches/a/b/c", "Preferences/.GlobalPreferences.plist", "Photos/x", "Messages/chat.db",
        ] {
            XCTAssertFalse(may(path), path)
        }
        XCTAssertFalse(LeftoverRules.mayTrash("/Library/Preferences/com.acme.a.plist", home: "/Users/me"))
    }

    // MARK: - Leftovers

    func testLeftoversOfDeletedApps() throws {
        try install("Paint", id: "com.acme.Paint")
        try write("Library/Application Support/net.gone.Player/x")
        try write("Library/Preferences/net.gone.Player.plist")
        try write("Library/Caches/net.gone.Player.helper/x")
        try write("Library/Preferences/com.acme.OldTool.plist")
        for ignored in [
            "Preferences/com.acme.Paint.plist", "Preferences/com.acme.Paint.helper.plist", "Preferences/com.apple.dock.plist",
            "Application Support/Something/x", "Preferences/org.swift.swiftpm.plist", "Caches/pip/x",
            "Preferences/net.elsewhere.App.plist", "Containers/1B2C3D4E-0000/x", "Preferences/loginwindow.plist",
        ] {
            try write("Library/" + ignored)
        }
        let found = LeftoverRules.orphans(home: home, apps: apps(), isKnown: { $0 == "net.elsewhere.App" })
        XCTAssertEqual(Set(found.map(\.identifier)), ["net.gone.Player", "com.acme.OldTool"])
        let player = try XCTUnwrap(found.first { $0.identifier == "net.gone.Player" })
        XCTAssertEqual(player.files.count, 3)
        XCTAssertEqual(player.title, "Player")
        XCTAssertFalse(player.sharesMaker)
        XCTAssertTrue(try XCTUnwrap(found.first { $0.identifier == "com.acme.OldTool" }).sharesMaker)
    }

    func testOnlyOldLeftoversAreSuggested() {
        func leftover(_ place: LibraryPlace, days: Double, sharesMaker: Bool = false) -> Leftover {
            Leftover(identifier: "net.gone.Player", files: [LeftoverFile(path: "/x", place: place)],
                     lastChanged: Date(timeIntervalSinceNow: -days * day), sharesMaker: sharesMaker)
        }
        XCTAssertTrue(leftover(.caches, days: 200).isSuggested(now: Date()))
        XCTAssertFalse(leftover(.caches, days: 10).isSuggested(now: Date()))
        XCTAssertFalse(leftover(.caches, days: 200, sharesMaker: true).isSuggested(now: Date()))
        XCTAssertFalse(leftover(.containers, days: 200).isSuggested(now: Date()))
    }

    func testStartupItemWithAProgramIsNotALeftover() throws {
        try write("tools/agent")
        try makePlist("Library/LaunchAgents/net.kept.agent.plist",
                      ["Label": "net.kept.agent", "ProgramArguments": [home + "/tools/agent"]])
        try makePlist("Library/LaunchAgents/net.gone.agent.plist",
                      ["Label": "net.gone.agent", "ProgramArguments": [home + "/tools/missing"]])
        XCTAssertEqual(LeftoverRules.orphans(home: home, apps: []).map(\.identifier), ["net.gone.agent"])
    }

    func testClearingLooksAgain() throws {
        try write("Library/Preferences/net.gone.Player.plist")
        try write("Library/Preferences/net.back.App.plist")
        try write("Documents/precious")
        var leftovers = LeftoverRules.orphans(home: home, apps: [])
        XCTAssertEqual(leftovers.count, 2)
        leftovers.append(Leftover(identifier: "net.forged.App", files: [
            LeftoverFile(path: home + "/Documents", place: .applicationSupport),
        ]))
        // One of them has been installed again since.
        try install("App", id: "net.back.App")
        let outcome = Uninstaller.clear(leftovers, home: home, apps: apps())
        XCTAssertFalse(exists("Library/Preferences/net.gone.Player.plist"))
        XCTAssertTrue(exists("Library/Preferences/net.back.App.plist"))
        XCTAssertTrue(exists("Documents/precious"))
        XCTAssertEqual(outcome.skipped.count, 2)
    }

    func testLinksInTheLibraryAreLeftAlone() throws {
        try write("Documents/precious")
        try FileManager.default.createDirectory(atPath: home + "/Library/Caches", withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(
            atPath: home + "/Library/Caches/net.gone.Player", withDestinationPath: home + "/Documents")
        XCTAssertEqual(LeftoverRules.orphans(home: home, apps: []), [])
    }

    // MARK: - Duplicates

    private func bytes(_ seed: UInt8, _ count: Int = 100_000) -> Data {
        Data((0..<count).map { UInt8(truncatingIfNeeded: $0 &* 31 &+ Int(seed)) })
    }

    func testFindsIdenticalFiles() throws {
        try write("Documents/report.pdf", data: bytes(1))
        try write("Downloads/report (1).pdf", data: bytes(1))
        try write("Documents/other.pdf", data: bytes(2))
        // Same size, same first and last bytes, different middle.
        var middle = bytes(1)
        middle[50_000] ^= 1
        try write("Documents/nearly.pdf", data: middle)
        try FileManager.default.linkItem(atPath: home + "/Documents/report.pdf", toPath: home + "/Documents/hard link.pdf")
        try FileManager.default.createSymbolicLink(
            atPath: home + "/Documents/link.pdf", withDestinationPath: home + "/Documents/report.pdf")
        // Never searched: hidden folders, packages, repositories and package folders.
        for skipped in [".hidden/a", "Photos.photoslibrary/a", "site/node_modules/a", "repo/a"] {
            try write("Documents/" + skipped, data: bytes(1))
        }
        try write("Documents/repo/.git/HEAD")
        try write("Documents/small 1", "same")
        try write("Documents/small 2", "same")

        let found = DuplicateFinder.find(
            in: [home + "/Documents", home + "/Downloads", home + "/Missing"], minimumSize: 1000)
        let groups = try XCTUnwrap(found)
        XCTAssertEqual(groups.count, 1)
        XCTAssertEqual(groups[0].files.count, 2)
        XCTAssertEqual(groups[0].extra, 100_000)
        XCTAssertTrue(groups[0].files[1].path.hasSuffix("Downloads/report (1).pdf"), "The copy comes second")
    }

    func testDuplicateSearchCanBeCancelled() throws {
        try write("Documents/a", data: bytes(1))
        try write("Documents/b", data: bytes(1))
        XCTAssertNil(DuplicateFinder.find(in: [home + "/Documents"], minimumSize: 1, isCancelled: { true }))
    }

    func testOneCopyAlwaysStays() throws {
        for name in ["a", "b", "c"] { try write("Documents/" + name, data: bytes(1)) }
        let groups = try XCTUnwrap(DuplicateFinder.find(in: [home + "/Documents"], minimumSize: 1))
        let all = Set(groups.flatMap(\.files).map(\.path))
        XCTAssertEqual(all.count, 3)
        XCTAssertEqual(DuplicateRemover.remove(all, from: groups, home: home).skipped.count, 3)
        XCTAssertTrue(exists("Documents/a") && exists("Documents/b") && exists("Documents/c"))

        let extra = Set(groups[0].files.dropFirst().map(\.path))
        XCTAssertEqual(DuplicateRemover.remove(extra, from: groups, home: home).trashed, 200_000)
        XCTAssertEqual(["a", "b", "c"].filter { exists("Documents/" + $0) }.count, 1)
    }

    func testAChangedOrMissingOriginalSavesTheCopy() throws {
        try write("Documents/a", data: bytes(1))
        try write("Documents/b", data: bytes(1))
        let groups = try XCTUnwrap(DuplicateFinder.find(in: [home + "/Documents"], minimumSize: 1))
        let kept = groups[0].files[0].path, extra = groups[0].files[1].path

        try bytes(9).write(to: URL(fileURLWithPath: kept))
        XCTAssertEqual(DuplicateRemover.remove([extra], from: groups, home: home).trashed, 0)
        try FileManager.default.removeItem(atPath: kept)
        XCTAssertEqual(DuplicateRemover.remove([extra], from: groups, home: home).trashed, 0)
        // Now both names lead to one file, so there is no second copy.
        try FileManager.default.createSymbolicLink(atPath: kept, withDestinationPath: extra)
        XCTAssertEqual(DuplicateRemover.remove([extra], from: groups, home: home).trashed, 0)
        try FileManager.default.removeItem(atPath: kept)
        try FileManager.default.linkItem(atPath: extra, toPath: kept)
        XCTAssertEqual(DuplicateRemover.remove([extra], from: groups, home: home).trashed, 0)
        XCTAssertTrue(FileManager.default.fileExists(atPath: extra))
    }

    func testWhichCopyLooksLikeTheOriginal() {
        for name in ["Report copy", "Report copy 2", "Report (1)", "Report(3)", "Report 2"] {
            XCTAssertTrue(DuplicateGroup.looksLikeCopy("/a/\(name).pdf"), name)
        }
        for name in ["Report", "Photocopy", "2026", "Q2"] {
            XCTAssertFalse(DuplicateGroup.looksLikeCopy("/a/\(name).pdf"), name)
        }
    }

    // MARK: - Projects

    func testFindsBuildFolders() throws {
        try write("code/shop/.git/logs/HEAD")
        try write("code/shop/package.json")
        try write("code/shop/package-lock.json")
        try write("code/shop/node_modules/a/package.json")
        try write("code/shop/node_modules/a/node_modules/b/x")
        try write("code/shop/api/composer.json")
        try write("code/shop/api/composer.lock")
        try write("code/shop/api/vendor/autoload.php")
        // None of these are certain to be something a tool made.
        try write("code/plain/vendor/x")
        try write("code/plain/build/x")
        try write("code/plain/target/x")
        try write("code/plain/node_modules/x")
        try write("Library/thing/package.json")
        try write("Library/thing/node_modules/x")
        try write(".hidden/package.json")
        try write(".hidden/node_modules/x")

        let projects = try XCTUnwrap(ProjectScanner.find(home: home))
        XCTAssertEqual(projects.map(\.name), ["shop"])
        XCTAssertEqual(projects[0].folders.map { String($0.path.dropFirst(home.count)) },
                       ["/code/shop/api/vendor", "/code/shop/node_modules"])
        XCTAssertEqual(projects[0].restore, "composer install and npm install")
    }

    func testSuggestsOnlyQuietProjects() throws {
        try write("code/old/package.json")
        try write("code/old/yarn.lock")
        try write("code/old/node_modules/x")
        try age("code/old/package.json", days: 200)
        try age("code/old/yarn.lock", days: 200)
        let old = try XCTUnwrap(ProjectScanner.find(home: home)?.first)
        XCTAssertTrue(old.isSuggested(now: Date(), after: 90))
        XCTAssertFalse(old.isSuggested(now: Date(), after: 365))

        let server = ProcessSample(pid: 9, name: "node", path: "/bin/node", script: home + "/code/old/server.js")
        let used = try XCTUnwrap(ProjectScanner.find(home: home, processes: [server])?.first)
        XCTAssertEqual(used.usedBy, "node")
        XCTAssertFalse(used.isSuggested(now: Date(), after: 90))

        // Without a lock file, what comes back may differ.
        try FileManager.default.removeItem(atPath: home + "/code/old/yarn.lock")
        XCTAssertFalse(try XCTUnwrap(ProjectScanner.find(home: home)?.first).isSuggested(now: Date(), after: 90))
    }

    /// An index entry as git writes it: 62 bytes, the path, then zeros to a multiple of eight.
    private func index(_ paths: [String], version: UInt8 = 2) -> Data {
        var bytes = Array("DIRC".utf8) + [0, 0, 0, version, 0, 0, 0, UInt8(paths.count)]
        for path in paths {
            let entry = [UInt8](repeating: 1, count: 60) + [0, UInt8(path.utf8.count)] + Array(path.utf8)
            bytes += entry + [UInt8](repeating: 0, count: 8 - entry.count % 8)
        }
        return Data(bytes + [UInt8](repeating: 0, count: 20))
    }

    func testFoldersInGitAreLeftAlone() throws {
        try write("code/site/composer.json")
        try write("code/site/vendor/autoload.php")
        try write("code/site/.git/index", data: index(["composer.json", "resources/views/vendor/mail.php"]))
        XCTAssertEqual(ProjectScanner.find(home: home)?.count, 1)
        try write("code/site/.git/index", data: index(["composer.json", "vendor/autoload.php"]))
        XCTAssertEqual(ProjectScanner.find(home: home)?.count, 0)
        // An index in a form Idlemark doesn't read could hold anything.
        try write("code/site/.git/index", data: index(["composer.json"], version: 4))
        XCTAssertEqual(ProjectScanner.find(home: home)?.count, 0)
        try write("code/site/.git/index", "damaged")
        XCTAssertEqual(ProjectScanner.find(home: home)?.count, 0)
    }

    func testCleaningProjects() throws {
        try write("code/shop/package.json")
        try write("code/shop/node_modules/x")
        try write("code/shop/src/index.js")
        try write("code/busy/package.json")
        try write("code/busy/node_modules/x")
        var projects = try XCTUnwrap(ProjectScanner.find(home: home))
        projects.append(CodeProject(path: home + "/code/shop", folders: [
            BuildFolder(path: home + "/code/shop/src", restore: ""),
            BuildFolder(path: home + "/code/busy/node_modules", restore: ""),
        ]))
        let server = ProcessSample(pid: 9, name: "node", path: "/bin/node", script: home + "/code/busy/server.js")
        let outcome = ProjectCleaner.clean(projects, home: home, processes: [server])
        XCTAssertFalse(exists("code/shop/node_modules"))
        XCTAssertTrue(exists("code/shop/src/index.js"))
        XCTAssertTrue(exists("code/busy/node_modules/x"))
        XCTAssertEqual(outcome.skipped.count, 3)
    }

    // MARK: - Startup items

    func testReadsStartupItems() throws {
        try write("bin/tool")
        let agents = "Library/LaunchAgents/"
        try makePlist(agents + "a.plist", ["Label": "net.a", "Program": home + "/bin/tool", "RunAtLoad": true])
        try makePlist(agents + "b.plist", [
            "Label": "net.b", "ProgramArguments": ["/bin/sh", home + "/bin/job.sh"], "StartInterval": 3600,
        ])
        try makePlist(agents + "c.plist", ["Label": "net.c", "ProgramArguments": [home + "/gone"], "KeepAlive": true])
        try makePlist(agents + "d.plist", ["Label": "com.apple.d", "Program": "/bin/sh"])
        try write(agents + "broken.plist", "not a property list")
        try makePlist("System/LaunchDaemons/e.plist", [
            "Label": "com.acme.e", "Program": "/Applications/Acme.app/Contents/Resources/helper",
        ])
        let items = StartupItems.all(home: home, library: home + "/System")
        XCTAssertEqual(items.map(\.label), ["net.a", "net.b", "net.c", "com.acme.e"])
        XCTAssertEqual(items.map(\.timing), [.atLogin, .every(3600), .alwaysRunning, .onDemand])
        XCTAssertEqual(items.map(\.title), ["tool", "job.sh", "gone", "Acme"])
        XCTAssertEqual(items.prefix(3).map(\.isProgramMissing), [false, false, true])
        XCTAssertEqual(items[3].scope, .system)
        XCTAssertEqual(items[3].appPath, "/Applications/Acme.app")
    }

    func testReadsLaunchctl() {
        let disabled = """
        \tdisabled services = {
        \t\t"net.off" => disabled
        \t\t"net.on" => enabled
        \t\t"net.old-off" => true
        \t\t"net.old-on" => false
        \t}
        """
        XCTAssertEqual(StartupItems.parseSwitches(disabled),
                       ["net.off": false, "net.on": true, "net.old-off": false, "net.old-on": true])
        XCTAssertEqual(StartupItems.parseRunning("PID\tStatus\tLabel\n512\t0\tnet.busy\n-\t0\tnet.quiet\n"), ["net.busy"])
    }

    func testLaunchctlCommands() {
        let item = StartupItem(plist: "/Users/me/Library/LaunchAgents/a.plist", label: "net.a")
        XCTAssertEqual(StartupItems.commands(for: item, on: false, user: 501),
                       [["disable", "gui/501/net.a"], ["bootout", "gui/501/net.a"]])
        XCTAssertEqual(StartupItems.commands(for: item, on: true, user: 501),
                       [["enable", "gui/501/net.a"], ["bootstrap", "gui/501", item.plist]])
        for (label, scope) in [("net.a", StartupItem.Scope.system), ("../system/net.a", .user), ("-w", .user)] {
            let refused = StartupItem(plist: "/x.plist", label: label, scope: scope)
            XCTAssertEqual(StartupItems.commands(for: refused, on: false, user: 501), [], label)
        }
    }

    func testRemovingStartupItems() throws {
        try makePlist("Library/LaunchAgents/net.a.plist", ["Label": "net.a", "Program": "/gone"])
        let item = try XCTUnwrap(StartupItems.all(home: home, library: home + "/none").first)
        var forged = item
        forged.plist = home + "/Library/LaunchAgents/../Preferences/x.plist"
        XCTAssertFalse(StartupItems.remove(forged, home: home))
        forged = item
        forged.scope = .everyone
        XCTAssertFalse(StartupItems.remove(forged, home: home))
        XCTAssertTrue(StartupItems.remove(item, home: home))
        XCTAssertFalse(exists("Library/LaunchAgents/net.a.plist"))
    }

    // MARK: - Browsers and Docker

    private let chrome = "Library/Application Support/Google/Chrome/"

    func testBrowsingData() throws {
        for file in ["History", "Cookies", "Bookmarks", "Login Data"] { try write(chrome + "Default/" + file) }
        try write(chrome + "Profile 1/Network/Cookies")
        try write(chrome + "System Profile/Cookies")
        try write(chrome + "Local State", #"{"profile":{"info_cache":{"Default":{"name":"Me"},"Profile 1":{"name":"Work"}}}}"#)
        try write("Library/Application Support/Firefox/Profiles/ab.default/places.sqlite")
        try write("Library/Application Support/Firefox/Profiles/ab.default/cookies.sqlite")
        try write("Library/Caches/BraveSoftware/x")

        let brave = RunningApp(pid: 1, name: "Brave Browser", bundleID: "com.brave.Browser")
        let items = CleanupRules.candidates(home: home, apps: [brave])
        let data = items.filter { $0.category == .browsingData }
        XCTAssertEqual(Set(data.map(\.title)),
                       ["Chrome history (Me)", "Chrome cookies (Me)", "Chrome cookies (Work)", "Firefox cookies"])
        XCTAssertFalse(data.contains(where: \.isSuggested))
        let cache = try XCTUnwrap(items.first { $0.title == "BraveSoftware" })
        XCTAssertEqual(cache.category, .browsers)
        XCTAssertEqual(cache.usedBy, "Brave Browser")
    }

    func testClearingBrowsingData() throws {
        for file in ["History", "History-journal", "Visited Links", "Cookies", "Bookmarks", "Login Data"] {
            try write(chrome + "Default/" + file)
        }
        let items = CleanupRules.candidates(home: home, apps: [])
        let history = items.filter { $0.title == "Chrome history" }
        XCTAssertEqual(history.count, 1)

        let open = RunningApp(pid: 1, name: "Google Chrome", bundleID: "com.google.Chrome")
        XCTAssertEqual(Cleaner.clean(history, home: home, apps: [open]).skipped, ["Chrome history"])
        XCTAssertTrue(exists(chrome + "Default/History"))

        XCTAssertEqual(Cleaner.clean(history, home: home, apps: []).skipped, [])
        for gone in ["History", "History-journal", "Visited Links"] { XCTAssertFalse(exists(chrome + "Default/" + gone), gone) }
        for kept in ["Cookies", "Bookmarks", "Login Data"] { XCTAssertTrue(exists(chrome + "Default/" + kept), kept) }
    }

    func testBrowserPathRules() {
        func may(_ path: String) -> Bool {
            Browsers.mayDelete("/Users/me/Library/Application Support/" + path, home: "/Users/me")
        }
        XCTAssertTrue(may("Google/Chrome/Default/History"))
        XCTAssertTrue(may("Google/Chrome/Profile 2/Network/Cookies"))
        XCTAssertTrue(may("Firefox/Profiles/ab.default/cookies.sqlite"))
        for path in [
            "Google/Chrome/Default", "Google/Chrome/Default/Bookmarks", "Google/Chrome/Default/Login Data",
            "Google/Chrome/Default/../Default/History", "Google/Chrome/History", "Firefox/Profiles/ab/places.sqlite",
            "Firefox/Profiles/ab/logins.json", "Firefox/Profiles/../cookies.sqlite", "Slack/Cookies",
        ] {
            XCTAssertFalse(may(path), path)
        }
    }

    func testDockerIsNeverTouched() throws {
        let disk = "Library/Containers/com.docker.docker/Data/vms/0/data/Docker.raw"
        try write(disk)
        let item = try XCTUnwrap(CleanupRules.candidates(home: home, apps: []).first)
        XCTAssertEqual(item.command, "docker system prune")
        XCTAssertFalse(item.isSelectable)
        XCTAssertEqual(Cleaner.clean([item], home: home, apps: []).skipped, [item.title])
        XCTAssertTrue(exists(disk))
    }
}
