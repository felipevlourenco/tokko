import Foundation

/// Every agent Tokko can track, by the name its rows carry.
let trackableAgents = ["Claude Code", "Codex", "Gemini CLI", "Cursor", "Copilot", "Grok"]

/// User preferences, kept in UserDefaults. `showUsed` flips every "% left" to "% used" (bars included).
/// `hidden` agents are not collected at all (no log reads, no network) and not shown.
@MainActor
final class Settings: ObservableObject {
    private let defaults: UserDefaults

    @Published var showUsed: Bool { didSet { defaults.set(showUsed, forKey: "showUsed") } }
    @Published var hidden: Set<String> { didSet { defaults.set(hidden.sorted(), forKey: "hiddenAgents") } }

    @Published var notify: Bool { didSet { defaults.set(notify, forKey: "notify") } }

    /// One of `lowLevels`; read everywhere else as `lowLeft`.
    @Published var lowLevel: Double { didSet { defaults.set(lowLevel, forKey: "lowLeft") } }

    /// Agent the menu bar always shows; nil = whichever has the least left.
    @Published var pinned: String? { didSet { defaults.set(pinned, forKey: "pinnedAgent") } }

    /// Off = no usage history is saved, and none is kept.
    @Published var historyChart: Bool { didSet { defaults.set(historyChart, forKey: "historyChart") } }

    @Published var contextGauge: Bool { didSet { defaults.set(contextGauge, forKey: "contextGauge") } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        showUsed = defaults.bool(forKey: "showUsed")
        notify = defaults.object(forKey: "notify") as? Bool ?? true
        lowLevel = defaults.object(forKey: "lowLeft") as? Double ?? 15
        hidden = Set(defaults.stringArray(forKey: "hiddenAgents") ?? [])
        pinned = defaults.string(forKey: "pinnedAgent")
        historyChart = defaults.object(forKey: "historyChart") as? Bool ?? true
        contextGauge = defaults.object(forKey: "contextGauge") as? Bool ?? true
    }

    func isShown(_ agent: String) -> Bool { !hidden.contains(agent) }
    func setShown(_ agent: String, _ on: Bool) { if on { hidden.remove(agent) } else { hidden.insert(agent) } }
}

/// Whole percent used for a window with `left` % left. Nearest, to match what Claude's own usage page shows.
func fmtUsed(_ left: Double) -> String { "\(Int((100 - max(0, min(100, left))).rounded()))%" }
