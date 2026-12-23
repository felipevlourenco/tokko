import SwiftUI
import AppKit
import Combine

// MARK: - Entry: normal app, or one of two CLI modes used for verification.
//   Tokko --print                  rows as text, then exit
//   Tokko --snapshot <file.png> [--used]   popover rendered to a PNG, then exit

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
            snapshot(to: args[i + 1], used: args.contains("--used"))
        } else {
            let app = NSApplication.shared
            let delegate = AppDelegate()
            app.delegate = delegate
            app.setActivationPolicy(.accessory)
            app.run()
        }
    }
}

@MainActor
func snapshot(to path: String, used: Bool = false) {
    let now = Date()
    let view = PopoverView(rows: collectAll(now: now), updatedAt: now, showUsed: used, showQuit: false, scrolls: false,
                           history: loadHistory(historyURL()))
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
    @Published private(set) var history = loadHistory(historyURL())
    private let settings: Settings
    private var timer: Timer?
    private var hiddenWatch: AnyCancellable?
    private let notifier = Notifier()
    private var notifyWatch: AnyCancellable?
    private var historyWatch: AnyCancellable?

    init(settings: Settings) {
        self.settings = settings
        // Asks for permission at launch, and again when the setting is turned on.
        notifyWatch = settings.$notify.removeDuplicates().sink { [notifier] on in
            if on { Task { @MainActor in notifier.authorize() } }
        }
        historyWatch = settings.$historyChart.removeDuplicates().sink { [weak self] on in
            if !on { Task { @MainActor in self?.forgetHistory() } }
        }
        refresh()
        // ponytail: plain 30 s poll; add FSEvents / an offset cache only if one pass takes >1 s.
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        // Hiding or un-hiding an agent changes what is collected: re-read right away.
        hiddenWatch = settings.$hidden.dropFirst().removeDuplicates().sink { [weak self] _ in
            Task { @MainActor in self?.refresh(force: true) }
        }
    }

    func refresh(force: Bool = false) {
        guard force || !isRefreshing else { return }
        isRefreshing = true
        let hidden = settings.hidden
        let collection = Task.detached(priority: .utility) {
            let now = Date()
            return Reading(rows: collectAll(now: now, hidden: hidden), updatedAt: now)
        }
        Task {
            let r = await collection.value
            if hidden == settings.hidden {   // else a newer pass is in flight
                if settings.historyChart { record(r) }
                reading = r
                notifier.check(r.rows, settings: settings, now: r.updatedAt)
            }
            isRefreshing = false
        }
    }

    private func record(_ reading: Reading) {
        let samples = addSamples(reading.rows, to: history, now: reading.updatedAt)
        guard samples != history else { return }
        history = samples
        saveHistory(samples, to: historyURL())
    }

    private func forgetHistory() {
        history = []
        try? FileManager.default.removeItem(at: historyURL())
    }
}

/// What the popover shows: reads the store and the settings, so flipping a setting redraws at once.
struct PopoverRoot: View {
    @ObservedObject var store: Store
    @ObservedObject var settings: Settings

    var body: some View {
        PopoverView(
            rows: store.reading?.rows ?? [],
            updatedAt: store.reading?.updatedAt,
            isRefreshing: store.isRefreshing,
            refresh: { store.refresh() },
            showUsed: settings.showUsed,
            hidden: settings.hidden,
            history: store.history,
            showHistory: settings.historyChart,
            showContext: settings.contextGauge
        )
    }
}

/// The agent's logo, which says whose number it is (its symbol if the logo is missing); the gauge while there is none.
/// Always a template: menu bar icons are drawn in the menu bar's own colour.
func menuBarImage(_ agent: String?) -> NSImage? {
    guard let agent, let logo = agentLogo(agent) else {
        return NSImage(systemSymbolName: agent.map { agentStyle($0).symbol } ?? "gauge", accessibilityDescription: agent ?? "Tokko")
    }
    let scale = 16 / max(logo.size.width, logo.size.height)
    logo.size = NSSize(width: logo.size.width * scale, height: logo.size.height * scale)
    logo.isTemplate = true
    logo.accessibilityDescription = agent
    return logo
}

