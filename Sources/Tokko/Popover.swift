import AppKit
import Charts
import ServiceManagement
import SwiftUI

enum Agent: String, CaseIterable {
    case claude = "Claude Code"
    case codex = "Codex"
    case grok = "Grok"
    case gemini = "Gemini CLI"
}

/// Each agent's logo file, plus the symbol and tint used when there is none. Shared by the popover and the menu bar.
func agentStyle(_ name: String) -> (logo: String?, symbol: String, tint: Color) {
    switch Agent(rawValue: name) {
    case .claude: ("claude", "asterisk", .orange)
    case .codex: ("openai", "terminal", .teal)
    case .grok: ("grok", "circle.slash", .purple)
    case .gemini: ("gemini", "sparkles", .blue)
    case nil where name == "Cursor": ("cursor", "cursorarrow", .indigo)
    case nil where name == "Copilot": ("github-copilot", "chevron.left.forwardslash.chevron.right", .indigo)
    case nil: (nil, "questionmark", .indigo)
    }
}

/// The logo from the app bundle (build-app.sh copies it from docs/assets/icons); nil under `swift run` and in tests.
/// Claude and Gemini keep their colours. The black logos are templates, so they follow light and dark mode.
func agentLogo(_ name: String) -> NSImage? {
    guard let file = agentStyle(name).logo, let url = Bundle.main.url(forResource: file, withExtension: "svg"),
          let image = NSImage(contentsOf: url) else { return nil }
    image.isTemplate = !["claude", "gemini"].contains(file)
    return image
}

struct AgentEntry: Identifiable {
    let name: String
    let reading: Row?

    var id: String { name }

    static func roster(readings: [Row], hidden: Set<String> = []) -> [Self] {
        let byName = Dictionary(readings.map { ($0.agent, $0) }, uniquingKeysWith: { first, _ in first })
        let known = Agent.allCases.map { Self(name: $0.rawValue, reading: byName[$0.rawValue]) }
        let otherNames = Set(byName.keys).subtracting(known.map(\.name)).sorted()
        return (known + otherNames.map { Self(name: $0, reading: byName[$0]) }).filter { !hidden.contains($0.name) }
    }
}

struct PopoverView: View {
    let rows: [Row]
    let updatedAt: Date?
    var isRefreshing = false
    var refresh: (() -> Void)? = nil
    var showUsed = false
    var hidden: Set<String> = []
    var showQuit = true
    var scrolls = true
    var history: [UsageSample] = []
    var showHistory = true
    var showContext = true

