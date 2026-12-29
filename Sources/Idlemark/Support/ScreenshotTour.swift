import AppKit
import IdlemarkCore
import SwiftUI

/// `IDLEMARK_SCREENSHOTS=<folder>`: fills Idlemark with made-up sample data, shows each screen in turn, saves a PNG
/// of each with `screencapture`, then quits. The GitHub build runs this to make the README pictures, so no real
/// apps or files ever appear in them.
@MainActor
enum ScreenshotTour {
    static var folder: URL? {
        guard let path = ProcessInfo.processInfo.environment["IDLEMARK_SCREENSHOTS"], !path.isEmpty else { return nil }
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    private static var log = ""
    private static let windowSize = NSSize(width: 880, height: 780)

    static func run(into folder: URL) async {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        note("Screenshots into \(folder.path)", folder)
        let monitor = Monitor.shared
        DemoData.load()
        MenuBarStats.shared.showDemo()

        guard let window = await mainWindow() else {
            note("The main window never appeared", folder)
            NSApp.terminate(nil)
            return
        }
        window.setContentSize(windowSize)
        window.center()
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)

        // Memory, dark.
        NSApp.appearance = NSAppearance(named: .darkAqua)
        monitor.section = .memory
        monitor.filter = .all
        await capture(window, as: "memory-dark.png", in: folder)

        // Free Up Memory, over the window.
        monitor.showsFreeUp = true
        try? await Task.sleep(for: .seconds(1))
        await captureArea(of: window, as: "free-up-dark.png", in: folder)
        monitor.showsFreeUp = false
        try? await Task.sleep(for: .seconds(1))

        // The idle list, light.
        NSApp.appearance = NSAppearance(named: .aqua)
        monitor.filter = .idle
        await capture(window, as: "idle-light.png", in: folder)

        // Storage: Clean Up, light, then Folders and Large Files, dark.
        monitor.filter = .all
        monitor.section = .storage
        StorageModel.shared.page = .cleanUp
        await capture(window, as: "storage-cleanup-light.png", in: folder)
        NSApp.appearance = NSAppearance(named: .darkAqua)
        StorageModel.shared.page = .folders
        await capture(window, as: "storage-folders-dark.png", in: folder)
        StorageModel.shared.page = .files
        await capture(window, as: "storage-files-dark.png", in: folder)
        StorageModel.shared.page = .projects
        await capture(window, as: "storage-projects-dark.png", in: folder)
        NSApp.appearance = NSAppearance(named: .aqua)
        StorageModel.shared.page = .duplicates
        await capture(window, as: "storage-duplicates-light.png", in: folder)

        // Apps: installed, light, with the uninstall sheet over it, then leftovers and startup items, dark.
        monitor.section = .apps
        AppsModel.shared.page = .installed
        await capture(window, as: "apps-light.png", in: folder)
        DemoData.showUninstall()
        try? await Task.sleep(for: .seconds(1))
        await captureArea(of: window, as: "uninstall-light.png", in: folder)
        AppsModel.shared.target = nil
        try? await Task.sleep(for: .seconds(1))
        NSApp.appearance = NSAppearance(named: .darkAqua)
        AppsModel.shared.page = .startup
        await capture(window, as: "startup-dark.png", in: folder)
        AppsModel.shared.page = .leftovers
        await capture(window, as: "leftovers-dark.png", in: folder)
        window.orderOut(nil)

        // The menu bar panel.
        let panel = menuPanel()
        panel.center()
        panel.orderFrontRegardless()
        await capture(panel, as: "menu-bar-dark.png", in: folder)
        panel.orderOut(nil)

        // The menu bar items, as they sit in the menu bar.
        let strip = stripPanel()
        strip.center()
        strip.orderFrontRegardless()
        await capture(strip, as: "menu-bar-items-dark.png", in: folder)
        strip.orderOut(nil)

        // Settings: Menu Bar, dark, then General, light.
        let hosting = NSHostingController(rootView: SettingsView())
        hosting.sceneBridgingOptions = [.all]
        let settings = NSWindow(contentViewController: hosting)
        settings.styleMask = [.titled, .closable, .fullSizeContentView]
        settings.title = "Settings"
        settings.center()
        settings.makeKeyAndOrderFront(nil)
        SettingsState.shared.page = .menuBar
        await capture(settings, as: "settings-menu-bar-dark.png", in: folder)
        NSApp.appearance = NSAppearance(named: .aqua)
        SettingsState.shared.page = .general
        await capture(settings, as: "settings-light.png", in: folder)
        settings.orderOut(nil)

        note("Done", folder)
        NSApp.terminate(nil)
    }

