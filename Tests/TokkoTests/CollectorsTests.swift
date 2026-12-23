import XCTest
@testable import Tokko
import SQLite3

// All fixtures are synthetic and written to a temp HOME. `now` is fixed so nothing depends on the clock.
final class CollectorsTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_800_000_000)   // 2027-01-15 08:00:00 UTC
    let iso: ISO8601DateFormatter = { let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f }()
    var home: URL!

    override func setUpWithError() throws {
        home = FileManager.default.temporaryDirectory.appendingPathComponent("tokko-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: home) }

    func ago(_ s: TimeInterval) -> Date { now.addingTimeInterval(-s) }
    func write(_ lines: [String], _ rel: String, mtime: Date? = nil) throws {
        let u = home.appendingPathComponent(rel)
        try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try (lines.joined(separator: "\n") + "\n").write(to: u, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.modificationDate: mtime ?? now], ofItemAtPath: u.path)
    }
    func compute(_ env: [String: String] = [:]) -> (claude: Row, codex: Row) {
        (claude(home: home, env: env, now: now), codex(home: home, env: env, now: now))
    }

    // MARK: Codex

    /// One token_count line. `win` = [(used%, minutes, resetsAt)] placed in primary, secondary.
    func cx(_ ts: Date, _ win: [(Double, Int, Date)], input: Int, cached: Int, output: Int, limitId: String? = "codex", plan: String = "plus") -> String {
        let slots = zip(["primary", "secondary"], win).map { k, w in
            "\"\(k)\":{\"used_percent\":\(w.0),\"window_minutes\":\(w.1),\"resets_at\":\(Int(w.2.timeIntervalSince1970))}"
        }.joined(separator: ",")
        let lid = limitId.map { "\"\($0)\"" } ?? "null"
        return "{\"timestamp\":\"\(iso.string(from: ts))\",\"type\":\"event_msg\",\"payload\":{\"type\":\"token_count\",\"info\":{\"total_token_usage\":{\"input_tokens\":\(input),\"cached_input_tokens\":\(cached),\"output_tokens\":\(output),\"total_tokens\":\(input + output)}},\"rate_limits\":{\"limit_id\":\(lid),\"plan_type\":\"\(plan)\",\(slots)}}}"
    }

    func testCodexActivePercentAndWindows() throws {
        let r5 = now.addingTimeInterval(2 * 3600), r7 = now.addingTimeInterval(3 * 86400)
        try write([cx(ago(60), [(8.5, 300, r5), (4, 10080, r7)], input: 1000, cached: 400, output: 100)], ".codex/sessions/2027/01/15/rollout-a.jsonl")
        let r = compute().codex
        XCTAssertTrue(r.exact)
        XCTAssertEqual(r.five?.left, 91.5)
        XCTAssertEqual(r.week?.left, 96)
        XCTAssertEqual(r.worstLeft, 91.5)
        XCTAssertEqual(r.plan, "plus")
        XCTAssertEqual(fmtPct(91.5), "91%")   // rounds down
    }

    func testCodexIdleWhenWindowPassed() throws {
        let past = now.addingTimeInterval(-60), r7 = now.addingTimeInterval(86400)
        try write([cx(ago(3600), [(70, 300, past), (10, 10080, r7)], input: 1000, cached: 0, output: 100)], ".codex/sessions/2027/01/15/rollout-a.jsonl")
        let r = compute().codex
        XCTAssertEqual(r.five, Win(left: 100, resetsAt: past, idle: true, length: fiveHours))
        XCTAssertEqual(r.week?.left, 90)
        XCTAssertNil(r.tokens)
        XCTAssertTrue(r.lines(now: now).contains { $0.hasPrefix("5h window: idle") })
    }

    func testCodexClassifiesByWindowLengthNotSlot() throws {
        // Free-plan shape: the weekly window sits in `primary`, nothing in `secondary`.
        try write([cx(ago(60), [(20, 10080, now.addingTimeInterval(86400))], input: 10, cached: 0, output: 5)], ".codex/sessions/2027/01/15/rollout-a.jsonl")
        let r = compute().codex
        XCTAssertNil(r.five)
        XCTAssertEqual(r.week?.left, 80)
    }

    func testCodexIgnoresModelSpecificLimitsAndUsesNewestEvent() throws {
        let r5 = now.addingTimeInterval(3600), r7 = now.addingTimeInterval(86400)
        try write([
            cx(ago(300), [(10, 300, r5), (10, 10080, r7)], input: 10, cached: 0, output: 1),
            cx(ago(200), [(50, 300, r5), (50, 10080, r7)], input: 20, cached: 0, output: 2),
            cx(ago(100), [(99, 300, r5), (99, 10080, r7)], input: 30, cached: 0, output: 3, limitId: "codex_other"),
        ], ".codex/sessions/2027/01/15/rollout-a.jsonl")
        XCTAssertEqual(compute().codex.five?.left, 50)
    }

    func testCodexTokenDeltasRepeatsOnceNegativeClampsAndWindowStart() throws {
        let r5 = now.addingTimeInterval(2 * 3600)            // window start = now − 3 h
        let w = [(10.0, 300, r5), (10.0, 10080, now.addingTimeInterval(86400))]
        try write([
            cx(ago(4 * 3600), w, input: 1000, cached: 0, output: 0),     // before window: baseline only (fresh 1000)
            cx(ago(2 * 3600), w, input: 1500, cached: 400, output: 100), // fresh 1200 → +200
            cx(ago(2 * 3600 - 1), w, input: 1500, cached: 400, output: 100), // repeat → +0
            cx(ago(3600), w, input: 1200, cached: 0, output: 0),         // total went down → +0, new baseline 1200
            cx(ago(1800), w, input: 1300, cached: 0, output: 50),        // 1350 → +150
        ], ".codex/sessions/2027/01/15/rollout-a.jsonl")
        // second file started inside the window: baseline 0
        try write([cx(ago(600), w, input: 500, cached: 100, output: 20)], ".codex/sessions/2027/01/15/rollout-b.jsonl")   // fresh 420
        XCTAssertEqual(compute().codex.tokens, 200 + 150 + 420)
    }

    func testCodexNoDataDoesNotCrash() throws {
        XCTAssertFalse(compute().codex.exact)
        XCTAssertNotNil(compute().codex.note)
        try write(["not json", "{\"payload\":{\"type\":\"token_count\",\"rate_limits\":{\"primary\":\"x\"}}}"], ".codex/sessions/2027/01/15/rollout-a.jsonl")
        let r = compute().codex
        XCTAssertFalse(r.exact)
        XCTAssertNil(r.worstLeft)
    }

    // MARK: Claude

    func cl(_ ts: Date, id: String? = "m1", req: String? = "r1", input: Int = 0, output: Int = 0, create: Int = 0, read: Int = 0) -> String {
        let ids = (id.map { ",\"id\":\"\($0)\"" } ?? "")
        let rq = (req.map { ",\"requestId\":\"\($0)\"" } ?? "")
        return "{\"type\":\"assistant\",\"timestamp\":\"\(iso.string(from: ts))\"\(rq),\"message\":{\"role\":\"assistant\"\(ids),\"usage\":{\"input_tokens\":\(input),\"output_tokens\":\(output),\"cache_creation_input_tokens\":\(create),\"cache_read_input_tokens\":\(read)}}}"
    }

    func testClaudeDedupeAndCacheReadsExcluded() throws {
        try write([
            cl(ago(600), id: "a", req: "x", input: 2, output: 100, create: 50, read: 90_000),
            cl(ago(599), id: "a", req: "x", input: 2, output: 100, create: 50, read: 90_000),   // streaming repeat
            cl(ago(300), id: "b", req: "y", input: 1, output: 10, create: 0, read: 5_000),
            cl(ago(200), id: nil, req: nil, input: 4, output: 4, create: 0),                    // no ids: counted per line
            "{\"type\":\"user\",\"timestamp\":\"\(iso.string(from: ago(100)))\",\"message\":{\"content\":\"usage\"}}",
        ], ".claude/projects/p1/s1.jsonl")
        try write([cl(ago(250), id: "a", req: "x", input: 2, output: 100, create: 50)], ".claude/projects/p1/s1/subagents/agent.jsonl")  // same message in another file
        let r = compute().claude
        XCTAssertEqual(r.tokens, (2 + 100 + 50) + (1 + 10) + (4 + 4))
        XCTAssertFalse(r.exact)
        XCTAssertNil(r.worstLeft)
    }

    func testClaudeIgnoresOldFilesAndFutureEvents() throws {
        try write([cl(ago(30 * 3600), id: "old", req: "o", output: 999)], ".claude/projects/p/old.jsonl", mtime: ago(30 * 3600))
        try write([cl(now.addingTimeInterval(600), id: "fut", req: "f", output: 777), cl(ago(60), id: "ok", req: "k", output: 5)], ".claude/projects/p/new.jsonl")
        XCTAssertEqual(compute().claude.tokens, 5)
    }

    func testBlockMath() {
        let h = { (d: Int, hr: Int, m: Int) in Date(timeIntervalSince1970: TimeInterval(d * 86400 + hr * 3600 + m * 60)) }
        // first event 10:47 → block starts 10:00, ends 15:00
        let e = [Ev(ts: h(20000, 10, 47), tokens: 100), Ev(ts: h(20000, 12, 0), tokens: 10), Ev(ts: h(20000, 14, 59), tokens: 1)]
        let b = activeBlock(e, now: h(20000, 14, 59))!
        XCTAssertEqual(b.start, h(20000, 10, 0))
        XCTAssertEqual(b.end, h(20000, 15, 0))
        XCTAssertEqual(b.tokens, 111)
        XCTAssertNil(activeBlock(e, now: h(20000, 15, 0)))               // block over → inactive
        // event exactly at the end starts a new block
        let e2 = e + [Ev(ts: h(20000, 15, 0), tokens: 7)]
        let b2 = activeBlock(e2, now: h(20000, 16, 0))!
        XCTAssertEqual(b2.start, h(20000, 15, 0))
        XCTAssertEqual(b2.tokens, 7)
        // ≥ 5 h gap inside a long span also starts a new block
        let e3 = [Ev(ts: h(20000, 0, 0), tokens: 1), Ev(ts: h(20000, 4, 59), tokens: 1), Ev(ts: h(20000, 9, 59), tokens: 1)]
        XCTAssertEqual(activeBlock(e3, now: h(20000, 10, 0))?.tokens, 1)
        XCTAssertNil(activeBlock([], now: now))
    }

    func testClaudeEstimateRowShape() throws {
        try write([cl(ago(3600), output: 42)], ".claude/projects/p/s.jsonl")
        let r = compute().claude
        XCTAssertEqual(r.tokens, 42)
        XCTAssertNil(r.five?.left)
        XCTAssertEqual(r.five?.idle, false)
        XCTAssertTrue(r.lines(now: now).contains { $0.hasPrefix("5h window (estimated)") })
        XCTAssertTrue(r.note?.contains("README") == true)
    }

    // MARK: Claude tee snapshot

    func tee(five: (Double, Date)?, week: (Double, Date)?, writtenAt: Date) throws {
        var rl: [String] = []
        if let f = five { rl.append("\"five_hour\":{\"used_percentage\":\(f.0),\"resets_at\":\(Int(f.1.timeIntervalSince1970))}") }
        if let w = week { rl.append("\"seven_day\":{\"used_percentage\":\(w.0),\"resets_at\":\(Int(w.1.timeIntervalSince1970))}") }
        try write(["{\"written_at\":\(Int(writtenAt.timeIntervalSince1970)),\"rate_limits\":{\(rl.joined(separator: ","))}}"],
                  "Library/Application Support/Tokko/claude-rate-limits.json")
    }

    func testTeeValid() throws {
        let r5 = now.addingTimeInterval(3600)   // window start = now − 4 h
        try tee(five: (30, r5), week: (12, now.addingTimeInterval(86400)), writtenAt: ago(30))
        try write([cl(ago(5 * 3600), id: "before", req: "b", output: 1000), cl(ago(3600), id: "in", req: "i", output: 25)], ".claude/projects/p/s.jsonl")
        let r = compute().claude
        XCTAssertTrue(r.exact)
        XCTAssertEqual(r.five?.left, 70)
        XCTAssertEqual(r.week?.left, 88)
        XCTAssertEqual(r.worstLeft, 70)
        XCTAssertEqual(r.tokens, 25)                 // only events since window start
        XCTAssertEqual(r.asOf, ago(30))
    }

    func testTeeExpiredIsIdle() throws {
        try tee(five: (95, now.addingTimeInterval(-600)), week: nil, writtenAt: ago(3600))
        try write([cl(ago(3700), output: 5)], ".claude/projects/p/s.jsonl")   // activity before the window ended
        let r = compute().claude
        XCTAssertTrue(r.exact)
        XCTAssertEqual(r.five?.idle, true)
        XCTAssertEqual(r.five?.left, 100)
        XCTAssertNil(r.tokens)
    }

    func testTeeStaleWhenActivityAfterWindowEnd() throws {
        try tee(five: (95, ago(3600)), week: nil, writtenAt: ago(7200))
        try write([cl(ago(600), output: 5)], ".claude/projects/p/s.jsonl")   // hook is not running any more
        let r = compute().claude
        XCTAssertFalse(r.exact)
        XCTAssertNil(r.worstLeft)
        XCTAssertTrue(r.note?.contains("stale") == true)
    }

    func testTeeAbsentOrGarbageFallsBackToEstimate() throws {
        try write([cl(ago(60), output: 1)], ".claude/projects/p/s.jsonl")
        XCTAssertFalse(compute().claude.exact)
        try write(["{\"written_at\":1,\"rate_limits\":null}"], "Library/Application Support/Tokko/claude-rate-limits.json")
        XCTAssertFalse(compute().claude.exact)
    }

    // MARK: Claude live usage (OAuth)

    func usageJSON(five: Double, week: Double, r5: Date, r7: Date) -> Data {
        Data("{\"five_hour\":{\"utilization\":\(Int(five)),\"utilization_precise\":\(five),\"resets_at\":\"\(iso.string(from: r5))\"},\"seven_day\":{\"utilization\":\(Int(week)),\"resets_at\":\"\(iso.string(from: r7))\"}}".utf8)
    }

    func testLiveBeatsTeeAndNeedsNoTranscripts() throws {
        let r5 = now.addingTimeInterval(3600)
        try tee(five: (80, r5), week: (80, now.addingTimeInterval(86400)), writtenAt: ago(30))
        let d = usageJSON(five: 9.8, week: 22, r5: r5, r7: now.addingTimeInterval(86400))
        let r = claude(home: home, env: [:], now: now, live: { d })
        XCTAssertTrue(r.exact)
        XCTAssertEqual(r.five?.left ?? 0, 90.2, accuracy: 0.001)
        XCTAssertEqual(r.week?.left, 78)
        XCTAssertEqual(r.asOf, now)
    }

    func testLiveFailureFallsBackToTeeThenEstimate() throws {
        let r5 = now.addingTimeInterval(3600)
        try tee(five: (30, r5), week: nil, writtenAt: ago(30))
        XCTAssertEqual(claude(home: home, env: [:], now: now, live: { nil }).five?.left, 70)
        XCTAssertEqual(claude(home: home, env: [:], now: now, live: { Data("{\"five_hour\":{\"utilization\":\"x\"}}".utf8) }).five?.left, 70)
        try FileManager.default.removeItem(at: home.appendingPathComponent("Library"))
        try write([cl(ago(60), output: 7)], ".claude/projects/p/s.jsonl")
        let r = claude(home: home, env: [:], now: now, live: { nil })
        XCTAssertFalse(r.exact)
        XCTAssertEqual(r.tokens, 7)
    }

    func testParseClaudeUsageRejectsBadValues() {
        XCTAssertNil(parseClaudeUsage(Data("{}".utf8)))
        XCTAssertNil(parseClaudeUsage(Data("{\"five_hour\":{\"utilization\":150,\"resets_at\":\"2027-01-15T10:00:00Z\"}}".utf8)))
    }

    func testClaudeNoDataAtAll() {
        let r = compute().claude
        XCTAssertFalse(r.exact)
        XCTAssertTrue(r.note?.contains("no Claude Code data") == true)
    }

    func testConfigDirEnv() throws {
        try write([cl(ago(60), output: 9)], "custom/projects/p/s.jsonl")
        let r = claude(home: home, env: ["CLAUDE_CONFIG_DIR": home.appendingPathComponent("custom").path], now: now)
        XCTAssertEqual(r.tokens, 9)
    }

    // MARK: Title, sort, formatting

    func testTitleAndSort() {
        let a = Row(agent: "A", exact: true, five: Win(left: 60, resetsAt: nil, idle: false), week: Win(left: 20, resetsAt: nil, idle: false), asOf: now)
        let b = Row(agent: "B", exact: true, five: Win(left: 40, resetsAt: nil, idle: false), asOf: now)
        let c = Row(agent: "C", exact: false, five: Win(left: nil, resetsAt: nil, idle: true), asOf: now)
        XCTAssertEqual(sortRows([c, b, a]).map(\.agent), ["A", "B", "C"])
        XCTAssertEqual(titleText([a, b, c]), "20%")
        XCTAssertEqual(titleText([a, b, c], pinned: "B"), "40%")
        XCTAssertEqual(menuBarRow([a, b, c])?.agent, "A")
        XCTAssertEqual(menuBarRow([a, b, c], pinned: "B")?.agent, "B")
        XCTAssertEqual(menuBarRow([a, b, c], pinned: "C")?.agent, "A")        // no exact data
        XCTAssertEqual(menuBarRow([a, b, c], pinned: "Hidden")?.agent, "A")   // not collected
        XCTAssertEqual(titleText([c]), "—")
        XCTAssertEqual(titleText([]), "—")
    }

    func testFormatting() {
        XCTAssertEqual(fmtTokens(999), "999")
        XCTAssertEqual(fmtTokens(1_234), "1.2k")
        XCTAssertEqual(fmtTokens(186_000), "186k")
        XCTAssertEqual(fmtTokens(1_240_000), "1.2M")
        XCTAssertEqual(fmtDuration(20), "<1m")
        XCTAssertEqual(fmtDuration(14 * 60), "14m")
        XCTAssertEqual(fmtDuration(2 * 3600 + 14 * 60), "2h 14m")
        XCTAssertEqual(fmtDuration(3 * 86400 + 4 * 3600), "3d 4h")
        XCTAssertEqual(fmtDuration(-5), "<1m")
        XCTAssertEqual(fmtPct(100), "100%")
        XCTAssertEqual(fmtPct(0), "0%")
        XCTAssertEqual(fmtPct(-3), "0%")
    }

    func testAsOfShownOnlyWhenOld() {
        var r = Row(agent: "X", asOf: now.addingTimeInterval(-60))
        XCTAssertTrue(r.lines(now: now).isEmpty)
        r.asOf = now.addingTimeInterval(-3 * 60)
        XCTAssertEqual(r.lines(now: now), ["as of 3m ago"])
    }
}

