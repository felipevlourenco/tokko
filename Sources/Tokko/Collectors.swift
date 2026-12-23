import Foundation

// Pure data layer: reads local agent logs, returns Rows. Every function takes `now`, `home` and `env`
// so tests can inject them. No network or credential store here (those live in the Cursor/Copilot/Grok/ClaudeOAuth files, injected). Only numeric fields of logs are read.

// MARK: - Model

/// One rate-limit window. `left` is % left (nil = unknown, i.e. an estimate). `idle` = its reset time has passed.
struct Win: Equatable {
    var left: Double?
    var resetsAt: Date?
    var idle: Bool
    var length: TimeInterval? = nil   // how long the whole window lasts, when the agent says
}

/// Seconds until the window runs out at its average pace up to `asOf` (when `left` was read).
/// nil unless that comes before the reset, or in the first tenth of a window, where the pace means little.
func runsOutIn(_ w: Win, asOf: Date, now: Date) -> TimeInterval? {
    guard !w.idle, let left = w.left, left > 0, left < 100, let reset = w.resetsAt, let length = w.length else { return nil }
    let elapsed = length - reset.timeIntervalSince(asOf)
    guard elapsed >= length / 10 else { return nil }
    let out = left * elapsed / (100 - left) - now.timeIntervalSince(asOf)
    return out > 0 && out < reset.timeIntervalSince(now) ? out : nil
}

struct Row: Equatable {
    var agent: String
    var plan: String? = nil
    var exact = false          // true = percent comes straight from the agent, false = estimate / no data
    var five: Win? = nil
    var week: Win? = nil
    var tokens: Int? = nil     // "fresh" tokens in the current window (cache reads excluded)
    var asOf: Date
    var note: String? = nil
    var fiveLabel = "5h"       // display names, for agents whose windows are not 5 h / 7 d (e.g. Copilot's monthly quotas)
    var weekLabel = "7d"
    var context: Double? = nil   // % of the context window the recently active session has filled

    /// Lowest % left over this row's windows; nil unless exact.
    var worstLeft: Double? { exact ? [five?.left, week?.left].compactMap { $0 }.min() : nil }
}

let fiveHours: TimeInterval = 5 * 3600
let sevenDays: TimeInterval = 7 * 86400
let contextAge: TimeInterval = 30 * 60   // a session quiet for longer is not "current"
let lookBack: TimeInterval = 10 * 3600   // ponytail: 10 h = 2 windows; unbroken activity longer than that mis-places the block start

// MARK: - Formatting

func fmtTokens(_ n: Int) -> String {
    if n >= 1_000_000 { return String(format: "%.1fM", Double(n) / 1e6) }
    if n >= 100_000 { return "\(n / 1000)k" }
    if n >= 1_000 { return String(format: "%.1fk", Double(n) / 1e3) }
    return "\(n)"
}

func fmtDuration(_ s: TimeInterval) -> String {
    let m = Int(max(0, s) / 60)
    if m < 1 { return "<1m" }
    if m < 60 { return "\(m)m" }
    if m < 1440 { return "\(m / 60)h \(m % 60)m" }
    return "\(m / 1440)d \((m % 1440) / 60)h"
}

/// Whole percent, rounded down: never promise more budget than there is.
func fmtPct(_ left: Double) -> String { "\(Int(max(0, min(100, left)).rounded(.down)))%" }

func fmtClock(_ d: Date, weekday: Bool) -> String {
    weekday ? d.formatted(.dateTime.weekday(.abbreviated).hour().minute()) : d.formatted(date: .omitted, time: .shortened)
}

