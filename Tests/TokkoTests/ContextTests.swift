import XCTest
import SQLite3
@testable import Tokko

final class ContextTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private var home: URL!

    override func setUpWithError() throws {
        home = FileManager.default.temporaryDirectory.appendingPathComponent("tokko-context-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: home) }

    private func codexRow(age: TimeInterval) throws -> Row {
        let iso = ISO8601DateFormatter()
        let line = """
        {"timestamp":"\(iso.string(from: now.addingTimeInterval(-age)))","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":9000000},"last_token_usage":{"total_tokens":50000},"model_context_window":200000},"rate_limits":{"limit_id":"codex","primary":{"used_percent":10,"window_minutes":300,"resets_at":\(Int(now.timeIntervalSince1970) + 3600)}}}}
        """
        let file = home.appendingPathComponent(".codex/sessions/rollout-a.jsonl")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try (line + "\n").write(to: file, atomically: true, encoding: .utf8)
        return codex(home: home, env: [:], now: now)
    }

    func testCodexUsesTheLastTurnAndOnlyWhileRecent() throws {
        XCTAssertEqual(try codexRow(age: 60).context, 25)
        XCTAssertNil(try codexRow(age: 3600).context)
        XCTAssertNil(codexContext(["last_token_usage": ["total_tokens": 1]]))   // no window size: no guess
    }

    func testCopilotTakesTheLastMainChatCall() throws {
        let iso = ISO8601DateFormatter()
        func call(_ input: Int, _ kind: String) -> String {
            #"{"type":"session.usage_record","timestamp":"\#(iso.string(from: now.addingTimeInterval(-60)))","data":{"usage":{"inputTokens":\#(input),"maxPromptTokens":200000,"interactionType":"\#(kind)"}}}"#
        }
        let file = home.appendingPathComponent(".copilot/session-state/a/events.jsonl")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try [call(20000, "conversation-agent"), call(50000, "conversation-agent"), call(9000, "conversation-subagent")]
            .joined(separator: "\n").write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.modificationDate: now], ofItemAtPath: file.path)
        XCTAssertEqual(copilotContext(home: home, now: now), 25)
        XCTAssertNil(copilotContext(home: home, now: now.addingTimeInterval(contextAge + 120)))
    }

    func testCursorTakesTheChatUpdatedLast() throws {
        let db = home.appendingPathComponent("state.vscdb"), ms = Int(now.timeIntervalSince1970) * 1000
        var h: OpaquePointer?
        XCTAssertEqual(sqlite3_open(db.path, &h), SQLITE_OK)
        let sql = """
            CREATE TABLE cursorDiskKV (key TEXT PRIMARY KEY, value BLOB);
            INSERT INTO cursorDiskKV VALUES ('composerData:a', '{"contextUsagePercent":90,"lastUpdatedAt":\(ms - 600_000)}'),
              ('composerData:b', '{"contextUsagePercent":14.5,"lastUpdatedAt":\(ms - 60_000)}'), ('composerData:c', 'not json');
            """
        XCTAssertEqual(sqlite3_exec(h, sql, nil, nil, nil), SQLITE_OK)
        sqlite3_close(h)
        try FileManager.default.setAttributes([.modificationDate: now], ofItemAtPath: db.path)
        XCTAssertEqual(cursorContext(db: db, now: now), 14.5)
        XCTAssertNil(cursorContext(db: db, now: now.addingTimeInterval(contextAge)))
    }

    /// Runs the embedded statusline script the way Claude Code does, then reads what it saved.
    func testStatuslineScriptSavesOnlyNumbersThatTheAppReads() throws {
        let script = home.appendingPathComponent("tee.sh")
        try teeScript.write(to: script, atomically: true, encoding: .utf8)
        let p = Process(), input = Pipe()
        p.executableURL = URL(fileURLWithPath: "/bin/bash")
        p.arguments = [script.path]
        p.environment = ["HOME": home.path, "PATH": "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"]
        p.standardInput = input
        try p.run()
        input.fileHandleForWriting.write(Data(#"{"session_id":"secret","context_window":{"used_percentage":42,"context_window_size":200000}}"#.utf8))
        try input.fileHandleForWriting.close()
        p.waitUntilExit()

        let saved = try String(contentsOf: contextURL(home: home), encoding: .utf8)
        XCTAssertFalse(saved.contains("secret"))
        XCTAssertEqual(claudeContext(home: home, now: Date()), 42)
        XCTAssertNil(claudeContext(home: home, now: Date().addingTimeInterval(contextAge + 60)))
    }

    func testRefreshUpdatesAnInstalledScriptButInstallsNothing() throws {
        let script = home.appendingPathComponent("Library/Application Support/Tokko/statusline-tee.sh")
        refreshClaudeHook(home: home)
        XCTAssertFalse(FileManager.default.fileExists(atPath: script.path))

        try FileManager.default.createDirectory(at: script.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "#!/bin/bash\n# old".write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        refreshClaudeHook(home: home)
        XCTAssertEqual(try String(contentsOf: script, encoding: .utf8), teeScript)
        XCTAssertTrue(FileManager.default.isExecutableFile(atPath: script.path))
    }
}
