import XCTest
@testable import IdlemarkCore

/// These run against a throwaway home folder, never the real one.
final class StorageTests: XCTestCase {
    private var home = ""

    override func setUpWithError() throws {
        home = NSTemporaryDirectory() + "idlemark-" + UUID().uuidString
        // The temporary folder is reached through a link, so use its real path.
        try FileManager.default.createDirectory(atPath: home, withIntermediateDirectories: true)
        if let real = realpath(home, nil) {
            home = String(cString: real)
            free(real)
        }
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(atPath: home)
    }

    private func write(_ path: String, kilobytes: Int = 64) throws {
        let full = home + "/" + path
        try FileManager.default.createDirectory(
            atPath: (full as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try Data(repeating: 7, count: kilobytes * 1024).write(to: URL(fileURLWithPath: full))
    }

    private func exists(_ path: String) -> Bool { FileManager.default.fileExists(atPath: home + "/" + path) }

    func testScanAddsUpAndIgnoresLinks() throws {
        try write("a/one", kilobytes: 6 * 1024)
        try write("a/b/two", kilobytes: 25 * 1024)
        try write("c/small")
        try FileManager.default.createSymbolicLink(atPath: home + "/link", withDestinationPath: home + "/a")
        try FileManager.default.linkItem(atPath: home + "/a/one", toPath: home + "/a/same")

        let result = try XCTUnwrap(FolderScanner.scan(home))
        XCTAssertEqual(result.root.children.map(\.name), ["a"])
        let megabytes = Double(result.root.size) / 1_048_576
        XCTAssertEqual(megabytes, 31, accuracy: 1)

        let nested = try XCTUnwrap(result.root.children[0].children.first { $0.name == "b" })
        nested.detach()
        XCTAssertEqual(Double(result.root.size) / 1_048_576, 6, accuracy: 1)
    }

    func testScanOfMissingFolder() {
        XCTAssertNil(FolderScanner.scan(home + "/missing"))
    }

    func testCandidates() throws {
        try write("Library/Caches/Firefox/x")
        try write("Library/Caches/Homebrew/x")
        try write("Library/Caches/com.apple.Safari/x")
        try write("Library/Caches/ms-playwright/x")
        try write("Library/Caches/JetBrains/PyCharm/LocalHistory/x")
        try write("Library/Caches/Google/Chrome/x")
        try write("Library/Caches/Google/AndroidStudio2026.1/LocalHistory/x")
        try write(".npm/_cacache/x")
        try write("Downloads/Tool.dmg")
        try write("Downloads/photo.jpg")

        let firefox = RunningApp(pid: 1, name: "Firefox", bundleID: "org.mozilla.firefox")
        let items = CleanupRules.candidates(home: home, apps: [firefox])
        let byTitle = Dictionary(uniqueKeysWithValues: items.map { ($0.title, $0) })
        XCTAssertEqual(Set(byTitle.keys), [
            "Firefox", "Homebrew downloads", "Playwright browsers", "Google Chrome", "npm downloads", "Tool.dmg",
        ])
        XCTAssertEqual(byTitle["Firefox"]?.usedBy, "Firefox")
        XCTAssertNil(byTitle["Google Chrome"]?.usedBy)
        XCTAssertEqual(byTitle["Playwright browsers"]?.isSuggested, false)
        XCTAssertEqual(byTitle["Tool.dmg"]?.isSuggested, false)
        for item in items where item.method == .deleteContents {
            XCTAssertTrue(CleanupRules.mayDeleteContents(of: item.path, home: home), item.path)
        }
    }

    func testCleaningKeepsTheFolderAndSkipsOpenApps() throws {
        try write("Library/Caches/Slack/x", kilobytes: 2048)
        try write("Library/Caches/Firefox/x")
        let items = CleanupRules.candidates(home: home, apps: [])
        let firefox = RunningApp(pid: 1, name: "Firefox", bundleID: "org.mozilla.firefox")

        let outcome = Cleaner.clean(items, home: home, apps: [firefox])
        XCTAssertTrue(exists("Library/Caches/Slack"))
        XCTAssertFalse(exists("Library/Caches/Slack/x"))
        XCTAssertTrue(exists("Library/Caches/Firefox/x"))
        XCTAssertEqual(outcome.skipped, ["Firefox"])
        XCTAssertGreaterThanOrEqual(outcome.freed, 2 << 20)
    }

    func testSelfManagedCacheIsNeverTouched() throws {
        try write(".cache/uv/wheel")
        let item = try XCTUnwrap(CleanupRules.candidates(home: home, apps: []).first)
        XCTAssertEqual(item.command, "uv cache clean")
        XCTAssertFalse(item.isSelectable)
        XCTAssertFalse(CleanupRules.mayDeleteContents(of: item.path, home: home))
        XCTAssertEqual(Cleaner.clean([item], home: home, apps: []).skipped, [item.title])
        XCTAssertTrue(exists(".cache/uv/wheel"))
    }

    func testCacheAProgramRunsFromIsInUse() throws {
        try write(".cache/some-runtime/bin/tool")
        try write(".cache/other/x")
        let tool = ProcessSample(pid: 5, name: "tool", path: home + "/.cache/some-runtime/bin/tool")
        let items = CleanupRules.candidates(home: home, apps: [], processes: [tool])
        XCTAssertEqual(items.first { $0.title == "some-runtime" }?.usedBy, "tool")
        XCTAssertNil(items.first { $0.title == "other" }?.usedBy)

        _ = Cleaner.clean(CleanupRules.candidates(home: home, apps: []), home: home, apps: [], processes: [tool])
        XCTAssertTrue(exists(".cache/some-runtime/bin/tool"))
        XCTAssertFalse(exists(".cache/other/x"))
    }

    func testUpdateFilesAreNamedAfterTheirApp() throws {
        try write("Library/Caches/com.acme.tool.ShipIt/x")
        try write("Library/Caches/acme-updater/x")
        let items = CleanupRules.candidates(home: home, apps: [])
        XCTAssertEqual(Set(items.map(\.title)), ["com.acme.tool update files", "acme update files"])
        XCTAssertEqual(items.compactMap(\.bundleID), ["com.acme.tool"])
    }

    func testCleaningNeverFollowsLinks() throws {
        try write("Documents/precious")
        try write("Library/Caches/Tool/x")
        try FileManager.default.createSymbolicLink(
            atPath: home + "/Library/Caches/Tool/link", withDestinationPath: home + "/Documents")
        try FileManager.default.createSymbolicLink(
            atPath: home + "/Library/Caches/Linked", withDestinationPath: home + "/Documents")

        _ = Cleaner.clean(CleanupRules.candidates(home: home, apps: []), home: home, apps: [])
        XCTAssertFalse(exists("Library/Caches/Tool/x"))
        XCTAssertTrue(exists("Documents/precious"))
    }

    func testForgedItemIsRefused() throws {
        try write("Documents/precious")
        let forged = CleanupItem(
            path: home + "/Documents", title: "Documents", detail: "", category: .apps,
            method: .deleteContents, isSuggested: true, usedBy: nil)
        XCTAssertEqual(Cleaner.clean([forged], home: home, apps: []).skipped, ["Documents"])
        XCTAssertTrue(exists("Documents/precious"))
    }

    func testCacheOwners() {
        func owner(_ folder: String, _ name: String, _ bundle: String) -> String? {
            CleanupRules.user(ofCache: folder, apps: [RunningApp(pid: 1, name: name, bundleID: bundle)])
        }
        XCTAssertNotNil(owner("Firefox", "Firefox Developer Edition", "org.mozilla.firefoxdeveloperedition"))
        XCTAssertNotNil(owner("Mozilla", "Firefox", "org.mozilla.firefox"))
        XCTAssertNotNil(owner("com.tinyspeck.slackmacgap.ShipIt", "Slack", "com.tinyspeck.slackmacgap"))
        XCTAssertNil(owner("Homebrew", "Slack", "com.tinyspeck.slackmacgap"))
    }

    func testDeletionRules() {
        func may(_ path: String) -> Bool { CleanupRules.mayDeleteContents(of: path, home: "/Users/me") }
        XCTAssertTrue(may("/Users/me/Library/Caches/Slack"))
        XCTAssertTrue(may("/Users/me/Library/Caches/Google/Chrome"))
        XCTAssertTrue(may("/Users/me/.npm/_cacache"))
        for path in [
            "/Users/me", "/Users/me/", "/Users/me/Documents", "/Users/me/Library", "/Users/me/Library/Caches",
            "/Users/me/Library/Caches/", "/Users/me/Library/Caches/Google", "/Users/me/Library/Caches/com.apple.X",
            "/Users/me/Library/Caches/../Mail", "/Users/me/.cache", "/Users/me/.npm", "/Users/other/Library/Caches/X",
            "/Library/Caches/X", "/",
        ] {
            XCTAssertFalse(may(path), path)
        }
    }

    func testTrashRules() {
        func may(_ path: String) -> Bool { CleanupRules.mayTrash(path, home: "/Users/me") }
        XCTAssertTrue(may("/Users/me/Downloads/big.zip"))
        XCTAssertTrue(may("/Users/me/Documents/old/project"))
        for path in [
            "/Users/me", "/Users/me/Documents", "/Users/me/Library/Application Support/X", "/Users/me/.ssh/key",
            "/Applications/X.app", "/Users/me/Documents/../Library", "/Users/me/code/app/.git/objects/pack/a.pack",
            "/Users/me/Pictures/Photos Library.photoslibrary/originals/1/a.mov",
        ] {
            XCTAssertFalse(may(path), path)
        }
    }
}
