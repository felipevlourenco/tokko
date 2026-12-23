import SwiftUI

public enum WidgetSize { case small, medium, large }

/// The three widget sizes. Here rather than in the extension so that tests can render them.
/// It draws its own margins: the extension turns the system's off.
public struct TokkoWidgetView: View {
    let snapshot: WidgetSnapshot?
    let size: WidgetSize
    let date: Date

    public init(snapshot: WidgetSnapshot?, size: WidgetSize, date: Date) {
        self.snapshot = snapshot; self.size = size; self.date = date
    }

    public var body: some View {
        content.padding(14).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    @ViewBuilder private var content: some View {
        if let snapshot, let first = snapshot.agents.first {
            VStack(alignment: .leading, spacing: 0) {
                switch size {
                case .small: small(first, snapshot)
                case .medium: list(snapshot, limit: 4) { mediumRow($0) }
                case .large: list(snapshot, limit: 5) { largeRow($0) }
                }
            }
            .opacity(snapshot.isStale(at: date) ? 0.6 : 1)
        } else {
            Text("No data.\nOpen Tokko.")
                .font(.callout)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    /// "% left · 11:20", or a warning once the app has stopped writing.
    private func status(_ snapshot: WidgetSnapshot) -> String {
        let time = snapshot.updatedAt.formatted(date: .omitted, time: .shortened)
        return snapshot.isStale(at: date) ? "Old data · \(time)" : "\(snapshot.used ? "used" : "left") · \(time)"
    }

    // MARK: Small: the menu bar's agent, its tightest window large and the other below.

    @ViewBuilder private func small(_ agent: WidgetSnapshot.Agent, _ snapshot: WidgetSnapshot) -> some View {
        let main = agent.windows[min(agent.tight, agent.windows.count - 1)]
        Text(agent.name).font(.headline).lineLimit(1)
        Text(status(snapshot)).font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
        Spacer(minLength: 2)
        Text(main.percent).font(.system(size: 34, weight: .semibold)).monospacedDigit()
        bar(main).padding(.vertical, 3)
        windowLine(main)
        ForEach(agent.windows.filter { $0.label != main.label }, id: \.label) { windowLine($0) }
    }

    // MARK: Medium and large: one block per agent.

    @ViewBuilder private func list(_ snapshot: WidgetSnapshot, limit: Int,
                                   @ViewBuilder row: @escaping (WidgetSnapshot.Agent) -> some View) -> some View {
        let hidden = snapshot.agents.count - limit
        HStack {
            Text("Tokko").font(.system(size: 12, weight: .bold))
            if hidden > 0 { Text("+\(hidden) more").font(.caption2).foregroundStyle(.secondary) }
            Spacer()
            Text(status(snapshot)).font(.caption2).foregroundStyle(.secondary)
        }
        ForEach(snapshot.agents.prefix(limit)) { agent in
            Spacer(minLength: 3)
            row(agent)
        }
        Spacer(minLength: 0)
    }

    private func mediumRow(_ agent: WidgetSnapshot.Agent) -> some View {
        HStack(alignment: .center, spacing: 6) {
            Text(agent.name).font(.system(size: 11, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                .frame(width: 66, alignment: .leading)
            // Always two columns, so agents with one window stay in line.
            ForEach(0..<2, id: \.self) { index in
                VStack(spacing: 2) {
                    if index < agent.windows.count {
                        windowLine(agent.windows[index])
                        bar(agent.windows[index])
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func largeRow(_ agent: WidgetSnapshot.Agent) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(agent.name).font(.system(size: 12, weight: .semibold))
            ForEach(agent.windows, id: \.label) { window in
                HStack(spacing: 8) {
                    Text(window.label).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                        .frame(width: 64, alignment: .leading)
                    bar(window)
                    Text(window.percent).fontWeight(.semibold).monospacedDigit().frame(width: 34, alignment: .trailing)
                    reset(window).frame(width: 62, alignment: .trailing)
                }
                .font(.caption2)
            }
        }
    }

    // MARK: Parts

    /// "5h 35%" on the left, when it resets on the right.
    private func windowLine(_ window: WidgetSnapshot.Window) -> some View {
        HStack(spacing: 3) {
            Text(window.label).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.6)
            Text(window.percent).fontWeight(.semibold).monospacedDigit().fixedSize()
            Spacer(minLength: 0)
            reset(window).fixedSize()
        }
        .font(.caption2)
    }

    /// A clock time within a day, else the weekday. Fixed text: it needs no redraw to stay true.
    @ViewBuilder private func reset(_ window: WidgetSnapshot.Window) -> some View {
        if let at = window.resetsAt, at > date {
            let when = at.timeIntervalSince(date) < 24 * 3600
                ? at.formatted(date: .omitted, time: .shortened)
                : at.formatted(.dateTime.weekday(.abbreviated).day())
            Text("\(Image(systemName: "arrow.clockwise"))\u{2009}\(when)")
                .foregroundStyle(.secondary)
                .accessibilityLabel("Resets \(when)")
        }
    }

    private func bar(_ window: WidgetSnapshot.Window) -> some View {
        GeometryReader { geometry in
            Capsule().fill(.primary.opacity(0.12))
                .overlay(alignment: .leading) {
                    Capsule()
                        .fill(window.level == .low ? Color.red : window.level == .warn ? Color.orange : Color.green)
                        .frame(width: geometry.size.width * min(1, max(0, window.fill)))
                }
        }
        .frame(height: 4)
    }
}