    private static func mainWindow() async -> NSWindow? {
        for _ in 0..<40 {
            if let window = NSApp.windows.first(where: { $0.identifier?.rawValue.hasPrefix("main") ?? false }) {
                return window
            }
            try? await Task.sleep(for: .milliseconds(250))
        }
        return nil
    }

    /// The menu bar panel as it drops down: rounded, on the menu material.
    private static func menuPanel() -> NSPanel {
        let content = NSHostingView(rootView: MenuPanel())
        content.frame.size = content.fittingSize
        let effect = NSVisualEffectView(frame: content.frame)
        effect.material = .menu
        effect.state = .active
        effect.wantsLayer = true
        effect.layer?.cornerRadius = 12
        effect.layer?.masksToBounds = true
        effect.addSubview(content)
        let panel = NSPanel(
            contentRect: content.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.contentView = effect
        return panel
    }

    /// The menu bar figures on a strip of menu bar material.
    private static func stripPanel() -> NSPanel {
        let layout = MenuBarStats.shared.layout
        let content = NSHostingView(rootView: HStack(spacing: 16) {
            ForEach(layout.enabled) { StatItemView(stat: $0, textSize: layout.textSize) }
            Text("Tue 11:40").font(.system(size: 13))
        }
        .padding(.horizontal, 14)
        .frame(height: 30))
        content.frame.size = content.fittingSize
        let effect = NSVisualEffectView(frame: content.frame)
        effect.material = .menu
        effect.state = .active
        effect.wantsLayer = true
        effect.layer?.cornerRadius = 8
        effect.layer?.masksToBounds = true
        effect.addSubview(content)
        let panel = NSPanel(
            contentRect: content.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.contentView = effect
        return panel
    }

    /// Saves one window, with its shadow, as a PNG.
    private static func capture(_ window: NSWindow, as name: String, in folder: URL) async {
        // Let animations finish.
        try? await Task.sleep(for: .milliseconds(1800))
        window.displayIfNeeded()
        await screencapture(["-x", "-l\(window.windowNumber)"], name, folder)
    }

    /// Saves the part of the screen a window covers, so a sheet in front of it is included.
    private static func captureArea(of window: NSWindow, as name: String, in folder: URL) async {
        try? await Task.sleep(for: .milliseconds(1800))
        let screenHeight = NSScreen.screens.first?.frame.height ?? 0
        let frame = window.frame
        let area = "\(Int(frame.minX)),\(Int(screenHeight - frame.maxY)),\(Int(frame.width)),\(Int(frame.height))"
        await screencapture(["-x", "-R\(area)"], name, folder)
    }

    private static func screencapture(_ arguments: [String], _ name: String, _ folder: URL) async {
        let file = folder.appendingPathComponent(name)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = arguments + [file.path]
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            process.terminationHandler = { _ in done.resume() }
            do {
                try process.run()
            } catch {
                process.terminationHandler = nil
                done.resume()
            }
        }
        let saved = FileManager.default.fileExists(atPath: file.path)
        note(saved ? "Saved \(name)" : "Could not save \(name)", folder)
    }

    private static func note(_ line: String, _ folder: URL) {
        log += line + "\n"
        try? log.write(to: folder.appendingPathComponent("screenshots.log"), atomically: true, encoding: .utf8)
    }
}

/// Made-up apps, processes, caches and files. The apps are ones every Mac has, so their icons show.
@MainActor
private enum DemoData {
    private static let megabyte: UInt64 = 1 << 20
    private static let gigabyte: UInt64 = 1 << 30
    private static var nextPID: Int32 = 41_200

