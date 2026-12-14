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
    let view = PopoverView(rows: collectAll(now: now), updatedAt: now, showQuit: false, scrolls: false)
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
    struct Reading {
        let rows: [Row]
        let updatedAt: Date
    }

    @Published private(set) var reading: Reading?
    @Published private(set) var isRefreshing = false
    private var timer: Timer?

    init() {
        refresh()
        // ponytail: plain 30 s poll; add FSEvents / an offset cache only if one pass takes >1 s.
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    func refresh() {
        guard !isRefreshing else { return }
        isRefreshing = true
        let collection = Task.detached(priority: .utility) {
            let now = Date()
            return Reading(rows: collectAll(now: now), updatedAt: now)
        }
        Task {
            reading = await collection.value
            isRefreshing = false
        }
    }
}

struct TokkoApp: App {
    @StateObject private var store = Store()
    private let updates = Updates()

    var body: some Scene {
        MenuBarExtra {
            PopoverView(
                rows: store.reading?.rows ?? [],
                updatedAt: store.reading?.updatedAt,
                isRefreshing: store.isRefreshing,
                refresh: store.refresh,
                checkForUpdates: updates.map { u in { u.checkForUpdates() } }
            )
            .onAppear { store.refresh() }
        } label: {
            HStack(spacing: 3) {
                Image(systemName: "gauge")
                Text(titleText(store.reading?.rows ?? []))
            }
        }
        .menuBarExtraStyle(.window)
    }
}
