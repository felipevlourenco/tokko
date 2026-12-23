import SwiftUI
import TokkoShared
import WidgetKit

struct Entry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?
}

struct Provider: TimelineProvider {
    private func load() -> WidgetSnapshot? {
        // The sandbox's own home is a container; the app writes under the user's real home.
        let home = URL(fileURLWithPath: String(cString: getpwuid(getuid()).pointee.pw_dir))
        guard let data = try? Data(contentsOf: home.appendingPathComponent(WidgetSnapshot.path)) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }

    func placeholder(in context: Context) -> Entry { Entry(date: Date(), snapshot: load()) }
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) { completion(placeholder(in: context)) }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        let now = Date(), snapshot = load()
        var entries = [Entry(date: now, snapshot: snapshot)]
        // If macOS does not ask again in time, the widget still says its numbers are old.
        if let snapshot, !snapshot.isStale(at: now) {
            entries.append(Entry(date: snapshot.updatedAt.addingTimeInterval(WidgetSnapshot.staleAfter), snapshot: snapshot))
        }
        completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(15 * 60))))
    }
}

struct EntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: Entry

    var body: some View {
        let size: WidgetSize = family == .systemLarge ? .large : family == .systemMedium ? .medium : .small
        let view = TokkoWidgetView(snapshot: entry.snapshot, size: size, date: entry.date)
        if #available(macOS 14, *) {
            view.containerBackground(.background, for: .widget)
        } else {
            view
        }
    }
}

extension WidgetConfiguration {
    /// The view draws its own margins. macOS 27 applied none to this hand-built extension, and others may.
    func ownMargins() -> some WidgetConfiguration {
        if #available(macOS 14, *) {
            return contentMarginsDisabled()
        } else {
            return self
        }
    }
}

@main
struct TokkoWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "TokkoWidget", provider: Provider()) { EntryView(entry: $0) }
            .configurationDisplayName("Tokko")
            .description("Quota left for your AI coding agents.")
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
            .ownMargins()
    }
}
