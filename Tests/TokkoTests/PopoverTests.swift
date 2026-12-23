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

    func testHiddenAgentsAreLeftOutOfTheRoster() {
        let cursor = Row(agent: "Cursor", tokens: 200, asOf: Date())
        let roster = AgentEntry.roster(readings: [cursor], hidden: ["Codex", "Cursor"])
        XCTAssertEqual(roster.map(\.name), ["Claude Code", "Grok", "Gemini CLI"])
    }

    func testEveryAgentHasItsOwnSymbol() {
        XCTAssertEqual(Set(trackableAgents.map { agentStyle($0).symbol }).count, trackableAgents.count)
    }

    func testEveryAgentHasALogoFile() {
        let icons = URL(fileURLWithPath: #filePath).appendingPathComponent("../../../docs/assets/icons").standardized
        for agent in trackableAgents {
            let file = agentStyle(agent).logo.map { icons.appendingPathComponent("\($0).svg") }
            XCTAssertNotNil(file.flatMap(NSImage.init(contentsOf:)), agent)
        }
    }

    func testUsedFormattingAndTitle() {
        XCTAssertEqual(fmtUsed(78.2), "22%")
        XCTAssertEqual(fmtUsed(100), "0%")
        XCTAssertEqual(fmtUsed(-5), "100%")
        let a = Row(agent: "A", exact: true, five: Win(left: 78, resetsAt: nil, idle: false), asOf: Date())
        let b = Row(agent: "B", exact: true, five: Win(left: 40, resetsAt: nil, idle: false), asOf: Date())
        XCTAssertEqual(titleText([a, b]), "40%")
        XCTAssertEqual(titleText([a, b], used: true), "60%")
        XCTAssertEqual(titleText([], used: true), "—")
    }

    @MainActor func testSettingsPersist() {
        let d = UserDefaults(suiteName: "tokko-test-\(UUID().uuidString)")!
        let s = Settings(defaults: d)
        XCTAssertFalse(s.showUsed)
        XCTAssertTrue(s.isShown("Codex"))
        XCTAssertTrue(s.historyChart)
        s.historyChart = false
        XCTAssertTrue(s.contextGauge)
        s.contextGauge = false
        s.showUsed = true
        s.pinned = "Codex"
        s.setShown("Codex", false)
        let again = Settings(defaults: d)
        XCTAssertTrue(again.showUsed)
        XCTAssertFalse(again.historyChart)
        XCTAssertFalse(again.contextGauge)
        XCTAssertEqual(again.pinned, "Codex")
        again.pinned = nil
        XCTAssertNil(Settings(defaults: d).pinned)
        XCTAssertFalse(again.isShown("Codex"))
        again.setShown("Codex", true)
        XCTAssertTrue(again.isShown("Codex"))
    }
}
