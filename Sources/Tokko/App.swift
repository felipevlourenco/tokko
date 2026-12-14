import SwiftUI
import AppKit

// MARK: - Entry: normal app, or one of two CLI modes used for verification.
//   Tokko --print                  rows as text, then exit
//   Tokko --snapshot <file.png>    popover rendered to a PNG, then exit

@main
enum Entry {
    @MainActor static func main() {
        let args = CommandLine.arguments
        if args.contains("--print") {
            let t0 = Date()
            let rows = collectAll(now: t0)
            print("menu bar: \(titleText(rows))")
            for r in rows {
                print("\n\(r.agent) [\(r.exact ? "exact" : "estimate")]" + (r.plan.map { " plan=\($0)" } ?? "")
                      + (r.worstLeft.map { " worst-left=\(fmtPct($0))" } ?? ""))
                r.lines(now: t0).forEach { print("  " + $0) }
                if let t = r.tokens { print("  (raw fresh tokens: \(t))") }
            }
            print(String(format: "\n(%.0f ms)", Date().timeIntervalSince(t0) * 1000))
        } else if let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count {
            snapshot(to: args[i + 1])
        } else {
            TokkoApp.main()
        }
    }
}

@MainActor
func snapshot(to path: String) {
    let now = Date()
    let view = PopoverView(rows: collectAll(now: now), now: now, showQuit: false)
        .background(Color(nsColor: .windowBackgroundColor))
        .environment(\.colorScheme, .light)
    let r = ImageRenderer(content: view)
    r.scale = 2
    guard let cg = r.cgImage, let png = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]) else {
        FileHandle.standardError.write(Data("snapshot failed\n".utf8)); exit(1)
    }
    do { try png.write(to: URL(fileURLWithPath: path)); print("wrote \(path) (\(cg.width)x\(cg.height))") }
    catch { FileHandle.standardError.write(Data("snapshot failed: \(error)\n".utf8)); exit(1) }
}

// MARK: - App

@MainActor
final class Store: ObservableObject {
    @Published var rows: [Row] = []
    @Published var now = Date()
    private var timer: Timer?

    init() {
        refresh()
        // ponytail: plain 30 s poll; add FSEvents / an offset cache only if one pass takes >1 s.
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    func refresh() {
        Task.detached(priority: .utility) {
            let t = Date()
            let r = collectAll(now: t)
            await MainActor.run { self.rows = r; self.now = t }
        }
    }
}

struct TokkoApp: App {
    @StateObject private var store = Store()

    var body: some Scene {
        MenuBarExtra {
            PopoverView(rows: store.rows, now: store.now, showQuit: true)
                .onAppear { store.refresh() }
        } label: {
            HStack(spacing: 3) {
                Image(systemName: "gauge")
                Text(titleText(store.rows))
            }
        }
        .menuBarExtraStyle(.window)
    }
}

// MARK: - Views

struct PopoverView: View {
    let rows: [Row]
    let now: Date
    let showQuit: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if rows.isEmpty { Text("Reading…").foregroundStyle(.secondary) }
            ForEach(rows, id: \.agent) { CardView(row: $0, now: now) }
            Divider()
            HStack {
                Text("Updated " + now.formatted(.dateTime.hour().minute().second()))
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                if showQuit { Button("Quit") { NSApplication.shared.terminate(nil) }.keyboardShortcut("q") }
            }
        }
        .padding(12)
        .frame(width: 320)
    }
}

struct CardView: View {
    let row: Row
    let now: Date
    @State private var setup: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text(row.agent).font(.headline)
                if let p = row.plan { Text(p).font(.caption).foregroundStyle(.secondary) }
                Spacer()
                Text(row.exact ? "exact" : "estimate")
                    .font(.caption2).padding(.horizontal, 6).padding(.vertical, 1)
                    .background(row.exact ? Color.green.opacity(0.25) : Color.orange.opacity(0.25), in: Capsule())
            }
            if let left = row.worstLeft {
                Text("\(fmtPct(left)) left").font(.system(size: 26, weight: .semibold, design: .rounded)).monospacedDigit()
                Bar(fraction: left / 100, color: left > 40 ? .green : left > 15 ? .orange : .red)
            } else {
                Text("— % left").font(.system(size: 26, weight: .semibold, design: .rounded)).foregroundStyle(.secondary)
            }
            ForEach(row.lines(now: now), id: \.self) { Text($0).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            if row.agent == "Claude Code" && !row.exact {
                if let s = setup { Text(s).font(.caption).foregroundStyle(.secondary) }
                else { Button("Enable exact %") { setup = enableClaudeHook() ?? "Enabled. Send a message in Claude Code (a new session, if one is open), then reopen this." } }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
    }
}

struct Bar: View {
    let fraction: Double
    let color: Color

    var body: some View {
        Capsule().fill(Color.primary.opacity(0.12)).frame(height: 6)
            .overlay(alignment: .leading) {
                GeometryReader { g in Capsule().fill(color).frame(width: max(6, g.size.width * min(1, max(0, fraction)))) }
            }
    }
}
