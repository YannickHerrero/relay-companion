import SwiftUI
import WidgetKit

struct RelayEntry: TimelineEntry {
    let date: Date
}

struct RelayProvider: TimelineProvider {
    func placeholder(in context: Context) -> RelayEntry {
        RelayEntry(date: .now)
    }

    func getSnapshot(in context: Context, completion: @escaping (RelayEntry) -> Void) {
        completion(RelayEntry(date: .now))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<RelayEntry>) -> Void) {
        completion(Timeline(entries: [RelayEntry(date: .now)], policy: .after(.now.addingTimeInterval(300))))
    }
}

struct RelayControlWidget: Widget {
    let kind = "RelayControlWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: RelayProvider()) { _ in
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("Relay", systemImage: "bolt.horizontal.circle.fill")
                        .font(.headline)
                    Spacer()
                    Label("Stopped", systemImage: "circle.fill")
                        .foregroundStyle(.secondary)
                }
                Text("Relay controls and Codex usage will appear here.")
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding()
            .containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("Relay Control")
        .description("Monitor and control Relay from Notification Center.")
        .supportedFamilies([.systemMedium])
    }
}
