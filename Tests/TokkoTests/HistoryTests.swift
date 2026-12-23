import XCTest
@testable import Tokko

final class HistoryTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 3600 * 1000)   // on an hour boundary

    private func row(left: Double, at offset: TimeInterval, exact: Bool = true) -> Row {
        Row(agent: "Codex", exact: exact,
            five: Win(left: 50, resetsAt: nil, idle: false, length: fiveHours),
            week: Win(left: left, resetsAt: nil, idle: false, length: sevenDays),
            asOf: now.addingTimeInterval(offset))
    }

    func testOnePointPerHourAndOldOnesDropped() {
        var s = addSamples([row(left: 90, at: 0)], to: [], now: now)
        XCTAssertEqual(s, [UsageSample(agent: "Codex", window: "7d", left: 90, at: now)])   // the longest window
        XCTAssertEqual(addSamples([row(left: 90, at: 30)], to: s, now: now), s)             // unchanged: nothing to save
        s = addSamples([row(left: 80, at: 60)], to: s, now: now)
        XCTAssertEqual(s.map(\.left), [80])
        s = addSamples([row(left: 70, at: 3600)], to: s, now: now.addingTimeInterval(3600))
        XCTAssertEqual(s.map(\.left), [80, 70])
        XCTAssertEqual(addSamples([], to: s, now: now.addingTimeInterval(8 * 86400)), [])
        XCTAssertEqual(addSamples([row(left: 5, at: 0, exact: false)], to: [], now: now), [])
    }

    func testChartNeedsSixHoursOfPoints() {
        var s = addSamples([row(left: 90, at: 0)], to: [], now: now)
        s = addSamples([row(left: 80, at: 3600)], to: s, now: now.addingTimeInterval(3600))
        XCTAssertNil(chartPoints(s, for: row(left: 80, at: 3600), now: now.addingTimeInterval(3600)))
        let later = now.addingTimeInterval(6 * 3600)
        s = addSamples([row(left: 60, at: 6 * 3600)], to: s, now: later)
        XCTAssertEqual(chartPoints(s, for: row(left: 60, at: 6 * 3600), now: later)?.points.map(\.left), [90, 80, 60])
    }

    func testSavedFileRoundTripsAndABadOneIsEmpty() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("tokko-\(UUID().uuidString)/history.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        XCTAssertEqual(loadHistory(url), [])
        let s = [UsageSample(agent: "Codex", window: "7d", left: 40, at: now)]
        saveHistory(s, to: url)
        XCTAssertEqual(loadHistory(url), s)
        XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int, 0o600)
        try Data("{".utf8).write(to: url)
        XCTAssertEqual(loadHistory(url), [])
    }
}
