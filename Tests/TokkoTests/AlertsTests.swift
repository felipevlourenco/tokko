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
}
