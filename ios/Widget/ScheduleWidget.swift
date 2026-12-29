import SwiftUI
import WidgetKit
import ActivityKit

struct ScheduleTimelineEntry: TimelineEntry {
    let date: Date
    let lessons: [ScheduleEntry]
}

struct ScheduleProvider: TimelineProvider {
    func placeholder(in context: Context) -> ScheduleTimelineEntry {
        ScheduleTimelineEntry(date: .now, lessons: [])
    }
    func getSnapshot(in context: Context, completion: @escaping (ScheduleTimelineEntry) -> Void) {
        completion(ScheduleTimelineEntry(date: .now, lessons: SharedSchedule.read()))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<ScheduleTimelineEntry>) -> Void) {
        let now = Date()
        let lessons = SharedSchedule.read()
        let dates = Set(lessons.flatMap { [$0.start, $0.end] }.filter { $0 > now })
        let entries = ([now] + dates.sorted()).map { ScheduleTimelineEntry(date: $0, lessons: lessons) }
        completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(3600))))
    }
}

struct ScheduleWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: ScheduleTimelineEntry
    private var upcoming: [ScheduleEntry] {
        entry.lessons.filter { !$0.cancelled && $0.end > entry.date }
    }
    var body: some View {
        Group {
            if family == .accessoryInline {
                if let lesson = upcoming.first {
                    Text("\(lesson.subject) · \(lesson.room)")
                } else { Text("Aucun cours à venir") }
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    if let lesson = upcoming.first {
                        Text(lesson.subject).font(.headline).lineLimit(1)
                        Text("\(lesson.room.isEmpty ? "Salle à préciser" : lesson.room) · \(lesson.teacher.isEmpty ? "Prof à préciser" : lesson.teacher)")
                            .font(.caption).lineLimit(1)
                        Text(lesson.start, style: .time).font(.caption.weight(.semibold))
                        if family == .systemMedium, upcoming.count > 1 {
                            Text("Ensuite · \(upcoming[1].subject) · \(upcoming[1].room)")
                                .font(.caption).lineLimit(1)
                        }
                    } else {
                        Label("Ouvre Pronote+ pour actualiser", systemImage: "calendar").font(.caption)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
        }
        .containerBackground(for: .widget) {
            LinearGradient(colors: [.teal, .blue, .indigo], startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }
}

struct ScheduleWidget: Widget {
    let kind = "PronotePlusSchedule"
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: ScheduleProvider()) { entry in
            ScheduleWidgetView(entry: entry)
        }
        .configurationDisplayName("Prochains cours")
        .description("Affiche le prochain cours, sa salle et son professeur.")
        .supportedFamilies([.accessoryRectangular, .accessoryInline, .systemSmall, .systemMedium])
    }
}

struct ScheduleLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ScheduleActivityAttributes.self) { context in
            VStack(alignment: .leading, spacing: 5) {
                Label("Prochain cours", systemImage: "book.closed.fill").font(.caption.bold())
                Text(context.state.subject).font(.title2.bold())
                Text("\(context.state.room) · \(context.state.teacher)").font(.subheadline)
                Text(context.state.start, style: .time).font(.caption)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .activityBackgroundTint(.blue.opacity(0.85))
            .foregroundStyle(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label(context.state.subject, systemImage: "book.closed.fill")
                }
                DynamicIslandExpandedRegion(.trailing) { Text(context.state.start, style: .time) }
                DynamicIslandExpandedRegion(.bottom) {
                    Text("\(context.state.room) · \(context.state.teacher)")
                }
            } compactLeading: {
                Image(systemName: "book.closed.fill")
            } compactTrailing: {
                Text(context.state.start, style: .time).font(.caption2)
            } minimal: {
                Image(systemName: "book.closed.fill")
            }
        }
    }
}

@main
struct PronoteWidgets: WidgetBundle {
    var body: some Widget {
        ScheduleWidget()
        HomeworkWidget()
        ScheduleLiveActivity()
    }
}
