import SwiftUI
import XCTest
import TokkoShared
@testable import Tokko

final class WidgetTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_000_000)

    private func row(_ agent: String, five: Double, week: Double = 90, exact: Bool = true) -> Row {
        Row(agent: agent, exact: exact,
            five: Win(left: five, resetsAt: now.addingTimeInterval(3601), idle: false),
            week: Win(left: week, resetsAt: nil, idle: false), asOf: now)
    }

    func testSnapshotKeepsExactVisibleAgentsByTheirTightestWindow() {
        let rows = [row("A", five: 60), row("B", five: 95, week: 12), row("C", five: 1, exact: false), row("D", five: 2)]
        let snapshot = widgetSnapshot(rows, hidden: ["D"], low: 15, now: now)
        XCTAssertEqual(snapshot.agents.map(\.name), ["B", "A"])
        let tight = snapshot.agents.map { $0.windows[$0.tight] }
        XCTAssertEqual(tight.map(\.percent), ["12%", "60%"])
        XCTAssertEqual(tight.map(\.label), ["7d", "5h"])
        XCTAssertEqual(tight.map(\.level), [.low, .ok])
        XCTAssertEqual(snapshot.agents[1].windows.map(\.label), ["5h", "7d"])
        XCTAssertEqual(tight[1].resetsAt, Date(timeIntervalSince1970: 1_003_620))
    }

    func testPinnedAgentComesFirstAndUsedFlips() {
        let snapshot = widgetSnapshot([row("A", five: 60), row("B", five: 30)], used: true, pinned: "A", low: 15, now: now)
        XCTAssertEqual(snapshot.agents.map(\.name), ["A", "B"])
        XCTAssertEqual(snapshot.agents[0].windows[0].percent, "40%")
        XCTAssertEqual(snapshot.agents[0].windows[0].fill, 0.4)
        XCTAssertEqual(snapshot.agents[1].windows[0].level, .warn)
    }

    func testSnapshotSurvivesTheFileAndGoesStale() throws {
        let snapshot = widgetSnapshot([row("A", five: 60)], low: 15, now: now)
        XCTAssertEqual(try JSONDecoder().decode(WidgetSnapshot.self, from: JSONEncoder().encode(snapshot)), snapshot)
        XCTAssertFalse(snapshot.isStale(at: now.addingTimeInterval(60)))
        XCTAssertTrue(snapshot.isStale(at: now.addingTimeInterval(WidgetSnapshot.staleAfter)))
    }
}
