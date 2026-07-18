import SwiftUI
@preconcurrency import WidgetKit

struct RelayEntry: TimelineEntry {
    let date: Date
    let snapshot: CompanionSnapshot
}

struct RelayProvider: TimelineProvider {
    func placeholder(in context: Context) -> RelayEntry {
        RelayEntry(date: .now, snapshot: .previewRunning)
    }

    func getSnapshot(in context: Context, completion: @escaping (RelayEntry) -> Void) {
        guard !context.isPreview else {
            completion(RelayEntry(date: .now, snapshot: .previewRunning))
            return
        }
        let completionBox = CompletionBox(completion)
        Task {
            let snapshot = await LocalStatusClient.fetch()
            completionBox.call(RelayEntry(date: .now, snapshot: snapshot))
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<RelayEntry>) -> Void) {
        let completionBox = CompletionBox(completion)
        Task {
            let snapshot = await LocalStatusClient.fetch()
            let entry = RelayEntry(date: .now, snapshot: snapshot)
            completionBox.call(Timeline(entries: [entry], policy: .after(.now.addingTimeInterval(300))))
        }
    }
}

private final class CompletionBox<Value>: @unchecked Sendable {
    private let completion: (Value) -> Void

    init(_ completion: @escaping (Value) -> Void) {
        self.completion = completion
    }

    func call(_ value: Value) {
        completion(value)
    }
}

struct RelayControlWidget: Widget {
    let kind = "RelayControlWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: RelayProvider()) { entry in
            RelayWidgetView(snapshot: entry.snapshot)
        }
        .configurationDisplayName("Relay Control")
        .description("Monitor Relay, Tailscale Serve, and Codex usage, then control Relay safely.")
        .supportedFamilies([.systemMedium])
    }
}

#Preview(as: .systemMedium) {
    RelayControlWidget()
} timeline: {
    RelayEntry(date: .now, snapshot: .previewRunning)
    RelayEntry(date: .now, snapshot: .unavailable)
}