    static func load() {
        loadMemory()
        loadStorage()
        loadFinders()
        loadApps()
    }

    // MARK: - Memory

    private static func loadMemory() {
        var groups: [ProcessGroup] = []
        var statuses: [String: ActivityStatus] = [:]

        func add(_ group: ProcessGroup, _ status: ActivityStatus?) {
            groups.append(group)
            statuses[group.id] = status
        }

        add(app("Safari", "/Applications/Safari.app", megabytes: 2460, cpu: 18.4, helpers: 13,
                helperName: "Safari Web Content"), .inUse)
        add(app("Photos", "/System/Applications/Photos.app", megabytes: 1340, cpu: 0.2, helpers: 4,
                helperName: "photoanalysisd"), .idle(2 * 3600 + 10 * 60))
        add(leftover("node · vite", script: "/Users/you/code/shop/node_modules/vite/bin/vite.js", copies: 4,
                     megabytesEach: 280), .quiet(14 * 60))
        add(terminal(), .working)
        add(system("WindowServer", "/System/Library/PrivateFrameworks/SkyLight.framework/Resources/WindowServer",
                   megabytes: 610, cpu: 9.8), nil)
        add(app("Music", "/System/Applications/Music.app", megabytes: 615, cpu: 0.1, helpers: 2,
                helperName: "Music Helper"), .idle(48 * 60))
        add(app("Mail", "/System/Applications/Mail.app", megabytes: 540, cpu: 3.1, helpers: 3,
                helperName: "com.apple.MailServiceAgent"), .working)
        add(background("postgres", "/opt/homebrew/opt/postgresql@17/bin/postgres", megabytes: 330, cpu: 0.6, helpers: 6),
            .working)
        add(app("Freeform", "/System/Applications/Freeform.app", megabytes: 310, cpu: 0, helpers: 1,
                helperName: "Freeform Helper"), .idle(65 * 60))
        add(app("Notes", "/System/Applications/Notes.app", megabytes: 262, cpu: 0.1, helpers: 1,
                helperName: "Notes Helper"), .quiet(12 * 60))
        add(system("Spotlight", "/System/Library/Frameworks/CoreServices.framework/mds_stores", megabytes: 240, cpu: 1.2),
            nil)
        add(app("Preview", "/System/Applications/Preview.app", megabytes: 184, cpu: 0, helpers: 0, helperName: ""),
            .quiet(3 * 60))
        add(background("python3 · http.server", "/opt/homebrew/bin/python3", megabytes: 118, cpu: 0, helpers: 0),
            .idle(3 * 3600 + 20 * 60))
        add(app("Calendar", "/System/Applications/Calendar.app", megabytes: 96, cpu: 0, helpers: 1,
                helperName: "CalendarAgent"), .quiet(30 * 60))

        let memory = MemoryStats(
            total: 16 * gigabyte, apps: 6_420 * megabyte, wired: 2_380 * megabyte, compressed: 2_610 * megabyte,
            cached: 2_240 * megabyte, swapUsed: 1_180 * megabyte, pressure: .warning)
        var history: [(MemoryStats, Double)] = []
        for step in 0..<History.length {
            let t = Double(step)
            var stats = memory
            let wave = sin(t / 7) * 0.025 + sin(t / 2.3) * 0.008
            stats.apps = UInt64(Double(memory.apps) * (1 + wave))
            stats.swapUsed = UInt64(Double(memory.swapUsed) * (0.88 + t / Double(History.length) * 0.12))
            history.append((stats, 0.24 + sin(t / 3.1) * 0.08 + sin(t / 1.3) * 0.04))
        }
        Monitor.shared.showDemo(memory: memory, cpu: 0.27, groups: groups, statuses: statuses, history: history)
    }

