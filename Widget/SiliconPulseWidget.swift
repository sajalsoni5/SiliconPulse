import SwiftUI
import WidgetKit

struct UptimeEntry: TimelineEntry {
    let date: Date
    let startedAt: Date
}

struct UptimeProvider: TimelineProvider {
    func placeholder(in context: Context) -> UptimeEntry {
        UptimeEntry(date: .now, startedAt: .now.addingTimeInterval(-7200))
    }

    func getSnapshot(in context: Context, completion: @escaping (UptimeEntry) -> Void) {
        completion(UptimeEntry(date: .now, startedAt: .systemStart))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<UptimeEntry>) -> Void) {
        let entry = UptimeEntry(date: .now, startedAt: .systemStart)
        completion(Timeline(entries: [entry], policy: .after(entry.date.addingTimeInterval(3600))))
    }
}

@main
struct SiliconPulseWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "MacPerformance.Uptime", provider: UptimeProvider()) { entry in
            UptimeView(startedAt: entry.startedAt)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("SiliconPulse")
        .description("See how long your Mac has been running.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
