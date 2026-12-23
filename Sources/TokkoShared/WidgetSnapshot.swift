import Foundation

/// What the app hands the widget. The widget only displays it: no log reading, network or credentials there.
public struct WidgetSnapshot: Codable, Equatable {
    public enum Level: String, Codable { case ok, warn, low }

    public struct Window: Codable, Equatable {
        public var label: String      // "5h", "7d", or an agent's own name for it
        public var percent: String    // "19%"
        public var fill: Double       // bar, 0...1
        public var level: Level
        public var resetsAt: Date?

        public init(label: String, percent: String, fill: Double, level: Level, resetsAt: Date?) {
            self.label = label; self.percent = percent; self.fill = fill; self.level = level; self.resetsAt = resetsAt
        }
    }

    public struct Agent: Codable, Equatable, Identifiable {
        public var name: String
        public var windows: [Window]  // never empty
        public var tight: Int         // index of the window with the least left
        public var id: String { name }

        public init(name: String, windows: [Window], tight: Int) {
            self.name = name; self.windows = windows; self.tight = tight
        }
    }

    public var agents: [Agent]        // the menu bar's agent first
    public var used: Bool             // percentages are "used" rather than "left"
    public var updatedAt: Date

    public init(agents: [Agent], used: Bool, updatedAt: Date) {
        self.agents = agents; self.used = used; self.updatedAt = updatedAt
    }

    /// Where the file lives, under the user's real home. The widget's sandbox may read only this folder
    /// (see the entitlement in scripts/build-app.sh).
    public static let path = "Library/Application Support/Tokko/widget/widget.json"

    /// The app rewrites the file every 30 s while it runs, so an old one means it is not running.
    public static let staleAfter: TimeInterval = 45 * 60

    public func isStale(at date: Date) -> Bool { date.timeIntervalSince(updatedAt) >= Self.staleAfter }
}