    private static func process(
        _ name: String, path: String, parent: Int32 = 1, script: String = "", megabytes: Double, cpu: Double = 0,
        isOwn: Bool = true
    ) -> ProcessSample {
        nextPID += 7
        return ProcessSample(
            pid: nextPID, parentPID: parent, name: name, path: path, script: script, startKey: UInt64(nextPID),
            memory: UInt64(megabytes * Double(megabyte)), cpu: cpu, disk: cpu > 1 ? 180_000 : 0, isOwn: isOwn)
    }

    private static func app(
        _ name: String, _ bundle: String, megabytes: Double, cpu: Double, helpers: Int, helperName: String
    ) -> ProcessGroup {
        let main = process(name, path: "\(bundle)/Contents/MacOS/\(name)", megabytes: megabytes * 0.45, cpu: cpu * 0.6)
        let share = megabytes * 0.55 / Double(max(1, helpers))
        let others = (0..<helpers).map { index in
            process(helperName, path: "\(bundle)/Contents/XPCServices/\(helperName).xpc", parent: main.pid,
                    megabytes: share * (1.3 - Double(index) / Double(max(1, helpers)) * 0.6),
                    cpu: cpu * 0.4 / Double(max(1, helpers)))
        }
        return ProcessGroup(
            id: name, name: name, kind: .app, mainPID: main.pid, bundleID: "demo.\(name)", bundlePath: bundle,
            processes: [main] + others)
    }

    private static func terminal() -> ProcessGroup {
        let bundle = "/System/Applications/Utilities/Terminal.app"
        let main = process("Terminal", path: "\(bundle)/Contents/MacOS/Terminal", megabytes: 140, cpu: 1.1)
        let shell = process("zsh", path: "/bin/zsh", parent: main.pid, megabytes: 6)
        let server = process("node · next", path: "/opt/homebrew/bin/node", parent: shell.pid,
                             script: "/Users/you/code/site/node_modules/next/dist/bin/next", megabytes: 610, cpu: 4.2)
        let watcher = process("node · tsc", path: "/opt/homebrew/bin/node", parent: shell.pid,
                              script: "/Users/you/code/site/node_modules/typescript/bin/tsc", megabytes: 96, cpu: 0.4)
        return ProcessGroup(
            id: "Terminal", name: "Terminal", kind: .app, mainPID: main.pid, bundleID: "com.apple.Terminal",
            bundlePath: bundle, processes: [main, shell, server, watcher])
    }

    private static func leftover(_ name: String, script: String, copies: Int, megabytesEach: Double) -> ProcessGroup {
        let roots = (0..<copies).map { index in
            process(name, path: "/opt/homebrew/bin/node", script: script, megabytes: megabytesEach - Double(index) * 6,
                    cpu: 0.2)
        }
        return ProcessGroup(
            id: "leftover " + name, name: name, kind: .background, mainPID: roots[0].pid, processes: roots,
            roots: roots)
    }

    private static func background(_ name: String, _ path: String, megabytes: Double, cpu: Double, helpers: Int)
        -> ProcessGroup
    {
        let main = process(name, path: path, parent: 777, megabytes: megabytes * 0.4, cpu: cpu)
        let others = (0..<helpers).map { _ in
            process(name, path: path, parent: main.pid, megabytes: megabytes * 0.6 / Double(max(1, helpers)))
        }
        return ProcessGroup(id: name, name: name, kind: .background, mainPID: main.pid, processes: [main] + others)
    }

    private static func system(_ name: String, _ path: String, megabytes: Double, cpu: Double) -> ProcessGroup {
        let main = process(name, path: path, megabytes: megabytes, cpu: cpu, isOwn: false)
        return ProcessGroup(id: name, name: name, kind: .system, mainPID: main.pid, processes: [main])
    }

    // MARK: - Storage

