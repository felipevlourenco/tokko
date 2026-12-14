import XCTest
@testable import Tokko

final class SetupTests: XCTestCase {
    func testWrapsExistingStatusLineOnceAndBacksUp() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("tokko-setup-\(UUID().uuidString)")
        let cl = home.appendingPathComponent(".claude")
        try FileManager.default.createDirectory(at: cl, withIntermediateDirectories: true)
        let f = cl.appendingPathComponent("settings.json")
        try #"{"model":"x","statusLine":{"type":"command","command":"echo it's"}}"#.write(to: f, atomically: true, encoding: .utf8)
        XCTAssertNil(enableClaudeHook(home: home))
        let cmd1 = try cmd(f)
        XCTAssertTrue(cmd1.contains("statusline-tee.sh") && cmd1.hasSuffix(#"'echo it'\''s'"#))
        XCTAssertNil(enableClaudeHook(home: home))
        XCTAssertEqual(try cmd(f), cmd1)  // idempotent
        XCTAssertTrue(FileManager.default.fileExists(atPath: f.path + ".tokko-backup"))
    }
    func cmd(_ f: URL) throws -> String {
        let o = try JSONSerialization.jsonObject(with: Data(contentsOf: f)) as! [String: Any]
        return (o["statusLine"] as! [String: Any])["command"] as! String
    }
}
