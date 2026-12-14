import Foundation

// Claude's quota lives on Anthropic's servers. Claude Code keeps its OAuth login in the macOS Keychain
// ("Claude Code-credentials"); Tokko reads it through the `security` CLI and makes ONE call to
// api.anthropic.com/api/oauth/usage (undocumented, may change). That covers chat usage too, and needs no statusline hook.
// The token is never logged, stored or refreshed (Claude Code refreshes it), and only ever sent to api.anthropic.com.
// Not signed in to Claude Code, or any mismatch => nil, and the caller falls back to the statusline snapshot, then the estimate.

let claudeUsageURL = URL(string: "https://api.anthropic.com/api/oauth/usage")!

/// Windows from the usage response. nil unless at least one window has a usable percent and reset time.
func parseClaudeUsage(_ data: Data) -> (five: Lim?, week: Lim?)? {
    guard let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
    func lim(_ k: String) -> Lim? {
        guard let w = o[k] as? [String: Any],
              let used = ((w["utilization_precise"] ?? w["utilization"]) as? NSNumber)?.doubleValue,
              used.isFinite, (0...100).contains(used), let reset = isoDate(w["resets_at"]) else { return nil }
        return Lim(used: used, resetsAt: reset)
    }
    let r = (five: lim("five_hour"), week: lim("seven_day"))
    return r.five == nil && r.week == nil ? nil : r
}

private let claudeOAuthLock = NSLock()
nonisolated(unsafe) private var claudeOAuthCache: (at: Date, data: Data)?

/// nil when there is no Claude Code login or the call fails. Cached 5 min.
func claudeOAuth(now: Date) -> Data? {
    claudeOAuthLock.lock(); defer { claudeOAuthLock.unlock() }
    if let c = claudeOAuthCache, now.timeIntervalSince(c.at) < 300 { return c.data }
    guard let data = claudeOAuthFetch() else { return nil }
    claudeOAuthCache = (now, data)
    return data
}

func claudeKeychainToken() -> String? {
    let p = Process(), out = Pipe()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/security")
    p.arguments = ["find-generic-password", "-s", "Claude Code-credentials", "-w"]
    p.standardOutput = out
    p.standardError = FileHandle.nullDevice
    guard (try? p.run()) != nil else { return nil }
    let data = out.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    guard p.terminationStatus == 0,
          let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let t = (o["claudeAiOauth"] as? [String: Any])?["accessToken"] as? String, !t.isEmpty else { return nil }
    return t
}

func claudeOAuthFetch() -> Data? {
    guard let token = claudeKeychainToken() else { return nil }
    var req = URLRequest(url: claudeUsageURL, timeoutInterval: 8)
    req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
    req.setValue("oauth-2025-04-20", forHTTPHeaderField: "anthropic-beta")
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