extension Row {
    /// Text lines shown under the headline (popover and --print share this).
    func lines(now: Date) -> [String] {
        var out: [String] = []
        for (label, w) in [(fiveLabel, five), (weekLabel, week)] {
            guard let w else { continue }
            let est = w.left == nil ? " (estimated)" : ""
            if w.idle {
                out.append("\(label) window\(est): idle" + (w.left != nil ? ", 100% left" : "") + ", new window starts with your next message")
                continue
            }
            let reset = w.resetsAt.map { "resets in \(fmtDuration($0.timeIntervalSince(now))) (at \(fmtClock($0, weekday: label != "5h")))" } ?? ""
            out.append("\(label) window\(est): " + (w.left.map { "\(fmtPct($0)) left, " } ?? "") + reset)
            if let s = runsOutIn(w, asOf: asOf, now: now) { out.append("at this pace, out in \(fmtDuration(s))") }
        }
        if let t = tokens { out.append("Fresh tokens this window: \(fmtTokens(t))") }
        if let c = context { out.append("Session context: \(Int(c.rounded()))% full") }
        let age = now.timeIntervalSince(asOf)
        if age > 120 { out.append("as of \(fmtDuration(age)) ago") }
        if let n = note { out.append(n) }
        return out
    }
}

/// Worst (lowest % left) exact rows first, then the rest.
func sortRows(_ rows: [Row]) -> [Row] {
    rows.sorted { a, b in
        switch (a.worstLeft, b.worstLeft) {
        case let (x?, y?): return x != y ? x < y : a.agent < b.agent
        case (_?, nil): return true
        case (nil, _?): return false
        default: return a.agent < b.agent
        }
    }
}

/// The agent to switch to: the one whose tightest window has the most left.
/// nil without two exact readings to compare, or when even that one is low.
func bestRow(_ rows: [Row], low: Double = lowLeft) -> Row? {
    let exact = rows.filter { $0.worstLeft != nil }
    guard exact.count >= 2, let best = sortRows(exact).last, best.worstLeft! > low else { return nil }
    return best
}

/// The row the menu bar shows: the `pinned` agent, else (also when it has no exact row) the one with the least left.
func menuBarRow(_ rows: [Row], pinned: String? = nil) -> Row? {
    let exact = rows.filter { $0.worstLeft != nil }
    return exact.first { $0.agent == pinned } ?? sortRows(exact).first
}

/// Menu bar text: that row's lowest % left (or, with `used`, % used), "—" when no row is exact.
func titleText(_ rows: [Row], used: Bool = false, pinned: String? = nil) -> String {
    menuBarRow(rows, pinned: pinned)?.worstLeft.map { used ? fmtUsed($0) : fmtPct($0) } ?? "—"
}

// MARK: - File helpers

private let isoFrac: ISO8601DateFormatter = { let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f }()
private let isoPlain = ISO8601DateFormatter()

func isoDate(_ v: Any?) -> Date? {
    guard let s = v as? String else { return nil }
    return isoFrac.date(from: s) ?? isoPlain.date(from: s)
}

func int(_ v: Any?) -> Int { (v as? NSNumber)?.intValue ?? 0 }

/// Epoch seconds (tolerates milliseconds).
func epoch(_ v: Any?) -> Date? {
    guard let n = (v as? NSNumber)?.doubleValue, n > 0 else { return nil }
    return Date(timeIntervalSince1970: n > 1e11 ? n / 1000 : n)
}

func tilde(_ url: URL, home: URL) -> String {
    url.path.hasPrefix(home.path) ? "~" + url.path.dropFirst(home.path.count) : url.path
}

/// Calls `body` with the parsed JSON object of each line of `url` that contains `needle`. Bad lines are skipped.
func forEachJSONLine(_ url: URL, containing needle: String, _ body: ([String: Any]) -> Void) {
    guard let data = try? Data(contentsOf: url, options: .alwaysMapped) else { return }
    let n = Array(needle.utf8)
    data.withUnsafeBytes { (buf: UnsafeRawBufferPointer) in
        guard let base = buf.baseAddress else { return }
        var s = 0
        while s < buf.count {
            let e = memchr(base + s, 0x0A, buf.count - s).map { base.distance(to: UnsafeRawPointer($0)) } ?? buf.count
            if e > s, memmem(base + s, e - s, n, n.count) != nil,
               let o = try? JSONSerialization.jsonObject(with: Data(bytes: base + s, count: e - s)) as? [String: Any] {
                body(o)
            }
            s = e + 1
        }
    }
}

