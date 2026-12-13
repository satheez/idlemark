import XCTest
@testable import IdlemarkCore

final class GroupingTests: XCTestCase {
    private let chrome = RunningApp(
        pid: 100, name: "Google Chrome", bundleID: "com.google.Chrome", bundlePath: "/Applications/Google Chrome.app")
    private let terminal = RunningApp(
        pid: 200, name: "Terminal", bundleID: "com.apple.Terminal",
        bundlePath: "/System/Applications/Utilities/Terminal.app")

    func testHelpersJoinTheirAppByBundlePath() {
        let groups = Grouping.group([
            ProcessSample(pid: 100, name: "Google Chrome",
                          path: "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome", memory: 10),
            ProcessSample(pid: 101, name: "Helper",
                          path: "/Applications/Google Chrome.app/Contents/Frameworks/Helper.app/Contents/MacOS/Helper",
                          memory: 30),
        ], apps: [chrome])
        XCTAssertEqual(groups.count, 1)
        XCTAssertEqual(groups[0].name, "Google Chrome")
        XCTAssertEqual(groups[0].memory, 40)
        XCTAssertEqual(groups[0].processes.map(\.pid), [101, 100])
    }

    func testResponsibleProcessWins() {
        let groups = Grouping.group([
            ProcessSample(pid: 100, name: "Google Chrome"),
            ProcessSample(pid: 300, responsiblePID: 100, name: "WebContent", path: "/System/Library/X.xpc/WebContent"),
        ], apps: [chrome])
        XCTAssertEqual(groups.count, 1)
    }

    func testCommandLineToolsJoinTheirTerminal() {
        let groups = Grouping.group([
            ProcessSample(pid: 200, name: "Terminal"),
            ProcessSample(pid: 201, parentPID: 200, name: "zsh", path: "/bin/zsh"),
            ProcessSample(pid: 202, parentPID: 201, name: "node", path: "/opt/homebrew/bin/node"),
        ], apps: [terminal])
        XCTAssertEqual(groups.count, 1)
        XCTAssertEqual(groups[0].processes.count, 3)
    }

    func testTerminalHostsToolsOnlyWhenSomethingRuns() {
        let idle = [
            ProcessSample(pid: 200, name: "Terminal"),
            ProcessSample(pid: 201, parentPID: 200, name: "zsh", path: "/bin/zsh"),
        ]
        let server = ProcessSample(pid: 202, parentPID: 201, name: "node", path: "/opt/homebrew/bin/node")
        XCTAssertFalse(Grouping.group(idle, apps: [terminal])[0].hostsTools)
        XCTAssertTrue(Grouping.group(idle + [server], apps: [terminal])[0].hostsTools)
    }

    func testAppStartedFromTerminalStandsAlone() {
        let groups = Grouping.group([
            ProcessSample(pid: 200, name: "Terminal"),
            ProcessSample(pid: 100, parentPID: 200, responsiblePID: 200, name: "Google Chrome"),
        ], apps: [chrome, terminal])
        XCTAssertEqual(groups.count, 2)
    }

    func testKinds() {
        func kind(_ sample: ProcessSample) -> GroupKind { Grouping.group([sample], apps: [])[0].kind }
        XCTAssertEqual(kind(ProcessSample(pid: 5, name: "mysqld", path: "/opt/homebrew/bin/mysqld")), .background)
        XCTAssertEqual(kind(ProcessSample(pid: 5, name: "cfprefsd", path: "/usr/sbin/cfprefsd")), .system)
        XCTAssertEqual(kind(ProcessSample(pid: 5, name: "other", path: "/opt/x", isOwn: false)), .system)
        XCTAssertEqual(kind(ProcessSample(pid: 5, name: "unknown")), .system)
    }

    func testRepeatedHelpersBecomeOneRow() {
        func helper(_ pid: Int32, parent: Int32 = 1, script: String = "/a/index.js") -> ProcessSample {
            ProcessSample(pid: pid, parentPID: parent, name: "node · a", path: "/opt/node", script: script, memory: 10)
        }
        let groups = Grouping.group([helper(10), helper(11), helper(12), helper(13, script: "/b/index.js")], apps: [])
        XCTAssertEqual(groups.count, 2)
        let merged = groups.first { $0.copies > 1 }
        XCTAssertEqual(merged?.roots.map(\.pid), [10, 11, 12])
        XCTAssertEqual(merged?.memory, 30)
        XCTAssertEqual(merged?.isLeftBehind, true)
    }

    func testLeftBehind() {
        func group(_ samples: [ProcessSample]) -> ProcessGroup { Grouping.group(samples, apps: [])[0] }
        XCTAssertFalse(group([ProcessSample(pid: 5, name: "mysqld", path: "/opt/mysqld")]).isLeftBehind)
        XCTAssertTrue(group([
            ProcessSample(pid: 5, name: "npm exec x", path: "/opt/node", script: "npm exec x"),
        ]).isLeftBehind)
    }

