import Foundation

// GitHub Copilot keeps quota on GitHub's servers. Like Cursor this needs the network: the app asks the `gh` CLI for the
// user's GitHub token (`gh auth token`) and makes ONE call to api.github.com/copilot_internal/user (undocumented, may change).
// The token is never logged or stored, and only ever sent to api.github.com. No `gh`, not signed in, or no Copilot => no card.

let copilotUsageURL = URL(string: "https://api.github.com/copilot_internal/user")!

/// Monthly quotas with a real limit (unlimited ones and entitlement 0 are skipped). Resets on quota_reset_date_utc.
func parseCopilotUsage(_ data: Data, now: Date) -> Row? {
    guard let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let snaps = o["quota_snapshots"] as? [String: Any],
          let reset = (o["quota_reset_date_utc"] as? String).flatMap(isoDate) else { return nil }
    var utc = Calendar(identifier: .gregorian)
    utc.timeZone = TimeZone(identifier: "UTC")!
    let length = utc.date(byAdding: .month, value: -1, to: reset).map { reset.timeIntervalSince($0) }
    // The row has two window slots: keep the two tightest quotas that have a real limit.
    var wins: [(label: String, win: Win)] = []
    for (key, label) in [("chat", "chat"), ("completions", "completions"), ("premium_interactions", "premium")] {
        guard let q = snaps[key] as? [String: Any], q["unlimited"] as? Bool != true, q["has_quota"] as? Bool != false,
              let left = (q["percent_remaining"] as? NSNumber)?.doubleValue else { continue }
        wins.append((label, makeWin(Lim(used: 100 - left, resetsAt: reset), now: now, length: length)))
    }
    wins.sort { ($0.win.left ?? 100) < ($1.win.left ?? 100) }
    guard let first = wins.first else { return nil }
    var row = Row(agent: "Copilot", exact: true, five: first.win, week: wins.dropFirst().first?.win, asOf: now)
    row.fiveLabel = first.label
    row.weekLabel = wins.dropFirst().first?.label ?? "7d"
    if let p = o["copilot_plan"] as? String {
        let clean = String(p.filter { $0.isLetter || $0.isNumber }.prefix(12))
        row.plan = clean.isEmpty ? nil : clean
    }
    return row
}

private let copilotLock = NSLock()
nonisolated(unsafe) private var copilotCache: (at: Date, row: Row)?

/// % of the prompt limit used by the last main-chat call of a Copilot CLI session active within `contextAge`.
/// Chats in editors write no such log.
func copilotContext(home: URL, now: Date) -> Double? {
    let dir = home.appendingPathComponent(".copilot/session-state")
    guard let newest = recentFiles(under: dir, since: now.addingTimeInterval(-contextAge), prefix: "events").first else { return nil }
    var last: (percent: Double, at: Date)?
    forEachJSONLine(newest.url, containing: "session.usage_record") { o in
        guard o["type"] as? String == "session.usage_record", let at = isoDate(o["timestamp"]),
              let u = (o["data"] as? [String: Any])?["usage"] as? [String: Any],
              u["interactionType"] as? String == "conversation-agent",   // not a subagent's or a side call's prompt
              let used = (u["inputTokens"] as? NSNumber)?.doubleValue,
              let limit = (u["maxPromptTokens"] as? NSNumber)?.doubleValue, limit > 0 else { return }
        last = (max(0, min(100, used / limit * 100)), at)
    }
    return last.flatMap { now.timeIntervalSince($0.at) < contextAge ? $0.percent : nil }
}

/// nil when `gh` or Copilot is not available. The context is read every time, the quota is cached.
func copilot(home: URL, now: Date, fetch: (() -> Data?)? = nil) -> Row? {
    guard var row = copilotQuota(now: now, fetch: fetch) else { return nil }
    row.context = copilotContext(home: home, now: now)
    return row
}

/// Cached 5 min (a failed call keeps the last good row).
private func copilotQuota(now: Date, fetch: (() -> Data?)?) -> Row? {
    copilotLock.lock(); defer { copilotLock.unlock() }
    if fetch == nil, let c = copilotCache, now.timeIntervalSince(c.at) < 300 { return c.row }
    guard let data = (fetch ?? copilotFetch)(), let row = parseCopilotUsage(data, now: now) else { return copilotCache?.row }
    if fetch == nil { copilotCache = (now, row) }
    return row
}

func ghToken() -> String? {
    guard let gh = ["/opt/homebrew/bin/gh", "/usr/local/bin/gh", "/usr/bin/gh"].first(where: FileManager.default.isExecutableFile) else { return nil }
    let p = Process(), out = Pipe()
    p.executableURL = URL(fileURLWithPath: gh)
    p.arguments = ["auth", "token"]
    p.standardOutput = out
    p.standardError = FileHandle.nullDevice
    guard (try? p.run()) != nil else { return nil }
    let data = out.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    let t = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    return p.terminationStatus == 0 && !t.isEmpty ? t : nil
}

func copilotFetch() -> Data? {
    guard let token = ghToken() else { return nil }
    var req = URLRequest(url: copilotUsageURL, timeoutInterval: 8)
    req.setValue("token \(token)", forHTTPHeaderField: "Authorization")
    req.setValue("application/json", forHTTPHeaderField: "Accept")
    req.setValue("Tokko", forHTTPHeaderField: "User-Agent")
    var out: Data?
    let sem = DispatchSemaphore(value: 0)
    URLSession.shared.dataTask(with: req) { d, r, _ in
        if (r as? HTTPURLResponse)?.statusCode == 200 { out = d }
        sem.signal()
    }.resume()
    _ = sem.wait(timeout: .now() + 10)
    return out
}