/// `*.jsonl` files under `dir` modified at or after `cutoff`, newest first. `prefix` filters on file name.
// ponytail: walks the whole tree and stats every file; add a date-folder skip if a pass ever takes >1 s.
func recentFiles(under dir: URL, since cutoff: Date, prefix: String = "", exts: Set<String> = ["jsonl"]) -> [(url: URL, mtime: Date)] {
    let keys: [URLResourceKey] = [.contentModificationDateKey, .isRegularFileKey]
    guard let it = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: keys) else { return [] }
    var out: [(URL, Date)] = []
    for case let u as URL in it where exts.contains(u.pathExtension) && u.lastPathComponent.hasPrefix(prefix) {
        guard let v = try? u.resourceValues(forKeys: Set(keys)), v.isRegularFile == true,
              let m = v.contentModificationDate, m >= cutoff else { continue }
        out.append((u, m))
    }
    return out.sorted { $0.1 > $1.1 }
}

// MARK: - Codex

struct Lim { var used: Double; var resetsAt: Date }

func codexFresh(_ u: [String: Any]) -> Int { max(0, int(u["input_tokens"]) - int(u["cached_input_tokens"])) + int(u["output_tokens"]) }

/// % of the context window in use after a turn: that turn's total tokens over the model's window.
func codexContext(_ info: Any?) -> Double? {
    guard let info = info as? [String: Any], let size = (info["model_context_window"] as? NSNumber)?.doubleValue, size > 0,
          let used = ((info["last_token_usage"] as? [String: Any])?["total_tokens"] as? NSNumber)?.doubleValue else { return nil }
    return max(0, min(100, used / size * 100))
}

func makeWin(_ l: Lim, now: Date, length: TimeInterval? = nil) -> Win {
    l.resetsAt <= now ? Win(left: 100, resetsAt: l.resetsAt, idle: true, length: length)
                      : Win(left: max(0, min(100, 100 - l.used)), resetsAt: l.resetsAt, idle: false, length: length)
}

/// Fresh tokens since `start`: per file, the growth of the cumulative `total_token_usage` (repeats count 0, drops clamp to 0).
func codexTokens(files: [(url: URL, mtime: Date)], since start: Date, now: Date) -> Int {
    var total = 0
    for f in files where f.mtime >= start {
        var prev = 0
        forEachJSONLine(f.url, containing: "token_count") { o in
            guard let p = o["payload"] as? [String: Any], p["type"] as? String == "token_count",
                  let u = (p["info"] as? [String: Any])?["total_token_usage"] as? [String: Any],
                  let ts = isoDate(o["timestamp"]) else { return }
            let cur = codexFresh(u)
            if ts >= start && ts <= now { total += max(0, cur - prev) }
            prev = cur
        }
    }
    return total
}