    func testCopiesStillOwnedBySomethingAreLeftAlone() {
        func helper(_ pid: Int32, parent: Int32) -> ProcessSample {
            ProcessSample(pid: pid, parentPID: parent, name: "node", path: "/opt/node", script: "/a/index.js", memory: 10)
        }
        let owned = helper(12, parent: 500)
        let child = ProcessSample(pid: 20, parentPID: 10, name: "child", path: "/opt/child", memory: 5)
        let ownedChild = ProcessSample(pid: 21, parentPID: 12, name: "child", path: "/opt/child", memory: 5)
        let roots = [helper(10, parent: 1), helper(11, parent: 1), owned]
        let group = ProcessGroup(
            id: "r", name: "node", kind: .background, mainPID: 10, processes: roots + [child, ownedChild], roots: roots)
        XCTAssertFalse(group.isEntirelyLeftBehind)
        XCTAssertEqual(group.leftBehindPart?.roots.map(\.pid), [10, 11])
        XCTAssertEqual(Set(group.leftBehindPart?.processes.map(\.pid) ?? []), [10, 11, 20])
    }

    func testShellWrapperTakesTheNameOfWhatItRuns() {
        let groups = Grouping.group([
            ProcessSample(pid: 5, name: "bash", path: "/bin/bash", memory: 1),
            ProcessSample(pid: 6, parentPID: 5, name: "mysqld", path: "/opt/mysqld", memory: 90),
        ], apps: [])
        XCTAssertEqual(groups.map(\.name), ["mysqld"])
    }

    func testSameProgramWithoutAScriptStaysSeparate() {
        let groups = Grouping.group([
            ProcessSample(pid: 10, name: "mysqld", path: "/opt/mysqld"),
            ProcessSample(pid: 11, name: "mysqld", path: "/opt/mysqld"),
        ], apps: [])
        XCTAssertEqual(groups.count, 2)
    }

    func testHelperJoinsTheToolThatStartedIt() {
        let groups = Grouping.group([
            ProcessSample(pid: 10, name: "npm exec x", path: "/opt/node", script: "npm exec x"),
            ProcessSample(pid: 11, parentPID: 10, name: "node · x", path: "/opt/node", script: "/x/index.js"),
        ], apps: [])
        XCTAssertEqual(groups.count, 1)
        XCTAssertEqual(groups[0].mainPID, 10)
    }

    func testParentLoopDoesNotHang() {
        let groups = Grouping.group([
            ProcessSample(pid: 10, parentPID: 11, name: "a", path: "/opt/a"),
            ProcessSample(pid: 11, parentPID: 10, name: "b", path: "/opt/b"),
        ], apps: [])
        XCTAssertEqual(groups.flatMap(\.processes).count, 2)
    }

    func testOutermostBundle() {
        XCTAssertEqual(Grouping.outermostBundle(in: "/Applications/A.app/Contents/B.app/Contents/MacOS/B"),
                       "/Applications/A.app")
        XCTAssertNil(Grouping.outermostBundle(in: "/usr/bin/ssh"))
    }
}

final class IdleTrackerTests: XCTestCase {
    private let policy = IdlePolicy(idleAfter: 300, minimumMemory: 100)
    private let start = Date(timeIntervalSince1970: 1_000_000)

    private func app(_ pid: Int32, cpu: Double = 0, memory: UInt64 = 500, kind: GroupKind = .app) -> ProcessGroup {
        ProcessGroup(id: "\(pid)", name: "App \(pid)", kind: kind, mainPID: pid, bundleID: "app.\(pid)",
                     processes: [ProcessSample(pid: pid, name: "App", memory: memory, cpu: cpu)])
    }

    /// Checks every 30 seconds for the given number of minutes.
    private func run(
        _ groups: [ProcessGroup], minutes: Int, front: Int32? = nil, awake: Set<Int32> = []
    ) -> IdleTracker {
        var tracker = IdleTracker()
        for tick in 0...(minutes * 2) {
            tracker.update(groups: groups, frontPID: front, awakePIDs: awake, policy: policy,
                           now: start.addingTimeInterval(Double(tick) * 30))
        }
        return tracker
    }

    func testBecomesIdleOnlyAfterTheThreshold() {
        let groups = [app(1)]
        XCTAssertTrue(run(groups, minutes: 4).suggestions(in: groups, policy: policy).isEmpty)
        XCTAssertEqual(run(groups, minutes: 5).suggestions(in: groups, policy: policy).count, 1)
    }

