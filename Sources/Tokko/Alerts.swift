import Foundation
import UserNotifications

/// The levels offered in Settings, in % left, lowest first.
let lowLevels: [Double] = [10, 15, 25]
/// % left at which a window counts as low (the popover's bar turns red at the same point).
var lowLeft: Double { UserDefaults.standard.object(forKey: "lowLeft") as? Double ?? 15 }

/// A window forecast to run out sooner than this gets its own warning.
let runOutWarning: TimeInterval = 3600

struct Notice: Equatable {
    var id: String
    var title: String
    var body: String
}

/// Which notifications a new reading calls for. `warned` maps "agent|window" to the reset time
/// (epoch seconds, 0 = unknown) of the window already warned about, so each one is announced once.
func notices(_ rows: [Row], warned: inout [String: Double], used: Bool = false, low: Double = lowLeft, now: Date) -> [Notice] {
    var out: [Notice] = []
    for row in rows where row.exact {
        for (label, window) in [(row.fiveLabel, row.five), (row.weekLabel, row.week)] {
            guard let window, let left = window.left else { continue }
            let key = "\(row.agent)|\(label)"
            let reset = window.resetsAt?.timeIntervalSince1970 ?? 0
            // A quiet session has no "current pace", so an old reading never warns.
            if let eta = runsOutIn(window, asOf: row.asOf, now: now), eta <= runOutWarning,
               now.timeIntervalSince(row.asOf) < contextAge,
               warned["\(key)|runout"].map({ reset > $0 + 600 }) ?? true {
                warned["\(key)|runout"] = reset
                var body = "At this pace the \(label) window is empty in \(fmtDuration(eta))."
                if let date = window.resetsAt { body += " Resets in \(fmtDuration(date.timeIntervalSince(now)))." }
                out.append(Notice(id: "\(key)|runout", title: "\(row.agent) will run out soon", body: body))
            }
            let previous = warned[key]
            // A clearly later reset time means this is a different window (10 min absorbs jitter).
            let isNewWindow = previous.map { $0 > 0 && reset > $0 + 600 } ?? false

            if left <= low && !window.idle {
                guard previous == nil || isNewWindow else { continue }
                warned[key] = reset
                var body = "\(used ? "\(fmtUsed(left)) used" : "\(fmtPct(left)) left") in the \(label) window."
                if let date = window.resetsAt { body += " Resets in \(fmtDuration(date.timeIntervalSince(now)))." }
                out.append(Notice(id: key, title: "\(row.agent) is running low", body: body))
            } else if let previous {
                // Before the reset time, a higher number can just be an older fallback source: stay quiet.
                let over = window.idle || isNewWindow
                    // With no reset time, only a level above every choice counts: changing the setting is not a reset.
                    || (previous > 0 ? now.timeIntervalSince1970 >= previous : left > lowLevels.last!)
                guard over else { continue }
                warned[key] = nil
                out.append(Notice(id: key, title: "\(row.agent) has reset", body: "The \(label) window is available again."))
            }
        }
    }
    return out
}

/// Posts the notices. Does nothing outside an .app bundle (`swift run`), where UNUserNotificationCenter traps.
@MainActor
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    private let defaults = UserDefaults.standard
    private let center = Bundle.main.bundleIdentifier == nil ? nil : UNUserNotificationCenter.current()

    override init() {
        super.init()
        center?.delegate = self
    }

    /// macOS asks the user only the first time.
    func authorize() {
        Task { _ = try? await center?.requestAuthorization(options: [.alert, .sound]) }
    }

    func check(_ rows: [Row], settings: Settings, now: Date) {
        guard settings.notify else { return defaults.removeObject(forKey: "warnedWindows") }
        var warned = (defaults.dictionary(forKey: "warnedWindows") as? [String: Double] ?? [:])
            .filter { settings.isShown(String($0.key.prefix { $0 != "|" })) }
        let new = notices(rows, warned: &warned, used: settings.showUsed, now: now)
        defaults.set(warned, forKey: "warnedWindows")
        for notice in new { post(notice) }
    }

    private func post(_ notice: Notice) {
        guard let center else { return }
        Task {
            // Waits for the permission answer if it is still pending; a denial is silently respected.
            guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return }
            let content = UNMutableNotificationContent()
            content.title = notice.title
            content.body = notice.body
            content.sound = .default
            try? await center.add(UNNotificationRequest(identifier: notice.id, content: content, trigger: nil))
        }
    }

    // Without this, macOS drops the banner while Tokko is the active app (popover or Settings open).
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}
