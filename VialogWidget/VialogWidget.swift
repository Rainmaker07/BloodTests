import SwiftUI
import WidgetKit

@main
struct VialogWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "VialogToday", provider: Provider()) { entry in
            WidgetContent(snapshot: entry.snapshot)
        }
        .configurationDisplayName("Today")
        .description("What is still to tick off, and your next reminder. Never shows names or values.")
        .supportedFamilies([.systemSmall, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

struct Entry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry { Entry(date: .now, snapshot: WidgetSnapshot(daily: 2, taken: 1)) }

    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : Entry(date: .now, snapshot: WidgetSnapshot.load().on(.now)))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        let saved = WidgetSnapshot.load(), now = Date.now
        let tomorrow = Calendar.current.startOfDay(for: now.addingTimeInterval(86_400))
        completion(Timeline(entries: [now, tomorrow].map { Entry(date: $0, snapshot: saved.on($0)) }, policy: .after(tomorrow.addingTimeInterval(60))))
    }
}

private struct WidgetContent: View {
    @Environment(\.widgetFamily) private var family
    let snapshot: WidgetSnapshot

    private var isDone: Bool { snapshot.taken >= snapshot.daily }
    private var today: String {
        if snapshot.daily == 0 { return "Nothing to tick off" }
        return isDone ? "All done today" : "\(snapshot.taken) of \(snapshot.daily) done"
    }

    var body: some View {
        switch family {
        case .accessoryInline:
            Label(today, systemImage: "drop.fill").containerBackground(.clear, for: .widget)
        case .accessoryCircular:
            Gauge(value: Double(snapshot.taken), in: 0...Double(max(snapshot.daily, 1))) {
                Image(systemName: "drop.fill")
            } currentValueLabel: {
                Text("\(snapshot.taken)/\(snapshot.daily)")
            }
            .gaugeStyle(.accessoryCircular)
            .containerBackground(.clear, for: .widget)
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                Label("Vialog", systemImage: "drop.fill").font(.headline)
                Text(today)
                if let next = snapshot.nextReminder { Text("Reminder \(next.formatted(date: .abbreviated, time: .omitted))") }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .containerBackground(.clear, for: .widget)
        default:
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: isDone && snapshot.daily > 0 ? "checkmark.circle.fill" : "drop.fill").font(.title2)
                Spacer()
                Text(today).font(.headline)
                if let next = snapshot.nextReminder {
                    Text("Reminder \(next.formatted(date: .abbreviated, time: .omitted))").font(.caption)
                }
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .containerBackground(for: .widget) {
                LinearGradient(colors: [Color(red: 0.88, green: 0.17, blue: 0.29), Color(red: 0.43, green: 0.06, blue: 0.13)], startPoint: .topLeading, endPoint: .bottomTrailing)
            }
        }
    }
}