    func testFrontAppIsNeverIdle() {
        let groups = [app(1)]
        let tracker = run(groups, minutes: 60, front: 1)
        XCTAssertEqual(tracker.status(of: groups[0]), .inUse)
        XCTAssertTrue(tracker.suggestions(in: groups, policy: policy).isEmpty)
    }

    func testPlayingOrComputingIsNotIdle() {
        let playing = [app(1)], computing = [app(2, cpu: 40)]
        XCTAssertEqual(run(playing, minutes: 60, awake: [1]).status(of: playing[0]), .working)
        XCTAssertEqual(run(computing, minutes: 60).status(of: computing[0]), .working)
    }

    func testSwappingIsNotWork() {
        func group(disk: Double, writes: Double) -> [ProcessGroup] {
            [ProcessGroup(id: "1", name: "Slack", kind: .app, mainPID: 1, processes: [
                ProcessSample(pid: 1, name: "Slack", memory: 500, disk: disk, diskWrites: writes),
            ])]
        }
        let swapping = group(disk: 5_000_000, writes: 10_000)
        XCTAssertTrue(run(swapping, minutes: 10).status(of: swapping[0])!.isIdle)
        let downloading = group(disk: 5_000_000, writes: 5_000_000)
        XCTAssertEqual(run(downloading, minutes: 10).status(of: downloading[0]), .working)
    }

    func testCopiesAreJudgedOneByOne() {
        let copies = (1...10).map { ProcessSample(pid: $0, name: "helper", memory: 50, cpu: 0.4) }
        let group = ProcessGroup(
            id: "h", name: "helper", kind: .background, mainPID: 1, processes: copies, roots: copies)
        XCTAssertTrue(run([group], minutes: 10).status(of: group)!.isIdle)
    }

    func testSleepDoesNotCountAsIdleTime() {
        let groups = [app(1)]
        var tracker = run(groups, minutes: 1)
        tracker.update(groups: groups, frontPID: nil, policy: policy, now: start.addingTimeInterval(8 * 3600))
        XCTAssertFalse(tracker.status(of: groups[0])!.isIdle)
    }

    func testBrieflyUsedAppStartsOver() {
        let groups = [app(1)]
        var tracker = run(groups, minutes: 10)
        XCTAssertTrue(tracker.status(of: groups[0])!.isIdle)
        tracker.update(groups: groups, frontPID: 9, usedPIDs: [1], policy: policy, now: start.addingTimeInterval(630))
        XCTAssertEqual(tracker.status(of: groups[0]), .quiet(0))
    }

    func testSystemSmallAndProtectedAreNeverSuggested() {
        let groups = [app(1, kind: .system), app(2, memory: 50), app(3), app(4)]
        var custom = policy
        custom.protectedKeys = ["app.3"]
        let suggested = run(groups, minutes: 60).suggestions(in: groups, policy: custom)
        XCTAssertEqual(suggested.map(\.mainPID), [4])
    }
}

final class FreeUpPlanTests: XCTestCase {
    private let megabyte: UInt64 = 1 << 20

    private func group(
        _ name: String, kind: GroupKind = .app, megabytes: UInt64, parents: [Int32] = [1], tools: Bool = false
    ) -> ProcessGroup {
        let roots = parents.enumerated().map { index, parent in
            ProcessSample(pid: Int32(10 + index), parentPID: parent, name: name, path: "/x/\(name)",
                          memory: megabytes * megabyte / UInt64(parents.count))
        }
        let tool = ProcessSample(pid: 99, parentPID: 10, name: "node", path: "/opt/node")
        return ProcessGroup(
            id: name, name: name, kind: kind, mainPID: 10, bundleID: "app." + name,
            bundlePath: kind == .app ? "/Applications/\(name).app" : nil,
            processes: tools ? roots + [tool] : roots, roots: roots)
    }

    func testPlan() {
        let groups = [
            group("Firefox", megabytes: 3600), group("Slack", megabytes: 600), group("Teams", megabytes: 1100),
            group("Terminal", megabytes: 900, tools: true), group("Notes", megabytes: 200),
            group("helper", kind: .background, megabytes: 1800, parents: [1, 1, 1]),
            group("busy", kind: .background, megabytes: 900, parents: [1, 1]),
            group("mysqld", kind: .background, megabytes: 450),
        ]
        let status: [String: ActivityStatus] = [
            "Firefox": .inUse, "Slack": .idle(3000), "Teams": .quiet(400), "Terminal": .idle(4000),
            "Notes": .idle(4000), "helper": .quiet(90), "busy": .working, "mysqld": .idle(9000),
        ]
        let policy = IdlePolicy(protectedKeys: ["app.Notes"])
        let items = FreeUpPlan.items(
            groups: groups, policy: policy, status: { status[$0.name] }, canQuit: { _ in true })

        XCTAssertEqual(items.filter(\.isSuggested).map(\.id), ["helper", "Slack"])
        XCTAssertEqual(Set(items.map(\.id)), [
            "helper", "Slack", "Teams", "Terminal", "busy", "mysqld", "restart Firefox", "release",
        ])
        XCTAssertEqual(items.last?.kind, .release)
    }

