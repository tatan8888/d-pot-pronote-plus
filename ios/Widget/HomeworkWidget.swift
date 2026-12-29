import AppIntents
import SwiftUI
import WidgetKit

private struct HomeworkTimelineEntry: TimelineEntry {
    let date: Date
    let tomorrow: Date
    let items: [HomeworkWidgetItem]
    let done: Set<String>
    let refreshedAt: Date?

    init(date: Date, snapshot: HomeworkWidgetSnapshot?, calendar: Calendar = .current) {
        self.date = date
        let targetDay = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: date)) ?? date
        tomorrow = targetDay
        let selected = snapshot?.entries.filter {
            calendar.isDate($0.dueDate, inSameDayAs: targetDay)
        } ?? []
        let completed = Set(selected.map(\.id).filter { SharedHomework.isDone($0) })
        done = completed
        items = selected.sorted {
            let leftDone = completed.contains($0.id)
            let rightDone = completed.contains($1.id)
            if leftDone != rightDone { return !leftDone }
            return $0.subject.localizedStandardCompare($1.subject) == .orderedAscending
        }
        refreshedAt = snapshot?.refreshedAt
    }

    static var example: Self {
        let now = Date()
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: now) ?? now
        return Self(date: now, snapshot: HomeworkWidgetSnapshot(entries: [
            HomeworkWidgetItem(id: "preview-maths", subject: "Mathématiques", title: "Exercices 4 et 5", dueDate: tomorrow),
            HomeworkWidgetItem(id: "preview-anglais", subject: "Anglais", title: "Réviser le vocabulaire", dueDate: tomorrow)
        ], refreshedAt: now))
    }
}

private struct HomeworkTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> HomeworkTimelineEntry { .example }

    func getSnapshot(in context: Context, completion: @escaping (HomeworkTimelineEntry) -> Void) {
        completion(context.isPreview ? .example : HomeworkTimelineEntry(date: .now, snapshot: SharedHomework.read()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<HomeworkTimelineEntry>) -> Void) {
        let now = Date()
        let calendar = Calendar.current
        let midnight = calendar.startOfDay(for: now)
        let snapshot = SharedHomework.read()
        let dates = [now] + (1...7).compactMap { calendar.date(byAdding: .day, value: $0, to: midnight) }
        completion(Timeline(entries: dates.map {
            HomeworkTimelineEntry(date: $0, snapshot: snapshot, calendar: calendar)
        }, policy: .atEnd))
    }
}

struct SetHomeworkDoneIntent: AppIntent {
    static var title: LocalizedStringResource = "Mettre à jour un devoir"

    @Parameter(title: "Devoir")
    var homeworkID: String

    @Parameter(title: "Fait")
    var done: Bool

    init() {}

    init(homeworkID: String, done: Bool) {
        self.homeworkID = homeworkID
        self.done = done
    }

    func perform() async throws -> some IntentResult {
        if SharedHomework.read()?.entries.contains(where: { $0.id == homeworkID }) == true {
            SharedHomework.setDone(done, id: homeworkID)
        }
        return .result()
    }
}

private struct HomeworkWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: HomeworkTimelineEntry

    private var limit: Int {
        switch family {
        case .systemSmall: 1
        case .systemLarge: 5
        default: 3
        }
    }

    private var remaining: Int { entry.items.count - entry.done.count }
    private var highlight: Color { Color(red: 0.63, green: 0.92, blue: 0.87) }

    var body: some View {
        VStack(alignment: .leading, spacing: family == .systemLarge ? 10 : 5) {
            Label("Devoirs de demain", systemImage: "book.closed.fill")
                .font(.subheadline.bold())
                .foregroundStyle(highlight)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(entry.tomorrow, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated))
                .font(.caption)
                .foregroundStyle(.white.opacity(0.75))
            if entry.items.isEmpty {
                Spacer(minLength: 4)
                Text(entry.refreshedAt == nil ? "Ouvre Pronote+ pour synchroniser" : "Aucun devoir enregistré pour demain")
                    .font(.caption.weight(.medium))
            } else {
                ForEach(entry.items.prefix(limit)) { item in
                    homeworkRow(item)
                }
                Spacer(minLength: 0)
                HStack {
                    if remaining == 1 {
                        Text("1 à faire")
                    } else {
                        Text("\(remaining) à faire")
                    }
                    Spacer(minLength: 2)
                    if entry.items.count > limit {
                        Text("+\(entry.items.count - limit)")
                            .accessibilityLabel("Autres devoirs disponibles")
                    }
                }
                .font(.caption2.weight(.semibold))
                .foregroundStyle(highlight)
            }
            if family == .systemLarge, let refreshedAt = entry.refreshedAt {
                HStack(spacing: 4) {
                    Image(systemName: "arrow.clockwise")
                    Text(refreshedAt, style: .relative)
                }
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.75))
                .accessibilityLabel("Dernière synchronisation")
            }
            if entry.items.isEmpty { Spacer(minLength: 0) }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .widgetURL(SharedHomework.widgetURL)
        .containerBackground(for: .widget) {
            LinearGradient(
                colors: [Color(red: 0.08, green: 0.27, blue: 0.28), Color(red: 0.08, green: 0.12, blue: 0.16)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }

    private func homeworkRow(_ item: HomeworkWidgetItem) -> some View {
        let isDone = entry.done.contains(item.id)
        return HStack(spacing: 6) {
            if family == .systemLarge {
                Button(intent: SetHomeworkDoneIntent(homeworkID: item.id, done: !isDone)) {
                    Image(systemName: isDone ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(highlight)
                        .frame(minWidth: 32, minHeight: 32)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isDone ? "Marquer à faire" : "Marquer comme fait")
                .accessibilityHint(Text(item.subject))
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(item.subject).font(.caption.bold()).lineLimit(1)
                if item.title != item.subject, !item.title.isEmpty {
                    Text(item.title).font(.caption2).lineLimit(1)
                }
            }
            .opacity(isDone ? 0.7 : 1)
            .strikethrough(isDone)
        }
    }
}

struct HomeworkWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: SharedHomework.widgetKind, provider: HomeworkTimelineProvider()) { entry in
            HomeworkWidgetView(entry: entry)
        }
        .configurationDisplayName("Devoirs de demain")
        .description("Retrouve sur ton écran d’accueil les devoirs à rendre demain.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}
