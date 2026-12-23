import Foundation
import SQLite3

// Cursor keeps quota on its servers. This is the one collector that uses the network and a stored login:
// it reads Cursor's own access token (read-only) and makes ONE HTTPS call to api2.cursor.sh. The token is never
// logged, stored elsewhere or sent to any other host. It is never refreshed here (a refresh could sign Cursor out):
// when it has expired the row says so. The endpoint is undocumented and may change; parse failure => "no data" row.

let cursorUsageURL = URL(string: "https://api2.cursor.sh/aiserver.v1.DashboardService/GetCurrentPeriodUsage")!

func cursorDBURL(home: URL) -> URL {
    home.appendingPathComponent("Library/Application Support/Cursor/User/globalStorage/state.vscdb")
}

/// Cursor's access token from its local database, or nil.
func cursorToken(db: URL) -> String? {
    var h: OpaquePointer?
    guard sqlite3_open_v2(db.path, &h, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { sqlite3_close(h); return nil }
    defer { sqlite3_close(h) }
    var st: OpaquePointer?
    guard sqlite3_prepare_v2(h, "SELECT value FROM ItemTable WHERE key='cursorAuth/accessToken'", -1, &st, nil) == SQLITE_OK else { return nil }
    defer { sqlite3_finalize(st) }
    guard sqlite3_step(st) == SQLITE_ROW, let c = sqlite3_column_text(st, 0) else { return nil }
    let s = String(cString: c)
    return s.isEmpty ? nil : s
}

/// JWT expiry (the payload is not secret; the signature is never checked here).
func jwtExpiry(_ token: String) -> Date? {
    let parts = token.split(separator: ".")
    guard parts.count == 3 else { return nil }
    var b = parts[1].replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
    b += String(repeating: "=", count: (4 - b.count % 4) % 4)
    guard let d = Data(base64Encoded: b), let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return nil }
    return epoch(o["exp"])
}

/// Response of GetCurrentPeriodUsage -> 7-day style window. totalPercentUsed is % of included usage used.
func parseCursorUsage(_ data: Data, now: Date) -> Row? {
    guard let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let plan = o["planUsage"] as? [String: Any], let used = (plan["totalPercentUsed"] as? NSNumber)?.doubleValue,
          let endMs = (o["billingCycleEnd"] as? String).flatMap(Double.init) ?? (o["billingCycleEnd"] as? NSNumber)?.doubleValue,
          let end = epoch(NSNumber(value: endMs)) else { return nil }
    // Without the cycle's start its length is unknown, and there is no run-out forecast.
    let start = (o["billingCycleStart"] as? String).flatMap(Double.init) ?? (o["billingCycleStart"] as? NSNumber)?.doubleValue
    let length = start.flatMap { epoch(NSNumber(value: $0)) }.map { end.timeIntervalSince($0) }
    return Row(agent: "Cursor", exact: true, week: makeWin(Lim(used: used, resetsAt: end), now: now, length: length), asOf: now)
}

private let cursorLock = NSLock()
nonisolated(unsafe) private var cursorCache: (at: Date, row: Row)?

/// % of context used by the chat updated most recently, if within `contextAge`. Selects only the two numbers.
func cursorContext(db: URL, now: Date) -> Double? {
    // Parsing every chat is not free: skip it while Cursor is not writing to its database.
    let touched = [db.path, db.path + "-wal"].compactMap { try? FileManager.default.attributesOfItem(atPath: $0)[.modificationDate] as? Date }
    guard let last = touched.max(), now.timeIntervalSince(last) < contextAge else { return nil }
    var h: OpaquePointer?
    guard sqlite3_open_v2(db.path, &h, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { sqlite3_close(h); return nil }
    defer { sqlite3_close(h) }
    let sql = """
        SELECT json_extract(value, '$.contextUsagePercent'), json_extract(value, '$.lastUpdatedAt') FROM cursorDiskKV
        WHERE key >= 'composerData:' AND key < 'composerData;' AND json_valid(value)
          AND json_extract(value, '$.contextUsagePercent') IS NOT NULL ORDER BY 2 DESC LIMIT 1
        """
    var st: OpaquePointer?
    guard sqlite3_prepare_v2(h, sql, -1, &st, nil) == SQLITE_OK else { return nil }
    defer { sqlite3_finalize(st) }
    guard sqlite3_step(st) == SQLITE_ROW, let at = epoch(NSNumber(value: sqlite3_column_double(st, 1))),
          now.timeIntervalSince(at) < contextAge else { return nil }
    return max(0, min(100, sqlite3_column_double(st, 0)))
}

/// nil when Cursor was never used here. The context is read every time, the quota is cached.
func cursor(home: URL, env: [String: String], now: Date, fetch: ((String) -> Data?)? = nil) -> Row? {
    guard var row = cursorQuota(home: home, now: now, fetch: fetch) else { return nil }
    row.context = cursorContext(db: cursorDBURL(home: home), now: now)
    return row
}

/// Cached 5 min so the 30 s poll does not hit the server each time.
private func cursorQuota(home: URL, now: Date, fetch: ((String) -> Data?)?) -> Row? {
    let db = cursorDBURL(home: home)
    guard FileManager.default.fileExists(atPath: db.path) else { return nil }
    cursorLock.lock(); defer { cursorLock.unlock() }
    if fetch == nil, let c = cursorCache, now.timeIntervalSince(c.at) < 300 { return c.row }
    var row = Row(agent: "Cursor", asOf: now)
    guard let token = cursorToken(db: db) else { row.note = "no Cursor login found, sign in to Cursor"; return row }
    if let exp = jwtExpiry(token), exp <= now { row.note = "Cursor login expired, open Cursor once to refresh it"; return row }
    guard let data = (fetch ?? cursorFetch)(token) else { row.note = "Cursor usage unavailable (offline, or login expired)"; return row }
    row = parseCursorUsage(data, now: now) ?? { var r = row; r.note = "Cursor usage unreadable (API changed?)"; return r }()
    if fetch == nil && row.exact { cursorCache = (now, row) }
    return row
}

func cursorFetch(_ token: String) -> Data? {
    var req = URLRequest(url: cursorUsageURL, timeoutInterval: 8)
    req.httpMethod = "POST"
    req.httpBody = Data("{}".utf8)
    req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
    req.setValue("application/json", forHTTPHeaderField: "Content-Type")
    req.setValue("1", forHTTPHeaderField: "Connect-Protocol-Version")
    var out: Data?
    let sem = DispatchSemaphore(value: 0)
    URLSession.shared.dataTask(with: req) { d, r, _ in
        if (r as? HTTPURLResponse)?.statusCode == 200 { out = d }
        sem.signal()
    }.resume()
    _ = sem.wait(timeout: .now() + 10)
    return out
}