func codex(home: URL, env: [String: String], now: Date) -> Row {
    let base = env["CODEX_HOME"].flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0) } ?? home.appendingPathComponent(".codex")
    let dir = base.appendingPathComponent("sessions")
    var row = Row(agent: Agent.codex.rawValue, asOf: now)
    guard FileManager.default.fileExists(atPath: dir.path) else {
        row.note = "no Codex sessions found in \(tilde(dir, home: home))"
        return row
    }
    let files = recentFiles(under: dir, since: .distantPast, prefix: "rollout-")

    // Newest account-level rate_limits: last such event of the most recently modified file that has one.
    var found: (rl: [String: Any], at: Date)?
    var context: (percent: Double, at: Date)?
    for f in files.prefix(30) where found == nil {
        forEachJSONLine(f.url, containing: "rate_limits") { o in
            guard let p = o["payload"] as? [String: Any], p["type"] as? String == "token_count",
                  let rl = p["rate_limits"] as? [String: Any], let ts = isoDate(o["timestamp"]) else { return }
            if let c = codexContext(p["info"]), context.map({ ts >= $0.at }) ?? true { context = (c, ts) }
            let id = rl["limit_id"] as? String
            guard id == nil || id == "codex" else { return }
            if found == nil || ts >= found!.at { found = (rl, ts) }
        }
    }
    guard let (rl, at) = found else {
        row.note = "no rate-limit data in Codex sessions (\(files.count) files checked)"
        return row
    }

    // Classify windows by length, not by primary/secondary slot.
    var five: (Lim, Int)?, week: (Lim, Int)?
    for key in ["primary", "secondary"] {
        guard let w = rl[key] as? [String: Any], let used = (w["used_percent"] as? NSNumber)?.doubleValue,
              let reset = epoch(w["resets_at"]) else { continue }
        let mins = int(w["window_minutes"])
        let entry = (Lim(used: used, resetsAt: reset), mins)
        if mins > 0 && mins <= 300 { if five == nil { five = entry } } else if week == nil { week = entry }
    }
    guard five != nil || week != nil else {
        row.note = "rate-limit data unreadable (schema changed?)"
        return row
    }
    row.exact = true
    row.asOf = at
    if let c = context, now.timeIntervalSince(c.at) < contextAge { row.context = c.percent }
    func win(_ e: (Lim, Int)) -> Win { makeWin(e.0, now: now, length: e.1 > 0 ? Double(e.1) * 60 : nil) }
    row.five = five.map(win)
    row.week = week.map(win)
    if let p = rl["plan_type"] as? String {   // only letters/digits, short: log text is never shown as-is
        let clean = String(p.filter { $0.isLetter || $0.isNumber }.prefix(12))
        row.plan = clean.isEmpty ? nil : clean
    }
    if let (lim, mins) = five ?? week {
        let start = lim.resetsAt.addingTimeInterval(-Double(max(mins, 1)) * 60)
        row.tokens = lim.resetsAt <= now ? nil : codexTokens(files: files, since: start, now: now)
    }
    return row
}

// MARK: - Claude

struct Ev { var ts: Date; var tokens: Int }

func claudeFresh(_ u: [String: Any]) -> Int { int(u["input_tokens"]) + int(u["output_tokens"]) + int(u["cache_creation_input_tokens"]) }

/// Deduped assistant usage events (by message.id + requestId, globally) in the last `lookBack`. Streaming repeats keep the largest count.
func claudeEvents(projects: [URL], now: Date) -> [Ev] {
    var byKey: [String: Ev] = [:]
    var anon = 0
    for dir in projects {
        for f in recentFiles(under: dir, since: now.addingTimeInterval(-lookBack)) {
            forEachJSONLine(f.url, containing: "\"usage\"") { o in
                guard o["type"] as? String == "assistant", let m = o["message"] as? [String: Any],
                      let u = m["usage"] as? [String: Any], let ts = isoDate(o["timestamp"]), ts <= now else { return }
                var key: String
                if let id = m["id"] as? String, let rq = o["requestId"] as? String, !id.isEmpty, !rq.isEmpty { key = id + "|" + rq }
                else { anon += 1; key = "line-\(anon)" }
                let ev = Ev(ts: ts, tokens: claudeFresh(u))
                if let old = byKey[key] { byKey[key] = Ev(ts: min(old.ts, ev.ts), tokens: max(old.tokens, ev.tokens)) } else { byKey[key] = ev }
            }
        }
    }
    return Array(byKey.values)
}

/// ccusage-style 5 h block: starts at the first event (floored to the UTC hour), ends 5 h later;
/// a new block starts when an event is at/after the end or ≥5 h after the previous event. Nil when no block is active.
func activeBlock(_ events: [Ev], now: Date) -> (start: Date, end: Date, tokens: Int)? {
    var cur: (start: Date, end: Date, last: Date, tokens: Int)?
    for e in events.sorted(by: { $0.ts < $1.ts }) {
        if let c = cur, e.ts < c.end, e.ts.timeIntervalSince(c.last) < fiveHours {
            cur = (c.start, c.end, e.ts, c.tokens + e.tokens)
        } else {
            let s = Date(timeIntervalSince1970: (e.ts.timeIntervalSince1970 / 3600).rounded(.down) * 3600)
            cur = (s, s.addingTimeInterval(fiveHours), e.ts, e.tokens)
        }
    }
    guard let c = cur, now < c.end else { return nil }
    return (c.start, c.end, c.tokens)
}