    var body: some View {
        let agents = AgentEntry.roster(readings: rows, hidden: hidden)
        VStack(spacing: 0) {
            header
                .padding(.bottom, 10)
            if let best = bestRow(agents.compactMap(\.reading)), let left = best.worstLeft {
                Text("Use \(best.agent): \(showUsed ? "\(fmtUsed(left)) used" : "\(fmtPct(left)) left")")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 2)
                    .padding(.bottom, 9)
            }
            Divider()
            if scrolls && agents.count > 4 {
                ScrollView {
                    agentList(agents)
                }
                .frame(height: 410)
            } else {
                agentList(agents)
            }
            Divider()
            footer
                .padding(.top, 9)
        }
        .padding(14)
        .frame(width: 384)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var header: some View {
        HStack(spacing: 8) {
            // The bundle's AppIcon; `swift run` has no bundle and shows the generic one.
            Image(nsImage: NSApplication.shared.applicationIconImage)
                .resizable()
                .frame(width: 27, height: 27)
                .accessibilityHidden(true)
            Text("Tokko")
                .font(.system(size: 17, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
            Spacer()
            if let refresh {
                Button(action: refresh) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 12, weight: .medium))
                        .frame(width: 20, height: 18)
                }
                .buttonStyle(.bordered)
                .disabled(isRefreshing)
                .accessibilityLabel("Refresh usage")
                .help("Refresh usage")
            }
        }
        .padding(.horizontal, 2)
    }

    private func agentList(_ agents: [AgentEntry]) -> some View {
        VStack(spacing: 0) {
            if agents.isEmpty {
                Text("All agents are hidden. Right-click the menu bar icon, then Settings.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 12)
            }
            ForEach(agents) { agent in
                if agent.id != agents.first?.id {
                    Divider().padding(.leading, 35)
                }
                AgentView(entry: agent, updatedAt: updatedAt, showUsed: showUsed, history: history, showHistory: showHistory, showContext: showContext)
                    .padding(.vertical, 9)
            }
        }
        .padding(.horizontal, 2)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var footer: some View {
        HStack {
            Text(updateStatus)
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
            Spacer()
            if showQuit {
                LoginToggle()
                Button("Quit") { NSApplication.shared.terminate(nil) }
                    .controlSize(.small)
                    .keyboardShortcut("q")
            }
        }
        .padding(.horizontal, 2)
    }

    private var updateStatus: String {
        if isRefreshing || updatedAt == nil { return "Reading usage…" }
        return updatedAt.map { "Updated " + $0.formatted(date: .omitted, time: .standard) } ?? ""
    }
}

/// "Open at login" via SMAppService (the app's own login item; also visible in System Settings → Login Items).
private struct LoginToggle: View {
    @State private var enabled = SMAppService.mainApp.status == .enabled

    var body: some View {
        Toggle("Open at login", isOn: Binding(get: { enabled }, set: set))
            .toggleStyle(.checkbox)
            .controlSize(.small)
            .font(.caption)
            .onAppear { enabled = SMAppService.mainApp.status == .enabled }
    }

    private func set(_ on: Bool) {
        // Fails when not running as an .app bundle (e.g. `swift run`); the checkbox then snaps back.
        try? on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
        enabled = SMAppService.mainApp.status == .enabled
    }
}

private struct AgentView: View {
    let entry: AgentEntry
    let updatedAt: Date?
    var showUsed = false
    var history: [UsageSample] = []
    var showHistory = true
    var showContext = true
    @State private var setupMessage: String?
    @State private var expanded = false

    private var agent: Agent? { Agent(rawValue: entry.name) }

    /// A click on the card opens its history, when there is a quota to chart.
    private var canExpand: Bool {
        guard showHistory, let row = entry.reading, row.exact else { return false }
        return chartedWindow(row) != nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if canExpand {
                // The header is a real button, for the keyboard and VoiceOver.
                Button { expanded.toggle() } label: { header.contentShape(Rectangle()) }
                    .buttonStyle(.plain)
                    .accessibilityValue(expanded ? "History shown" : "History hidden")
            } else {
                header
            }
            if let row = entry.reading, let updatedAt {
                if row.five != nil || row.week != nil {
                    windows(row, now: updatedAt)
                }
                if showContext, let used = row.context {
                    contextGauge(used)
                }
                if canExpand && expanded {
                    chart(row, now: updatedAt)
                }
                if row.tokens != nil || row.exact {
                    metadata(row, now: updatedAt)
                }
                if let note = row.note {
                    Text(note)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.leading, 35)
                }
                if agent == .claude && !row.exact {
                    setup
                        .padding(.leading, 35)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture { if canExpand { expanded.toggle() } }
    }

    private var header: some View {
        HStack(spacing: 8) {
            icon
            Text(entry.name)
                .font(.system(size: 13, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
            if let plan = entry.reading?.plan {
                Text(plan.capitalized)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            if let left = entry.reading?.worstLeft {
                if left <= lowLeft {
                    Image(systemName: "exclamationmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(.red)
                        .accessibilityHidden(true)
                }
                Text(showUsed ? "\(fmtUsed(left)) used" : "\(fmtPct(left)) left")
                    .font(.system(size: 14, weight: .semibold))
                    .monospacedDigit()
                    .help(showUsed ? "Highest usage across this agent’s windows" : "Lowest remaining quota across this agent’s windows")
            } else {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if showHistory {   // the space is kept on every card, so the numbers stay aligned
                Image(systemName: expanded ? "chevron.down" : "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 10)
                    .opacity(canExpand ? 1 : 0)
                    .accessibilityHidden(true)
            }
        }
    }

    private var status: String {
        if let row = entry.reading {
            return row.tokens != nil || row.five != nil || row.week != nil ? "Usage only" : "No data"
        }
        return updatedAt == nil ? "Reading…" : "No local data"
    }

    private var icon: some View {
        let style = agentStyle(entry.name)
        let logo = agentLogo(entry.name)
        let monochrome = logo?.isTemplate == true
        return Group {
            if let logo {
                Image(nsImage: logo).resizable().aspectRatio(contentMode: .fit).frame(width: 16, height: 16)
            } else {
                Image(systemName: style.symbol).font(.system(size: 12, weight: .semibold))
            }
        }
        .foregroundStyle(monochrome ? Color.primary : style.tint)
        .frame(width: 27, height: 27)
        .background(monochrome ? Color.primary.opacity(0.08) : style.tint.opacity(0.17), in: RoundedRectangle(cornerRadius: 7))
        .accessibilityHidden(true)
    }

    /// Fills as the session's context does, whatever the quota bars are set to show.
    private func contextGauge(_ used: Double) -> some View {
        let left = 100 - used
        return HStack(spacing: 8) {
            Text("Session context").fixedSize()
            GeometryReader { geometry in
                Capsule()
                    .fill(.primary.opacity(0.12))
                    .overlay(alignment: .leading) {
                        Capsule()
                            .fill(left <= lowLeft ? Color.red : left <= 40 ? Color.orange : Color.green)
                            .frame(width: geometry.size.width * used / 100)
                    }
            }
            .frame(height: 5)
            .accessibilityHidden(true)
            Text("\(Int(used.rounded()))% full").monospacedDigit().fixedSize()
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
        .padding(.leading, 35)
        .help("How full the most recently active session’s context window is")
    }

    @ViewBuilder private func chart(_ row: Row, now: Date) -> some View {
        if let (label, points) = chartPoints(history, for: row, now: now), let first = points.first, let last = points.last {
            let value = { (left: Double) in showUsed ? 100 - left : left }
            HStack(spacing: 8) {
                Text(label == "7d" ? "Last 7 days" : "\(label), last 7 days").fixedSize().accessibilityHidden(true)
                Chart(points, id: \.at) { point in
                    LineMark(x: .value("Time", point.at), y: .value(showUsed ? "% used" : "% left", value(point.left)))
                }
                .chartXScale(domain: now.addingTimeInterval(-sevenDays)...now)
                .chartYScale(domain: 0...100)
                .chartXAxis(.hidden)
                .chartYAxis(.hidden)
                .chartPlotStyle { $0.background(Color.primary.opacity(0.05)) }
                .frame(height: 24)
                .accessibilityLabel("\(label) over the last 7 days, from \(Int(value(first.left)))% to \(Int(value(last.left)))% \(showUsed ? "used" : "left")")
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
            .padding(.leading, 35)
        } else {
            Text("History appears after 6 hours of data.")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .padding(.leading, 35)
        }
    }

    private func windows(_ row: Row, now: Date) -> some View {
        Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 4) {
            if let five = row.five {
                windowMeter(label: row.fiveLabel, window: five, now: now)
                forecast(five, asOf: row.asOf, now: now)
            }
            if let week = row.week {
                windowMeter(label: row.weekLabel, window: week, now: now)
                forecast(week, asOf: row.asOf, now: now)
            }
        }
        .padding(.leading, 35)
    }

    /// Outside a GridRow, so it spans the whole width under its window.
    @ViewBuilder private func forecast(_ window: Win, asOf: Date, now: Date) -> some View {
        if let out = runsOutIn(window, asOf: asOf, now: now) {
            HStack(spacing: 4) {
                Image(systemName: "flame.fill").foregroundStyle(.orange).accessibilityHidden(true)
                Text("At this pace, out in \(fmtDuration(out))").foregroundStyle(.secondary)
            }
            .font(.caption2)
            .monospacedDigit()
            .help("Based on the average pace since this window started")
        }
    }

    private func windowMeter(label: String, window: Win, now: Date) -> some View {
        GridRow {
            Text(label)
                .foregroundStyle(.secondary)
                .fixedSize()
                .accessibilityLabel("\(label) window")

            GeometryReader { geometry in
                Capsule()
                    .fill(.primary.opacity(0.12))
                    .overlay(alignment: .leading) {
                        if let left = window.left {
                            // Colour always follows how much budget is left; the fill follows the chosen reading.
                            let shown = showUsed ? 100 - left : left
                            Capsule()
                                .fill(left <= lowLeft ? Color.red : left <= 40 ? Color.orange : Color.green)
                                .frame(width: geometry.size.width * min(1, max(0, shown / 100)))
                        }
                    }
            }
            .frame(height: 5)
            .accessibilityHidden(true)

            Text(window.left.map { showUsed ? fmtUsed($0) : fmtPct($0) } ?? "—")
                .fontWeight(.semibold)
                .monospacedDigit()
                .fixedSize()
                .frame(minWidth: 34, alignment: .trailing)
                .accessibilityLabel(window.left.map { showUsed ? "\(fmtUsed($0)) used" : "\(fmtPct($0)) left" } ?? "Quota unavailable")

            reset(window, now: now)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .fixedSize()
                .frame(minWidth: 83, alignment: .trailing)
        }
        .font(.caption)
    }

    @ViewBuilder private func reset(_ window: Win, now: Date) -> some View {
        if window.idle {
            Text("Idle").help("A new window starts with your next message")
        } else if let date = window.resetsAt {
            let duration = fmtDuration(date.timeIntervalSince(now))
            let prefix = window.left == nil ? "Est. reset in" : "Resets in"
            Text("\(prefix) \(duration)").help(date.formatted(date: .abbreviated, time: .shortened))
        } else {
            Text("Reset unavailable")
        }
    }

    private func metadata(_ row: Row, now: Date) -> some View {
        HStack {
            if let tokens = row.tokens {
                Text("\(fmtTokens(tokens)) fresh tokens")
                    .help("Fresh tokens exclude cache reads")
            }
            Spacer(minLength: 0)
            if row.exact {
                let age = now.timeIntervalSince(row.asOf)
                Text(age < 60 ? "Sampled just now" : "Sampled \(fmtDuration(age)) ago")
                    .help(row.asOf.formatted(date: .abbreviated, time: .standard))
            }
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
        .monospacedDigit()
        .padding(.leading, 35)
    }

    @ViewBuilder private var setup: some View {
        if let setupMessage {
            Text(setupMessage)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            Button("Enable exact %") {
                setupMessage = enableClaudeHook()
                    ?? "Enabled. Send a message in Claude Code (a new session, if one is open), then reopen this."
            }
            .controlSize(.small)
        }
    }
}
