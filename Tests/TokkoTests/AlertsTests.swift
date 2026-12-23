import XCTest
@testable import Tokko

final class AlertsTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_000_000)

    private func row(left: Double, reset: TimeInterval = 3600, idle: Bool = false, exact: Bool = true) -> Row {
        Row(agent: "Codex", exact: exact,
            five: Win(left: left, resetsAt: now.addingTimeInterval(reset), idle: idle), asOf: now)
    }

    func testLowAndResetEachFireOnce() {
        var warned: [String: Double] = [:]
        XCTAssertEqual(notices([row(left: 40)], warned: &warned, now: now), [])
        XCTAssertEqual(notices([row(left: 12)], warned: &warned, now: now).map(\.title), ["Codex is running low"])
        XCTAssertEqual(notices([row(left: 9, reset: 3630)], warned: &warned, now: now), [])
        // An older source showing more budget before the reset time is not a reset.
        XCTAssertEqual(notices([row(left: 50)], warned: &warned, now: now), [])
        let later = now.addingTimeInterval(3700)
        XCTAssertEqual(notices([row(left: 100, idle: true)], warned: &warned, now: later).map(\.title), ["Codex has reset"])
        XCTAssertEqual(notices([row(left: 100, idle: true)], warned: &warned, now: later), [])
    }

    func testNewLowWindowWarnsAgainAndEstimatesAreIgnored() {
        var warned: [String: Double] = [:]
        XCTAssertEqual(notices([row(left: 5, exact: false)], warned: &warned, now: now), [])
        XCTAssertEqual(notices([row(left: 5)], warned: &warned, now: now).count, 1)
        XCTAssertEqual(notices([row(left: 5, reset: 5 * 3600 + 3600)], warned: &warned, now: now).count, 1)
    }

    func testEachLevelWarnsAtItsOwnPoint() {
        for level in lowLevels {
            var warned: [String: Double] = [:]
            XCTAssertEqual(notices([row(left: level + 1)], warned: &warned, low: level, now: now), [])
            XCTAssertEqual(notices([row(left: level)], warned: &warned, low: level, now: now).count, 1)
        }
    }

    func testLoweringTheLevelIsNotAReset() {
        var warned: [String: Double] = [:]
        let unknownReset = Row(agent: "Grok", exact: true, week: Win(left: 20, resetsAt: nil, idle: false), asOf: now)
        XCTAssertEqual(notices([unknownReset], warned: &warned, low: 25, now: now).count, 1)
        XCTAssertEqual(notices([unknownReset], warned: &warned, low: 10, now: now), [])
    }

    /// A 5 h window with 40% left and 2 h to go: 3 h used 60%, so the rest lasts 2 h.
    private func paced(left: Double, reset: TimeInterval, age: TimeInterval = 0) -> Row {
        Row(agent: "Codex", exact: true,
            five: Win(left: left, resetsAt: now.addingTimeInterval(reset), idle: false, length: fiveHours),
            asOf: now.addingTimeInterval(-age))
    }

    func testRunOutWarnsOncePerWindow() {
        var warned: [String: Double] = [:]
        XCTAssertEqual(notices([paced(left: 40, reset: 2 * 3600)], warned: &warned, now: now), [])
        // 20% left after 3 h: empty in 45 min, well before the 2 h reset. Above the low level.
        XCTAssertEqual(notices([paced(left: 20, reset: 2 * 3600)], warned: &warned, now: now).map(\.title),
                       ["Codex will run out soon"])
        XCTAssertEqual(notices([paced(left: 18, reset: 2 * 3600 + 30)], warned: &warned, now: now), [])
        // The next window warns again.
        XCTAssertEqual(notices([paced(left: 20, reset: 7 * 3600)], warned: &warned, now: now), [],
                       "first tenth of a window has no forecast")
        XCTAssertEqual(notices([paced(left: 16, reset: 4 * 3600)], warned: &warned, now: now).count, 1)
    }

    func testOldReadingDoesNotWarnOfRunningOut() {
        var warned: [String: Double] = [:]
        XCTAssertEqual(notices([paced(left: 20, reset: 3600, age: 31 * 60)], warned: &warned, now: now), [])
    }
}