/// Snapshot written by scripts/claude-statusline-tee.sh.
struct Tee { var five: Lim?; var week: Lim?; var writtenAt: Date }

func parseTee(_ data: Data, fallbackTime: Date) -> Tee? {
    guard let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let rl = o["rate_limits"] as? [String: Any] else { return nil }
    func lim(_ k: String) -> Lim? {
        guard let w = rl[k] as? [String: Any], let used = (w["used_percentage"] as? NSNumber)?.doubleValue,
              let reset = epoch(w["resets_at"]) else { return nil }
        return Lim(used: used, resetsAt: reset)
    }
    let t = Tee(five: lim("five_hour"), week: lim("seven_day"), writtenAt: epoch(o["written_at"]) ?? fallbackTime)
    return t.five == nil && t.week == nil ? nil : t
}

func teeURL(home: URL) -> URL {
    home.appendingPathComponent("Library/Application Support/Tokko/claude-rate-limits.json")
}

func contextURL(home: URL) -> URL {
    home.appendingPathComponent("Library/Application Support/Tokko/claude-context.json")
}

/// The statusline snapshot's % of context used, while it is recent.
func claudeContext(home: URL, now: Date) -> Double? {
    guard let data = try? Data(contentsOf: contextURL(home: home)),
          let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let used = (o["used_percentage"] as? NSNumber)?.doubleValue,
          let at = epoch(o["written_at"]), now.timeIntervalSince(at) < contextAge else { return nil }
    return max(0, min(100, used))
}

