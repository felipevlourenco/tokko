import Foundation

/// One saved point of an agent's usage: nothing but agent, window, % left and time.
struct UsageSample: Codable, Equatable {
    var agent: String
    var window: String
    var left: Double
    var at: Date
}

/// The window a card charts: the longest one. When both are as long (Copilot), the first, which is the tightest.
func chartedWindow(_ row: Row) -> (label: String, window: Win)? {
    if let week = row.week, row.five == nil || (week.length ?? 0) > (row.five?.length ?? 0) { return (row.weekLabel, week) }
    return row.five.map { (row.fiveLabel, $0) }
}

/// Adds these readings, one point per agent, window and hour (the latest wins), and drops those older than 7 days.
func addSamples(_ rows: [Row], to samples: [UsageSample], now: Date) -> [UsageSample] {
    var out = samples.filter { now.timeIntervalSince($0.at) < sevenDays }
    func hour(_ d: Date) -> Int { Int(d.timeIntervalSince1970 / 3600) }
    for row in rows where row.exact {
        guard let (label, window) = chartedWindow(row), let left = window.left else { continue }
        // An idle window's 100 % is true now, not when the old reading was taken.
        let new = UsageSample(agent: row.agent, window: label, left: left, at: window.idle ? now : row.asOf)
        guard now.timeIntervalSince(new.at) < sevenDays else { continue }
        if let i = out.lastIndex(where: { $0.agent == new.agent && $0.window == label && hour($0.at) == hour(new.at) }) {
            // Same value: keep the old point, so the file is not rewritten on every poll.
            if new.at >= out[i].at && new.left != out[i].left { out[i] = new }
        } else {
            out.append(new)
        }
    }
    return out
}

/// The points to draw on a row's card, oldest first; nil until they span 6 hours.
func chartPoints(_ samples: [UsageSample], for row: Row, now: Date) -> (label: String, points: [UsageSample])? {
    guard row.exact, let label = chartedWindow(row)?.label else { return nil }
    let points = samples.filter { $0.agent == row.agent && $0.window == label && now.timeIntervalSince($0.at) < sevenDays }
        .sorted { $0.at < $1.at }
    guard let first = points.first, let last = points.last, last.at.timeIntervalSince(first.at) >= 6 * 3600 else { return nil }
    return (label, points)
}

func historyURL(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL {
    home.appendingPathComponent("Library/Application Support/Tokko/history.json")
}

/// A missing or unreadable file is an empty history.
func loadHistory(_ url: URL) -> [UsageSample] {
    (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode([UsageSample].self, from: $0) } ?? []
}

/// Readable by this user only. A failed write just leaves the older history.
func saveHistory(_ samples: [UsageSample], to url: URL) {
    try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    guard let data = try? JSONEncoder().encode(samples), (try? data.write(to: url, options: .atomic)) != nil else { return }
    try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
}