    func testNothingThatCannotBeQuitIsOffered() {
        let items = FreeUpPlan.items(
            groups: [group("Finder", megabytes: 5000)], policy: IdlePolicy(), status: { _ in .idle(9000) },
            canQuit: { _ in false })
        XCTAssertEqual(items.map(\.id), ["release"])
    }
}

final class ParsingTests: XCTestCase {
    func testPSOutput() {
        let output = """
            1     0     0  21456   0.3 /sbin/launchd
          345     1    88 812345  12.5 /System/Library/Window Server/WindowServer
          900     1   501   1000   0.0 /opt/mine
        garbage
        """
        let samples = PSParser.parse(output, excludingUID: 501)
        XCTAssertEqual(samples.map(\.pid), [1, 345])
        XCTAssertEqual(samples[1].name, "WindowServer")
        XCTAssertEqual(samples[1].memory, 812_345 * 1024)
        XCTAssertEqual(samples[1].cpu, 12.5)
        XCTAssertFalse(samples[1].isOwn)
    }

    func testArguments() {
        let bytes: [UInt8] = [3, 0, 0, 0] + Array("/bin/node".utf8) + [0, 0, 0]
            + Array("node".utf8) + [0] + Array("--inspect".utf8) + [0] + Array("/app/vite.js".utf8) + [0]
            + Array("SECRET=1".utf8) + [0]
        let arguments = ArgumentParser.parse(bytes)
        XCTAssertEqual(arguments, ["node", "--inspect", "/app/vite.js"])
        XCTAssertEqual(ProcessNamer.identify(name: "node", arguments: arguments).name, "node · vite.js")
        XCTAssertEqual(ArgumentParser.parse([]), [])
    }

    func testNamesPeopleRecognize() {
        func name(_ arguments: String...) -> String {
            ProcessNamer.identify(name: "node", arguments: arguments).name
        }
        XCTAssertEqual(name("node", "/x/node_modules/chroma/dist/index.js"), "node · chroma")
        XCTAssertEqual(name("node", "/x/node_modules/@acme/mcp/index.js"), "node · @acme/mcp")
        XCTAssertEqual(name("node", "/Users/me/my-server/dist/index.js"), "node · my-server")
        XCTAssertEqual(name("node", "/Users/me/.local/share/some-agent/versions/2026.12.04-3564be9/index.js"),
                       "node · some-agent")
        XCTAssertEqual(name("node", "index.js"), "node · index.js")
        XCTAssertEqual(name("npm exec some-server", ""), "npm exec some-server")
        XCTAssertEqual(name("node"), "node")
        XCTAssertEqual(ProcessNamer.identify(name: "python3", arguments: ["python3", "-m", "http.server"]).name,
                       "python3 · http.server")
        XCTAssertEqual(ProcessNamer.displayName(path: "/Users/me/.local/share/claude/versions/2.1.337"),
                       "claude 2.1.337")
        XCTAssertEqual(ProcessNamer.displayName(path: "/opt/homebrew/bin/mysqld"), "mysqld")
    }
}

final class FormatTests: XCTestCase {
    func testBytes() {
        XCTAssertEqual(Format.bytes(340 << 20), "340 MB")
        XCTAssertEqual(Format.bytes(1_288_490_189), "1.2 GB")
        XCTAssertEqual(Format.bytes(12 << 10), "12 KB")
        XCTAssertEqual(Format.installed(16 << 30), "16 GB")
        XCTAssertEqual(Format.disk(245_000_000_000), "245 GB")
        XCTAssertEqual(Format.disk(1_500_000_000), "1.5 GB")
        XCTAssertEqual(Format.disk(12_400_000), "12 MB")
    }

    func testCPUAndDuration() {
        XCTAssertEqual(Format.cpu(0), "0%")
        XCTAssertEqual(Format.cpu(3.14), "3.1%")
        XCTAssertEqual(Format.cpu(142.3), "142%")
        XCTAssertEqual(Format.duration(30), "under 1 min")
        XCTAssertEqual(Format.duration(3600), "1 hr")
        XCTAssertEqual(Format.duration(8100), "2 hr 15 min")
    }

    func testMemoryNeverUnderflows() {
        let stats = MemoryStats(total: 10, apps: 6, wired: 3, compressed: 2, cached: 5)
        XCTAssertEqual(stats.used, 10)
        XCTAssertEqual(stats.free, 0)
    }
}