// MARK: Gemini CLI
extension CollectorsTests {
    func gm(_ id: String, _ ts: Date, input: Int, cached: Int, output: Int, thoughts: Int = 0) -> String {
        #"{"id":"\#(id)","timestamp":"\#(iso.string(from: ts))","type":"gemini","model":"gemini-2.5-pro","tokens":{"input":\#(input),"output":\#(output),"cached":\#(cached),"thoughts":\#(thoughts)}}"#
    }
    func testGeminiAbsentWhenNeverUsed() {
        XCTAssertNil(gemini(home: home, env: [:], now: now))
    }
    func testGeminiJSONAndJSONLSumLast24hOnly() throws {
        let dir = ".gemini/tmp/abc/chats/"
        let msgs = [gm("a", ago(600), input: 1000, cached: 400, output: 50, thoughts: 10),   // 600+50+10 = 660
                    gm("old", ago(30 * 3600), input: 9999, cached: 0, output: 9999),         // outside 24 h
                    #"{"id":"u","timestamp":"\#(iso.string(from: ago(500)))","type":"user"}"#]
        try write([#"{"sessionId":"s","messages":[\#(msgs.joined(separator: ","))]}"#], dir + "session-1.json")
        // JSONL: the same message id twice counts once
        try write([gm("b", ago(300), input: 100, cached: 0, output: 20), gm("b", ago(300), input: 100, cached: 0, output: 20)], dir + "session-2.jsonl")
        let r = try XCTUnwrap(gemini(home: home, env: [:], now: now))
        XCTAssertEqual(r.tokens, 660 + 120)
        XCTAssertFalse(r.exact)
        XCTAssertNil(r.worstLeft)
        XCTAssertTrue(r.note?.contains("2 requests") == true)
    }
}

// MARK: Cursor
extension CollectorsTests {
    func jwt(exp: Date) -> String {
        let b = Data(#"{"exp":\#(Int(exp.timeIntervalSince1970))}"#.utf8).base64EncodedString()
            .replacingOccurrences(of: "=", with: "").replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
        return "h.\(b).s"
    }
    func cursorDB(token: String) throws {
        let u = cursorDBURL(home: home)
        try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        var h: OpaquePointer?
        XCTAssertEqual(sqlite3_open(u.path, &h), SQLITE_OK)
        sqlite3_exec(h, "CREATE TABLE ItemTable (key TEXT, value BLOB); INSERT INTO ItemTable VALUES ('cursorAuth/accessToken','\(token)')", nil, nil, nil)
        sqlite3_close(h)
    }
    func testCursorAbsentWhenNotInstalled() { XCTAssertNil(cursor(home: home, env: [:], now: now)) }
    func testCursorParsesPercentAndCycleEnd() throws {
        try cursorDB(token: jwt(exp: now.addingTimeInterval(3600)))
        let end = Int(now.timeIntervalSince1970 * 1000) + 86_400_000
        var sent: String?
        let r = try XCTUnwrap(cursor(home: home, env: [:], now: now) { sent = $0; return Data(#"{"billingCycleEnd":"\#(end)","planUsage":{"totalPercentUsed":37.5}}"#.utf8) })
        XCTAssertNotNil(sent)
        XCTAssertTrue(r.exact)
        XCTAssertEqual(r.worstLeft, 62.5)
        XCTAssertEqual(r.week?.resetsAt, Date(timeIntervalSince1970: Double(end) / 1000))
    }
    func testCursorExpiredTokenNeverSent() throws {
        try cursorDB(token: jwt(exp: now.addingTimeInterval(-60)))
        let r = try XCTUnwrap(cursor(home: home, env: [:], now: now) { _ in XCTFail("token must not be sent"); return nil })
        XCTAssertFalse(r.exact)
        XCTAssertTrue(r.note?.contains("expired") == true)
    }
    func testCursorGarbageResponseIsNoData() throws {
        try cursorDB(token: jwt(exp: now.addingTimeInterval(3600)))
        let r = try XCTUnwrap(cursor(home: home, env: [:], now: now) { _ in Data("{}".utf8) })
        XCTAssertFalse(r.exact)
        XCTAssertNil(r.worstLeft)
    }
}

// MARK: Copilot
extension CollectorsTests {
    func testCopilotParsesQuotasAndSkipsUnlimited() throws {
        let json = #"""
        {"copilot_plan":"individual","quota_reset_date_utc":"2027-02-01T00:00:00.000Z","quota_snapshots":{
         "chat":{"percent_remaining":98.8,"unlimited":false,"has_quota":true},
         "completions":{"percent_remaining":27.9,"unlimited":false,"has_quota":true},
         "premium_interactions":{"percent_remaining":0.0,"unlimited":false,"has_quota":false}}}
        """#
        let r = try XCTUnwrap(copilot(home: home, now: now) { Data(json.utf8) })
        XCTAssertTrue(r.exact)
        XCTAssertEqual(r.plan, "individual")
        XCTAssertEqual([r.fiveLabel, r.weekLabel], ["completions", "chat"])   // tightest first; premium has no quota
        XCTAssertEqual(try XCTUnwrap(r.worstLeft), 27.9, accuracy: 0.001)
    }
    func testCopilotUnavailableOrGarbageIsNil() {
        XCTAssertNil(parseCopilotUsage(Data("{}".utf8), now: now))
        XCTAssertNil(parseCopilotUsage(Data(#"{"quota_reset_date_utc":"2027-02-01T00:00:00.000Z","quota_snapshots":{}}"#.utf8), now: now))
    }
}

// MARK: Grok
extension CollectorsTests {
    func testGrokParsesWeeklyPercent() throws {
        let reset = Int(now.timeIntervalSince1970) + 86_400
        let r = try XCTUnwrap(grok(home: home, now: now) { Data(#"{"status":"ok","usedPercent":40,"period":"weekly","resetsAt":\#(reset),"partialFailure":null,"plan":"Free"}"#.utf8) })
        XCTAssertTrue(r.exact)
        XCTAssertEqual(r.plan, "Free")
        XCTAssertEqual(r.worstLeft, 60)
        XCTAssertEqual(r.weekLabel, "7d")
        XCTAssertEqual(r.week?.resetsAt, Date(timeIntervalSince1970: Double(reset)))
    }
    func testGrokRejectsAnythingThatIsNotExactlyOk() {
        for bad in [#"{"status":"error","usedPercent":10}"#, #"{"status":"ok","usedPercent":140}"#,
                    #"{"status":"ok","usedPercent":10,"partialFailure":"x"}"#, #"{"status":"ok"}"#, "not json"] {
            XCTAssertNil(parseGrokUsage(Data(bad.utf8), now: now), bad)
        }
    }
    func testGrokHiddenWhenNotInstalled() { XCTAssertNil(grok(home: home, now: now)) }

    func testBestRowNeedsTwoExactRowsAndRoomToSpare() {
        func row(_ agent: String, five: Double, week: Double = 90, exact: Bool = true) -> Row {
            Row(agent: agent, exact: exact, five: Win(left: five, resetsAt: nil, idle: false),
                week: Win(left: week, resetsAt: nil, idle: false), asOf: Date())
        }
        // Judged by the tightest window: B has more in 5h but less in 7d.
        XCTAssertEqual(bestRow([row("A", five: 60), row("B", five: 95, week: 20)])?.agent, "A")
        XCTAssertNil(bestRow([row("A", five: 60)]))
        XCTAssertNil(bestRow([row("A", five: 60), row("B", five: 80, exact: false)]))
        XCTAssertNil(bestRow([row("A", five: 15), row("B", five: 10)]))
    }
}
