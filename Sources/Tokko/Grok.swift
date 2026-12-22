import Foundation

// Grok (xAI's Grok Build CLI). Quota lives on xAI's servers, but the CLI reports it itself: `grok usage --json`.
// The CLI owns the login, so Tokko never reads or sends a token. Format (checked against grok 2.0.21):
// {"status":"ok","plan":"Free","usedPercent":0-100,"period":"weekly","resetsAt":"<ISO>","partialFailure":null}.
// Anything that does not match exactly is "no data", never a made-up number.

func parseGrokUsage(_ data: Data, now: Date) -> Row? {
    guard let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          o["status"] as? String == "ok", o["partialFailure"] == nil || o["partialFailure"] is NSNull,
          let used = (o["usedPercent"] as? NSNumber)?.doubleValue, used.isFinite, (0...100).contains(used) else { return nil }
    let reset = epoch(o["resetsAt"]) ?? isoDate(o["resetsAt"])
    let period = String(((o["period"] as? String) ?? "").filter { $0.isLetter }.prefix(10)).lowercased()
    var row: Row
    if let reset {
        row = Row(agent: "Grok", exact: true, week: makeWin(Lim(used: used, resetsAt: reset), now: now, length: period == "weekly" ? sevenDays : nil), asOf: now)
    } else {   // no reset time: still a real percent, shown without a reset
        row = Row(agent: "Grok", exact: true, week: Win(left: 100 - used, resetsAt: nil, idle: false), asOf: now)
    }
    if let plan = o["plan"] as? String {   // letters/digits only, short: CLI text is never shown as-is
        let clean = String(plan.filter { $0.isLetter || $0.isNumber }.prefix(12))
        row.plan = clean.isEmpty ? nil : clean
    }
    row.weekLabel = period == "weekly" ? "7d" : (period.isEmpty ? "usage" : period)
    return row
}

private let grokLock = NSLock()
nonisolated(unsafe) private var grokCache: (at: Date, row: Row)?

/// nil when the `grok` CLI is not installed. Cached 5 min (a failed call keeps the last good row).
func grok(home: URL, now: Date, run: (() -> Data?)? = nil) -> Row? {
    grokLock.lock(); defer { grokLock.unlock() }
    if run == nil, let c = grokCache, now.timeIntervalSince(c.at) < 300 { return c.row }
    guard run != nil || grokBinary(home: home) != nil else { return nil }
    guard let data = (run ?? { grokRun(home: home) })(), let row = parseGrokUsage(data, now: now) else {
        return grokCache?.row ?? Row(agent: "Grok", asOf: now, note: "`grok usage --json` gave no usable data (not signed in, or the CLI changed)")
    }
    if run == nil { grokCache = (now, row) }
    return row
}

func grokBinary(home: URL) -> String? {
    ["/opt/homebrew/bin/grok", "/usr/local/bin/grok", home.path + "/.grok/bin/grok", home.path + "/.local/bin/grok"]
        .first(where: FileManager.default.isExecutableFile)
}

/// Runs `grok usage --json`: closed stdin, 15 s deadline, output capped at 128 KiB.
func grokRun(home: URL) -> Data? {
    guard let bin = grokBinary(home: home) else { return nil }
    let p = Process(), out = Pipe()
    p.executableURL = URL(fileURLWithPath: bin)
    p.arguments = ["usage", "--json"]
    p.standardInput = FileHandle.nullDevice
    p.standardOutput = out
    p.standardError = FileHandle.nullDevice
    let done = DispatchSemaphore(value: 0)
    p.terminationHandler = { _ in done.signal() }
    guard (try? p.run()) != nil else { return nil }
    var data = Data()
    let reader = DispatchQueue(label: "tokko.grok.read")
    reader.async { data = out.fileHandleForReading.readData(ofLength: 128 * 1024) }
    if done.wait(timeout: .now() + 15) == .timedOut { p.terminate(); return nil }
    reader.sync {}
    return p.terminationStatus == 0 ? data : nil
}
