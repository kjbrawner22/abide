// Target: AbideWidget (Widget Extension). iOS 16+.
// Also add ../Shared/AbideShared.swift to this target.

import SwiftUI
import WidgetKit

/// One passage per office (morning, midday, evening) or window (Night Watch,
/// Sabbath). The Dart app precomputes the next day's timeline on every sync,
/// so the widget changes on schedule without Abide running.
struct PassageEntry: TimelineEntry {
    let date: Date
    let reference: String
    let text: String
}

struct PassageProvider: TimelineProvider {
    func placeholder(in context: Context) -> PassageEntry {
        PassageEntry(date: Date(), reference: "Psalm 46:10", text: "Be still, and know that I am God.")
    }

    func getSnapshot(in context: Context, completion: @escaping (PassageEntry) -> Void) {
        completion(current(at: Date()) ?? placeholder(in: context))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<PassageEntry>) -> Void) {
        let now = Date()
        var entries: [PassageEntry] = []
        if let first = current(at: now) { entries.append(first) }
        for e in AbideShared.payload()?.widget?.timeline ?? [] {
            guard let at = AbideShared.parseLocalIso(e.at), at > now else { continue }
            entries.append(PassageEntry(date: at, reference: e.reference, text: e.text))
        }
        if entries.isEmpty { entries = [placeholder(in: context)] }
        // Ask again tomorrow if the app hasn't synced a fresh timeline by then.
        completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(24 * 3600))))
    }

    private func current(at date: Date) -> PassageEntry? {
        AbideShared.currentPassage(at: date).map { PassageEntry(date: date, reference: $0.reference, text: $0.text) }
    }
}

struct PassageView: View {
    @Environment(\.widgetFamily) var family
    let entry: PassageEntry

    var body: some View {
        switch family {
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.text).font(.system(size: 13, design: .serif)).lineLimit(3)
                Text(entry.reference).font(.caption2).foregroundStyle(.secondary)
            }
        case .accessoryInline:
            Text(entry.reference)
        default:
            VStack(alignment: .leading, spacing: 8) {
                Text(entry.text)
                    .font(.system(.body, design: .serif))
                    .minimumScaleFactor(0.7)
                Spacer(minLength: 0)
                Text(entry.reference).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

@main
struct AbideWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "AbidePassage", provider: PassageProvider()) { entry in
            if #available(iOS 17.0, *) {
                PassageView(entry: entry).containerBackground(.background, for: .widget)
            } else {
                PassageView(entry: entry).padding()
            }
        }
        .configurationDisplayName("Today's passage")
        .description("A short passage for this part of the day. No badges, no counts.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryInline])
    }
}
