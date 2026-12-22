import XCTest
@testable import IdlemarkCore

final class MenuBarLayoutTests: XCTestCase {
    func testStandardShowsOnlyMemory() {
        let layout = MenuBarLayout.standard
        XCTAssertEqual(layout.stats.map(\.kind), StatKind.allCases)
        XCTAssertEqual(layout.enabled.map(\.kind), [.memory])
        XCTAssertEqual(layout.config(for: .memory).value, .usedPercent)
    }

    func testSavedLayoutRoundTrips() {
        var layout = MenuBarLayout.standard
        layout.update(.cpu) { $0.isEnabled = true; $0.style = .graph }
        layout.grouping = .combined
        layout.seconds = 5
        XCTAssertEqual(MenuBarLayout.decode(layout.encoded()), layout)
    }

    func testUnreadableDataGivesNil() {
        XCTAssertNil(MenuBarLayout.decode(nil))
        XCTAssertNil(MenuBarLayout.decode(Data("not json".utf8)))
    }

    func testNormalizingFillsGapsAndDropsRepeats() {
        let layout = MenuBarLayout(
            stats: [StatConfig(kind: .cpu, isEnabled: true), StatConfig(kind: .cpu), StatConfig(kind: .memory)],
            seconds: 7
        ).normalized
        XCTAssertEqual(layout.stats.count, StatKind.allCases.count)
        XCTAssertEqual(Array(layout.stats.prefix(2).map(\.kind)), [.cpu, .memory])
        XCTAssertTrue(layout.config(for: .cpu).isEnabled)
        XCTAssertEqual(layout.seconds, 2)
    }

    func testUnsupportedStyleFallsBack() {
        var layout = MenuBarLayout.standard
        layout.update(.network) { $0.style = .ring; $0.value = .percent }
        XCTAssertEqual(layout.config(for: .network).style, .text)
        XCTAssertEqual(layout.config(for: .network).value, .upAndDown)
    }

    func testMoving() {
        var layout = MenuBarLayout.standard
        layout.move(from: IndexSet(integer: 3), to: 0)
        XCTAssertEqual(layout.stats.first?.kind, .network)
        layout.move(from: IndexSet(integer: 0), to: layout.stats.count)
        XCTAssertEqual(layout.stats.last?.kind, .network)
        XCTAssertEqual(Set(layout.stats.map(\.kind)).count, StatKind.allCases.count)
    }

    func testMigratingFromVersionOne() {
        XCTAssertEqual(MenuBarLayout.migrating(legacyStyle: "amount").config(for: .memory).value, .usedAmount)
        XCTAssertEqual(MenuBarLayout.migrating(legacyStyle: "icon").config(for: .memory).style, .ring)
        XCTAssertEqual(MenuBarLayout.migrating(legacyStyle: nil), .standard)
    }

    func testText() {
        var r = StatReadings()
        r.memoryTotal = 16 << 30
        r.memoryUsed = 11 << 30
        r.networkUp = 12 * 1024
        r.networkDown = 1.4 * 1024 * 1024
        r.battery = nil
        XCTAssertEqual(StatText.lines(StatConfig(kind: .memory), r), ["69%"])
        XCTAssertEqual(StatText.lines(StatConfig(kind: .memory, value: .freeAmount), r), ["5.0 GB"])
        XCTAssertEqual(StatText.lines(StatConfig(kind: .network), r), ["12 KB/s", "1.4 MB/s"])
        XCTAssertEqual(StatText.lines(StatConfig(kind: .battery), r), ["–"])
    }

    func testLevels() {
        var r = StatReadings()
        r.cpu = 0.95
        XCTAssertEqual(StatText.level(.cpu, r), .critical)
        r.storageTotal = 1000
        r.storageFree = 100
        XCTAssertEqual(StatText.level(.storage, r), .warning)
        r.battery = 0.05
        r.isCharging = true
        XCTAssertEqual(StatText.level(.battery, r), .normal)
        r.memoryPressure = .warning
        XCTAssertEqual(StatText.level(.memory, r), .warning)
    }

    func testRates() {
        XCTAssertEqual(StatText.rate(0), "0 KB/s")
        XCTAssertEqual(StatText.rate(340 * 1024), "340 KB/s")
        XCTAssertEqual(StatText.rate(250 * 1024 * 1024), "250 MB/s")
    }

    /// Every line the menu bar can show has a template at least as long, so its width never grows.
    func testWidestCoversEveryValue() {
        var r = StatReadings()
        r.memoryTotal = 128 << 30
        r.memoryUsed = 99 << 30
        r.swapUsed = 40 << 30
        r.networkUp = 950 * 1024 * 1024
        r.networkDown = 3 * 1024
        r.diskRead = 2.5 * 1024 * 1024 * 1024
        r.storageTotal = 8_000_000_000_000
        r.storageFree = 4_500_000_000_000
        r.cpu = 1
        r.battery = 1
        for kind in StatKind.allCases {
            for value in kind.values {
                let stat = StatConfig(kind: kind, value: value)
                let lines = StatText.lines(stat, r)
                let templates = StatText.widest(stat)
                XCTAssertEqual(lines.count, templates.count, "\(kind) \(value)")
                for (line, options) in zip(lines, templates) {
                    let longest = options.map(\.count).max() ?? 0
                    XCTAssertLessThanOrEqual(line.count, longest, "\(kind) \(value): \(line)")
                }
            }
        }
    }
}
