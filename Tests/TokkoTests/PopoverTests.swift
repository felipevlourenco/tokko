import Foundation
import XCTest
@testable import Tokko

final class PopoverTests: XCTestCase {
    func testRosterIncludesAllFourAgentsBeforeReadingsArrive() {
        let roster = AgentEntry.roster(readings: [])

        XCTAssertEqual(roster.map(\.name), ["Claude Code", "Codex", "Grok", "Gemini CLI"])
        XCTAssertTrue(roster.allSatisfy { $0.reading == nil })
    }

    func testReadingsFillExistingSlotsAndNewProvidersAreIncluded() {
        let now = Date()
        let codex = Row(agent: "Codex", exact: true, five: Win(left: 30, resetsAt: nil, idle: false), asOf: now)
        let cursor = Row(agent: "Cursor", tokens: 200, asOf: now)

        let roster = AgentEntry.roster(readings: [cursor, codex])

        XCTAssertEqual(roster.map(\.name), ["Claude Code", "Codex", "Grok", "Gemini CLI", "Cursor"])
        XCTAssertEqual(roster[1].reading, codex)
        XCTAssertNil(roster[2].reading)
        XCTAssertEqual(roster.last?.reading, cursor)
    }
}