    private static func loadStorage() {
        let home = NSHomeDirectory()
        let gb: UInt64 = 1_000_000_000
        let mb: UInt64 = 1_000_000

        let cache = home + "/Library/Caches/"
        let made = "Made again when needed."
        let downloaded = "Downloaded again when needed. Your projects aren't touched."
        let items: [CleanupItem] = [
            .sample(path: cache + "com.apple.Safari", title: "Safari", detail: made, category: .apps, isSuggested: true,
                    usedBy: "Safari", appPath: "/Applications/Safari.app", size: 1_140 * mb),
            .sample(path: cache + "Google/Chrome", title: "Google Chrome", detail: made, category: .browsers,
                    isSuggested: true, size: 1_820 * mb),
            .sample(path: cache + "com.spotify.client", title: "Spotify", detail: made, category: .apps,
                    isSuggested: true, size: 1_260 * mb),
            .sample(path: cache + "com.apple.Music", title: "Music", detail: made, category: .apps, isSuggested: true,
                    appPath: "/System/Applications/Music.app", size: 640 * mb),
            .sample(path: cache + "com.tinyspeck.slackmacgap.ShipIt", title: "Slack update files",
                    detail: "Downloaded app updates. Fetched again when needed.", category: .apps, isSuggested: true,
                    size: 410 * mb),
            .sample(path: home + "/Library/Application Support/Google/Chrome/Default/History", title: "Chrome history",
                    detail: "Pages you visited. If the browser syncs, they may come back.", category: .browsingData,
                    method: .deleteFiles, isSuggested: false, size: 48 * mb),
            .sample(path: home + "/Library/Application Support/Google/Chrome/Default/Cookies", title: "Chrome cookies",
                    detail: "Signs you out of websites.", category: .browsingData, method: .deleteFiles,
                    isSuggested: false, size: 6 * mb),
            .sample(path: home + "/Library/Developer/Xcode/DerivedData", title: "Xcode build files",
                    detail: "Made again the next time you build.", category: .developer, isSuggested: true,
                    size: 7_640 * mb),
            .sample(path: home + "/.npm/_cacache", title: "npm downloads", detail: downloaded, category: .developer,
                    isSuggested: true, size: 4_210 * mb),
            .sample(path: home + "/.cache/uv", title: "uv Python packages",
                    detail: "Only uv should clean this. Copy the command and run it in Terminal.",
                    category: .developer, isSuggested: false, command: "uv cache clean", size: 3_830 * mb),
            .sample(path: cache + "Homebrew", title: "Homebrew downloads", detail: made, category: .developer,
                    isSuggested: true, size: 2_910 * mb),
            .sample(path: cache + "ms-playwright", title: "Playwright browsers",
                    detail: "Tools that use it won't work until they download it again.", category: .developer,
                    isSuggested: false, size: 1_420 * mb),
            .sample(path: home + "/Library/Logs", title: "App logs", detail: "Only useful for tracking down a problem.",
                    category: .logs, isSuggested: true, size: 320 * mb),
            .sample(path: home + "/Downloads/Blender-4.5-arm64.dmg", title: "Blender-4.5-arm64.dmg",
                    detail: "Not needed once the app is installed.", category: .installers, method: .trash,
                    isSuggested: false, size: 418 * mb),
        ]

        func folder(_ name: String, _ size: UInt64) -> StorageNode {
            StorageNode(path: home + "/" + name, isFolder: true, size: size)
        }
        let homeNode = StorageNode(path: home, name: "Home", isFolder: true, size: 324 * gb, children: [
            // Only folders every Mac has, so each one shows its real Finder icon.
            folder("Library", 96 * gb), folder("Documents", 93 * gb), folder("Movies", 64 * gb),
            folder("Pictures", 28 * gb), folder("Downloads", 18 * gb),
            folder("Music", 9 * gb), folder("Desktop", 2 * gb + 100 * mb),
        ])
        let apps = StorageNode(path: "/Applications", isFolder: true, size: 38 * gb)
        let root = StorageNode(path: "/", name: "This Mac", isFolder: true, size: 362 * gb, children: [homeNode, apps])

        func file(_ path: String, _ size: UInt64) -> StorageNode {
            StorageNode(path: home + "/" + path, isFolder: false, size: size)
        }
        let largeFiles = [
            file("Library/Containers/com.docker.docker/Data/vms/0/data/Docker.raw", 12_400 * mb),
            file("Movies/Family trip 2026 (4K).mov", 8_210 * mb),
            file("Movies/Screen recordings/Product demo.mov", 3_480 * mb),
            file("Downloads/ubuntu-24.04-desktop-arm64.iso", 3_120 * mb),
            file("Pictures/Lightroom/Lightroom Catalog.lrcat", 2_240 * mb),
            file("Music/Podcast/Episode 12 raw.wav", 1_610 * mb),
            file("Library/Android/sdk/system-images/android-36/system.img", 1_480 * mb),
            file("Documents/Archive/Photos 2019.zip", 1_130 * mb),
            file("Downloads/Xcode_26.1.xip", 980 * mb),
        ]

        StorageModel.shared.showDemo(
            total: 994 * gb, available: 212 * gb, items: items, root: root, folder: homeNode, largeFiles: largeFiles)
    }

