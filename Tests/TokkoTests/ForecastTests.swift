import XCTest
@testable import Tokko

final class ForecastTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_000_000)

    /// A 5 h window that started `elapsed` seconds ago.
    private func out(left: Double, elapsed: TimeInterval, idle: Bool = false, age: TimeInterval = 0) -> TimeInterval? {
        let asOf = now.addingTimeInterval(-age)
        let win = Win(left: left, resetsAt: asOf.addingTimeInterval(fiveHours - elapsed), idle: idle, length: fiveHours)
        return runsOutIn(win, asOf: asOf, now: now)
    }

    func testShownOnlyWhenTheWindowRunsOutBeforeItsReset() {
        XCTAssertEqual(out(left: 25, elapsed: 3600), 1200)             // 75 % in 1 h: 25 % lasts 20 min
        XCTAssertEqual(out(left: 25, elapsed: 3600, age: 600), 600)    // an older reading counts from when it was read
        XCTAssertNil(out(left: 90, elapsed: 3600))                     // lasts past the reset
        XCTAssertNil(out(left: 25, elapsed: 600))                      // too early to tell
        XCTAssertNil(out(left: 0, elapsed: 3600))
        XCTAssertNil(out(left: 100, elapsed: 3600, idle: true))
    }
}