/// `live`: raw Claude usage response (see ClaudeOAuth.swift). nil = not asked (tests), or no login. Source order: live, statusline snapshot, estimate.
func claude(home: URL, env: [String: String], now: Date, live: (() -> Data?)? = nil) -> Row {
    var roots = (env["CLAUDE_CONFIG_DIR"] ?? "").split(separator: ",").map { URL(fileURLWithPath: $0.trimmingCharacters(in: .whitespaces)) }
    if roots.isEmpty { roots = [home.appendingPathComponent(".claude")] }
    let xdg = home.appendingPathComponent(".config/claude")
    if FileManager.default.fileExists(atPath: xdg.path) && !roots.contains(xdg) { roots.append(xdg) }
    let projects = roots.map { $0.appendingPathComponent("projects") }.filter { FileManager.default.fileExists(atPath: $0.path) }

    let teeFile = teeURL(home: home)
    let tee = (try? Data(contentsOf: teeFile)).flatMap {
        parseTee($0, fallbackTime: (try? teeFile.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? now)
    }
    let api = live?().flatMap(parseClaudeUsage)
    if projects.isEmpty && tee == nil && api == nil {
        return Row(agent: Agent.claude.rawValue, asOf: now, note: "no Claude Code data found in \(tilde(roots[0].appendingPathComponent("projects"), home: home))")
    }
    let events = claudeEvents(projects: projects, now: now)

    // Exact path: statusline snapshot. Stale if its 5 h window ended and transcripts show later activity (the hook stopped running).
    var staleTee = false
    if let t = tee, let f = t.five, f.resetsAt <= now, events.contains(where: { $0.ts > f.resetsAt.addingTimeInterval(60) }) { staleTee = true }
    let exactSrc: (five: Lim?, week: Lim?, at: Date)? = api.map { ($0.five, $0.week, now) } ?? tee.flatMap { staleTee ? nil : ($0.five, $0.week, $0.writtenAt) }
    if let t = exactSrc {
        var row = Row(agent: Agent.claude.rawValue, exact: true, five: t.five.map { makeWin($0, now: now, length: fiveHours) }, week: t.week.map { makeWin($0, now: now, length: sevenDays) }, asOf: t.at)
        if let f = t.five, f.resetsAt > now {
            let start = f.resetsAt.addingTimeInterval(-fiveHours)
            row.tokens = events.filter { $0.ts >= start }.reduce(0) { $0 + $1.tokens }
        }
        row.context = claudeContext(home: home, now: now)
        return row
    }

    // Estimate path: tokens in the estimated block, no percent.
    var row = Row(agent: Agent.claude.rawValue, asOf: now,
                  note: staleTee ? "exact % is stale (statusline snapshot is older than your latest activity), see README" : "exact % off, see README")
    if let b = activeBlock(events, now: now) {
        row.five = Win(left: nil, resetsAt: b.end, idle: false)
        row.tokens = b.tokens
    } else {
        row.five = Win(left: nil, resetsAt: nil, idle: true)
    }
    row.context = claudeContext(home: home, now: now)
    return row
}

// MARK: - Gemini CLI

/// Gemini CLI saves no quota %, only per-message token counts in ~/.gemini/tmp/<project>/chats/session-*.json(l).
/// So this row is always an estimate: tokens and requests in the last 24 h. nil when Gemini CLI was never used.
/// Schema from third-party docs (not Google's): messages[] of {id, timestamp, type:"gemini", tokens:{input,output,cached,thoughts}}.
/// Cached tokens are a subset of input; thoughts bill as output.
func gemini(home: URL, env: [String: String], now: Date) -> Row? {
    let root = home.appendingPathComponent(".gemini/tmp")
    guard FileManager.default.fileExists(atPath: root.path) else { return nil }
    let since = now.addingTimeInterval(-24 * 3600)
    var seen = Set<String>(), tokens = 0, calls = 0, last: Date?
    func add(_ m: [String: Any], _ file: String) {
        guard m["type"] as? String == "gemini", let t = m["tokens"] as? [String: Any],
              let ts = isoDate(m["timestamp"]), ts >= since, ts <= now else { return }
        if let id = m["id"] as? String, !seen.insert(file + id).inserted { return }   // JSONL may repeat a message as it updates
        tokens += max(0, int(t["input"]) - int(t["cached"])) + int(t["output"]) + int(t["thoughts"])
        calls += 1
        last = max(last ?? ts, ts)
    }
    for f in recentFiles(under: root, since: since, prefix: "session-", exts: ["json", "jsonl"]) {
        if let data = try? Data(contentsOf: f.url), let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let msgs = o["messages"] as? [[String: Any]] {
            msgs.forEach { add($0, f.url.path) }
        } else {
            forEachJSONLine(f.url, containing: "\"gemini\"") { add($0, f.url.path) }
        }
    }
    return Row(agent: Agent.gemini.rawValue, tokens: tokens, asOf: last ?? now,
               note: "last 24 h: \(calls) request\(calls == 1 ? "" : "s"). Gemini CLI saves no quota %, so no % left")
}

// MARK: - All agents

/// Agents in `hidden` are skipped entirely: no files read, no network call.
func collectAll(now: Date = Date(), env: [String: String] = ProcessInfo.processInfo.environment, hidden: Set<String> = []) -> [Row] {
    let home = URL(fileURLWithPath: env["HOME"] ?? NSHomeDirectory())
    let collectors: [(String, () -> Row?)] = [
        ("Claude Code", { claude(home: home, env: env, now: now, live: { claudeOAuth(now: now) }) }),
        ("Codex", { codex(home: home, env: env, now: now) }),
        ("Gemini CLI", { gemini(home: home, env: env, now: now) }),
        ("Cursor", { cursor(home: home, env: env, now: now) }),
        ("Copilot", { copilot(home: home, now: now) }),
        ("Grok", { grok(home: home, now: now) }),
    ]
    return sortRows(collectors.filter { !hidden.contains($0.0) }.compactMap { $0.1() })
}