    // MARK: - Duplicates and projects

    private static func daysAgo(_ days: Double) -> Date { Date(timeIntervalSinceNow: -days * 86_400) }

    private static func loadFinders() {
        let home = NSHomeDirectory()
        let mb: UInt64 = 1_000_000

        func copies(_ size: UInt64, _ files: (String, Double)...) -> DuplicateGroup {
            DuplicateGroup(
                files: files.map { DuplicateFile(path: home + "/" + $0.0, created: daysAgo($0.1)) }, size: size)
        }
        DuplicatesModel.shared.showDemo([
            copies(3_480 * mb, ("Movies/Product demo.mov", 210), ("Desktop/Product demo copy.mov", 190)),
            copies(412 * mb, ("Documents/Archive/Photos 2019.zip", 900), ("Downloads/Photos 2019.zip", 320),
                   ("Downloads/Photos 2019 (1).zip", 318)),
            copies(96 * mb, ("Documents/Course/Workbook.pdf", 400), ("Downloads/Workbook.pdf", 402)),
            copies(38 * mb, ("Music/Podcast/Intro.wav", 150), ("Desktop/Intro 2.wav", 60)),
        ])

        func project(_ name: String, _ days: Double, usedBy: String? = nil, _ folders: (String, String, UInt64)...)
            -> CodeProject
        {
            let path = home + "/code/" + name
            return CodeProject(
                path: path,
                folders: folders.map { BuildFolder(path: path + "/" + $0.0, restore: $0.1, size: $0.2 * mb) },
                lastWorkedOn: daysAgo(days), usedBy: usedBy)
        }
        ProjectsModel.shared.showDemo([
            project("photo-app", 160, ("target", "cargo build", 4_120)),
            project("travel-app", 240, ("build", "a Flutter build", 1_890), (".dart_tool", "flutter pub get", 210),
                    ("ios/Pods", "pod install", 640)),
            project("site", 0.1, usedBy: "node · next", ("node_modules", "npm install", 1_260),
                    (".next", "the next build", 480)),
            project("shop", 130, ("node_modules", "pnpm install", 910), ("api/vendor", "composer install", 180)),
            project("notebooks", 12, (".venv", "a new Python environment", 860)),
            project("old-portfolio", 700, ("node_modules", "yarn install", 540)),
        ])
    }

    // MARK: - Apps