/// Menu bar item: left click toggles the popover, right click opens the Settings / Quit menu.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let settings = Settings()
    private lazy var store = Store(settings: settings)
    private let updates = Updates()
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    private var settingsWindow: NSWindow?
    private var titleWatch: AnyCancellable?
    private let widget = WidgetShare()

    func applicationDidFinishLaunching(_ notification: Notification) {
        refreshClaudeHook()
        let host = NSHostingController(rootView: PopoverRoot(store: store, settings: settings))
        host.sizingOptions = [.preferredContentSize]
        popover.contentViewController = host
        popover.behavior = .transient

        if let b = item.button {
            b.imagePosition = .imageLeading
            b.target = self
            b.action = #selector(clicked)
            b.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        titleWatch = Publishers.CombineLatest3(store.$reading, settings.$showUsed, settings.$pinned)
            .receive(on: RunLoop.main)
            .sink { [weak self] reading, used, pinned in
                let rows = reading?.rows ?? []
                let agent = menuBarRow(rows, pinned: pinned)?.agent
                self?.item.button?.image = menuBarImage(agent)
                self?.item.button?.toolTip = agent ?? "Tokko"
                self?.item.button?.title = " " + titleText(rows, used: used, pinned: pinned)
                if let self, let reading {
                    self.widget.publish(widgetSnapshot(rows, used: used, pinned: pinned, hidden: self.settings.hidden, now: reading.updatedAt))
                }
            }
    }

    @objc private func clicked() {
        if NSApp.currentEvent?.type == .rightMouseUp { showMenu() } else { togglePopover() }
    }

    private func togglePopover() {
        guard let b = item.button else { return }
        if popover.isShown { popover.performClose(nil); return }
        store.refresh()
        popover.show(relativeTo: b.bounds, of: b, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    private func showMenu() {
        popover.performClose(nil)
        let menu = NSMenu()
        menu.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: ",").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Tokko", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu
        item.button?.performClick(nil)   // shows the menu under the icon
        item.menu = nil                  // so the next left click reaches `clicked` again
    }

    @objc private func openSettings() {
        if settingsWindow == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(settings: settings, updates: updates)))
            w.title = "Tokko Settings"
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            w.center()
            settingsWindow = w
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
}

struct SettingsView: View {
    @ObservedObject var settings: Settings
    let updates: Updates?
    @State var tab = "General"

    var body: some View {
        TabView(selection: $tab) {
            page("General") { general }
            page("Alerts") { alerts }
            page("Agents") { agents }
            page("About") { about }
        }
        .padding(.top, 12)
        .frame(width: 420)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func page(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        Form(content: content)
            .formStyle(.grouped)
            .tabItem { Text(title) }
            .tag(title)
    }

    // A second Text in a control's label is its description, shown under the title.
    @ViewBuilder private var general: some View {
        Toggle(isOn: $settings.showUsed) {
            Text("Show % used instead of % left")
            Text(settings.showUsed ? "Example: 22% used, bars fill as you use more." : "Example: 78% left, bars drain as you use more.")
        }
        Toggle(isOn: $settings.historyChart) {
            Text("Usage history chart")
            Text("Click a card to see its last 7 days. Turning this off stops saving and deletes what was saved.")
        }
        Toggle(isOn: $settings.contextGauge) {
            Text("Session context gauge")
            Text("How full a session used in the last 30 minutes is.")
        }
        Picker(selection: $settings.pinned) {
            Text("Lowest across agents").tag(String?.none)
            // Gemini CLI reports no quota %, so there is nothing to pin.
            ForEach(trackableAgents.filter { $0 != Agent.gemini.rawValue }, id: \.self) { name in
                Text(name).tag(String?.some(name))
            }
        } label: {
            Text("Menu bar shows")
            Text("Falls back to the lowest if it has no data.")
        }
    }

    @ViewBuilder private var alerts: some View {
        Toggle(isOn: $settings.notify) {
            Text("Notifications")
            Text("When a limit is low, would run out within 1 h at your current pace, or resets. Once per window. Allow Tokko in System Settings → Notifications.")
        }
        Picker(selection: $settings.lowLevel) {
            ForEach(lowLevels, id: \.self) { level in
                Text(settings.showUsed ? "\(fmtUsed(level)) used" : "\(fmtPct(level)) left").tag(level)
            }
        } label: {
            Text("Low at")
            Text("Bars turn red at this level.")
        }
    }

    @ViewBuilder private var agents: some View {
        Section {
            ForEach(trackableAgents, id: \.self) { name in
                Toggle(name, isOn: Binding(get: { settings.isShown(name) }, set: { settings.setShown(name, $0) }))
            }
        } footer: {
            Text("Hidden agents are not read or queried at all.").font(.caption).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var about: some View {
        VStack(spacing: 6) {
            Image(nsImage: NSApplication.shared.applicationIconImage)
                .resizable()
                .frame(width: 64, height: 64)
                .accessibilityHidden(true)
            Text("Tokko").font(.title2.weight(.semibold))
            Text("Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev")")
                .foregroundStyle(.secondary)
            Text("Usage meter for AI coding agents.")
            Link("github.com/felipevlourenco/tokko", destination: URL(string: "https://github.com/felipevlourenco/tokko")!)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        LabeledContent {
            Button("Check for Updates…") { updates?.checkForUpdates() }
                .disabled(updates == nil)
        } label: {
            Text("Updates")
            if updates == nil { Text("Only available in the released app.") }
        }
    }
}
