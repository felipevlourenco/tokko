import Foundation
import TokkoShared
import WidgetKit

/// The exact, visible agents as the widget shows them: the menu bar's agent first, then by least left.
func widgetSnapshot(_ rows: [Row], used: Bool = false, pinned: String? = nil, hidden: Set<String> = [],
                    low: Double = lowLeft, now: Date) -> WidgetSnapshot {
    let shown = sortRows(rows.filter { $0.worstLeft != nil && !hidden.contains($0.agent) })
    let first = menuBarRow(shown, pinned: pinned)?.agent
    let ordered = shown.filter { $0.agent == first } + shown.filter { $0.agent != first }
    let agents = ordered.compactMap { row -> WidgetSnapshot.Agent? in
        let windows = [(row.fiveLabel, row.five), (row.weekLabel, row.week)].compactMap { label, window in
            window.flatMap { window in window.left.map { (label: label, window: window, left: $0) } }
        }
        guard let tight = windows.indices.min(by: { windows[$0].left < windows[$1].left }) else { return nil }
        return WidgetSnapshot.Agent(name: row.agent, windows: windows.map { label, window, left in
            // Whole minutes and whole percents: jitter must not count as a change, which costs a redraw.
            let reset = window.idle ? nil : window.resetsAt.map {
                Date(timeIntervalSince1970: ($0.timeIntervalSince1970 / 60).rounded() * 60)
            }
            return WidgetSnapshot.Window(
                label: label, percent: used ? fmtUsed(left) : fmtPct(left),
                fill: (used ? (100 - left).rounded() : left.rounded(.down)) / 100,
                level: left <= low ? .low : left <= 40 ? .warn : .ok, resetsAt: reset)
        }, tight: tight)
    }
    return WidgetSnapshot(agents: agents, used: used, updatedAt: now)
}

/// Writes the snapshot for the widget and asks macOS to redraw it when what it shows has changed.
/// Does nothing without a bundled widget (`swift run`, tests).
@MainActor
final class WidgetShare {
    private let file = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(WidgetSnapshot.path)
    private let bundled = Bundle.main.builtInPlugInsURL.map {
        FileManager.default.fileExists(atPath: $0.appendingPathComponent("TokkoWidget.appex").path)
    } ?? false
    private var last: WidgetSnapshot?

    func publish(_ snapshot: WidgetSnapshot) {
        guard bundled else { return }
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(snapshot).write(to: file, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        } catch {
            return NSLog("Tokko: could not write the widget snapshot: %@", "\(error)")
        }
        if snapshot.agents != last?.agents || snapshot.used != last?.used { WidgetCenter.shared.reloadAllTimelines() }
        last = snapshot
    }
}