    private static func loadApps() {
        let home = NSHomeDirectory()
        let mb: UInt64 = 1_000_000

        func app(_ name: String, _ path: String, _ version: String, _ days: Double, _ size: UInt64) -> InstalledApp {
            InstalledApp(
                path: path, name: name, bundleID: "demo." + name, version: version, lastUsed: daysAgo(days),
                size: size * mb)
        }
        let system = "/System/Applications/"
        let apps = [
            app("Photos", system + "Photos.app", "11.0", 0.1, 4_210),
            app("Music", system + "Music.app", "1.6", 0.4, 1_840),
            app("Freeform", system + "Freeform.app", "4.0", 230, 1_120),
            app("Podcasts", system + "Podcasts.app", "1.1", 410, 860),
            app("Maps", system + "Maps.app", "3.0", 9, 610),
            app("Books", system + "Books.app", "8.0", 260, 420),
            app("Notes", system + "Notes.app", "4.13", 0.2, 240),
            app("Chess", system + "Chess.app", "3.18", 640, 96),
        ]

        func leftover(_ id: String, _ days: Double, sharesMaker: Bool = false, _ files: (LibraryPlace, UInt64)...)
            -> Leftover
        {
            Leftover(
                identifier: id,
                files: files.map { LeftoverFile(path: "\(home)/Library/\($0.0.rawValue)/\(id)", place: $0.0, size: $0.1 * mb) },
                lastChanged: daysAgo(days), sharesMaker: sharesMaker)
        }
        let leftovers = [
            leftover("com.example.VideoEditor", 420, (.applicationSupport, 2_140), (.caches, 310), (.preferences, 1)),
            leftover("org.example.Notebook", 260, (.containers, 640), (.preferences, 1)),
            leftover("io.example.chat", 190, (.applicationSupport, 380), (.httpStorages, 4), (.savedState, 1)),
            leftover("com.example.Player", 33, (.caches, 120)),
            leftover("com.example.photo-tools", 510, sharesMaker: true, (.applicationSupport, 86)),
        ]
        AppsModel.shared.showDemo(apps: apps, files: [], leftovers: leftovers)

        func agent(
            _ label: String, _ program: String, _ timing: StartupItem.Timing, scope: StartupItem.Scope = .user,
            missing: Bool = false, on: Bool = true, running: Bool = false
        ) -> StartupItem {
            let folder = scope == .user ? home + "/Library/LaunchAgents/"
                : scope == .everyone ? "/Library/LaunchAgents/" : "/Library/LaunchDaemons/"
            return StartupItem(
                plist: folder + label + ".plist", label: label, program: program, scope: scope, timing: timing,
                isProgramMissing: missing, isOn: on, isRunning: running)
        }
        StartupModel.shared.showDemo([
            agent("homebrew.mxcl.postgresql@17", "/opt/homebrew/opt/postgresql@17/bin/postgres", .alwaysRunning, running: true),
            agent("com.example.chat.updater", "/Applications/Chat.app/Contents/MacOS/updater", .every(3600), missing: true),
            agent("com.example.backup", "/usr/local/bin/backup-notes", .scheduled),
            agent("com.example.sync", "/usr/local/bin/photo-sync", .atLogin, on: false),
            agent("com.example.tablet", "/Library/Tablet/tablet-driver", .atLogin, scope: .everyone, running: true),
            agent("com.example.vpn.helper", "/Library/PrivilegedHelperTools/vpn-helper", .onDemand, scope: .system),
        ])
    }

    static func showUninstall() {
        guard let app = AppsModel.shared.apps.first(where: { $0.name == "Freeform" }) else { return }
        let library = NSHomeDirectory() + "/Library/"
        let mb: UInt64 = 1_000_000
        AppsModel.shared.showDemoSheet(app, files: [
            LeftoverFile(path: library + "Containers/com.example.Freeform", place: .containers, size: 312 * mb),
            LeftoverFile(path: library + "Application Support/Freeform", place: .applicationSupport,
                         isMatchedByName: true, size: 148 * mb),
            LeftoverFile(path: library + "Caches/com.example.Freeform", place: .caches, size: 64 * mb),
            LeftoverFile(path: library + "Group Containers/group.com.example.Freeform", place: .groupContainers,
                         isSuggested: false, size: 12 * mb),
            LeftoverFile(path: library + "Preferences/com.example.Freeform.plist", place: .preferences, size: 24_000),
        ])
    }
}
