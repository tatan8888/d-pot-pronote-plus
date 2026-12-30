import SwiftUI
import WidgetKit

private struct WatchScheduleEntry: TimelineEntry {
    let date: Date
    let schedule: WatchComplicationSchedule?

    static var example: Self {
        .init(date: .now, schedule: .init(snapshot: .demo()))
    }

    var lesson: WatchComplicationSchedule.Lesson? { schedule?.nextLesson(after: date) }
    var dayEnd: WatchComplicationSchedule.DayEnd { schedule?.dayEnd(at: date) ?? .unavailable }
    var courseWindow: WatchComplicationSchedule.CourseWindow? { schedule?.courseWindow(at: date) }
}

private struct WatchScheduleProvider: TimelineProvider {
    func placeholder(in context: Context) -> WatchScheduleEntry { .example }

    func getSnapshot(in context: Context, completion: @escaping (WatchScheduleEntry) -> Void) {
        completion(context.isPreview ? .example : .init(date: .now, schedule: WatchComplicationStore.read()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<WatchScheduleEntry>) -> Void) {
        let date = Date()
        let schedule = WatchComplicationStore.read()
        let entries = (schedule?.transitionDates(after: date) ?? [date]).map {
            WatchScheduleEntry(date: $0, schedule: schedule)
        }
        completion(Timeline(entries: entries, policy: schedule == nil ? .never : .atEnd))
    }
}

private struct NextLessonView: View {
    @Environment(\.widgetFamily) private var family
    let entry: WatchScheduleEntry

    var body: some View {
        Group {
            if family == .accessoryInline {
                if let lesson = entry.lesson {
                    Label { Text("\(lesson.subject) · \(details(lesson))") } icon: { Image(systemName: "book.closed") }
                } else {
                    Label(emptyMessage, systemImage: "book.closed")
                }
            } else if let lesson = entry.lesson {
                VStack(alignment: .leading, spacing: 2) {
                    Label("Prochain cours", systemImage: "book.closed")
                        .font(.caption2.weight(.semibold))
                        .widgetAccentable()
                    Text(lesson.subject).font(.headline).lineLimit(1)
                    Text(details(lesson)).font(.caption2).lineLimit(1)
                }
            } else {
                Label(emptyMessage, systemImage: "book.closed")
                    .font(.caption)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .containerBackground(for: .widget) { Color.clear }
    }

    private var emptyMessage: LocalizedStringKey {
        entry.schedule == nil ? "Cours à synchroniser" : "Aucun cours à venir"
    }

    private func details(_ lesson: WatchComplicationSchedule.Lesson) -> String {
        let sameDay = Calendar.current.isDate(entry.date, inSameDayAs: lesson.start)
        let date = sameDay
            ? lesson.start.formatted(.dateTime.hour().minute())
            : lesson.start.formatted(.dateTime.weekday(.abbreviated).hour().minute())
        return lesson.room.isEmpty ? date : "\(date) · Salle \(lesson.room)"
    }
}

private struct DayEndView: View {
    @Environment(\.widgetFamily) private var family
    let entry: WatchScheduleEntry

    var body: some View {
        Group {
            if family == .accessoryCircular {
                ZStack {
                    AccessoryWidgetBackground()
                    VStack(spacing: 0) {
                        Image(systemName: icon).widgetAccentable()
                        if case let .countingDown(end) = entry.dayEnd {
                            endTimer(end)
                                .font(.system(size: 9, weight: .semibold))
                        }
                    }
                    .padding(3)
                }
                .accessibilityLabel(accessibilityTitle)
            } else if family == .accessoryInline {
                Label {
                    if case let .countingDown(end) = entry.dayEnd {
                        let time = end.formatted(.dateTime.hour().minute())
                        Text("Fin à \(time)")
                    } else {
                        Text(accessibilityTitle)
                    }
                } icon: {
                    Image(systemName: icon)
                }
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    Label("Fin de journée", systemImage: icon)
                        .font(.caption2.weight(.semibold))
                        .widgetAccentable()
                    if case let .countingDown(end) = entry.dayEnd {
                        endTimer(end).font(.headline)
                        Text(end, style: .time).font(.caption2)
                    } else {
                        Text(accessibilityTitle).font(.caption)
                    }
                }
            }
        }
        .containerBackground(for: .widget) { Color.clear }
    }

    private var icon: String {
        switch entry.dayEnd {
        case .unavailable: return "arrow.trianglehead.clockwise"
        case .noClass: return "calendar"
        case .countingDown: return "clock"
        case .finished: return "checkmark"
        }
    }

    private var accessibilityTitle: LocalizedStringKey {
        switch entry.dayEnd {
        case .unavailable: return "Journée à synchroniser"
        case .noClass: return "Pas de cours aujourd’hui"
        case .countingDown: return "Temps avant la fin des cours"
        case .finished: return "Journée terminée"
        }
    }

    private func endTimer(_ end: Date) -> some View {
        Text(timerInterval: entry.date...end, countsDown: true)
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .multilineTextAlignment(family == .accessoryCircular ? .center : .leading)
    }
}

private struct CurrentAndNextView: View {
    let entry: WatchScheduleEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            switch entry.courseWindow {
            case .current(let lesson, let next):
                HStack(spacing: 4) {
                    Image(systemName: "clock").widgetAccentable()
                    Text(lesson.subject).lineLimit(1)
                    Spacer(minLength: 0)
                    Text(timerInterval: entry.date...lesson.end, countsDown: true)
                        .monospacedDigit()
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 48, alignment: .trailing)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .accessibilityHint("Temps restant dans le cours")
                }
                .font(.caption.bold())
                if let next {
                    lessonSummary(next, prefix: "Ensuite")
                } else {
                    Text("Aucun cours suivant").font(.caption2)
                }
            case .beforeClass(let lesson):
                heading("Premier cours", icon: "book.closed")
                lessonSummary(lesson)
            case .breakTime(let lesson):
                heading("Pause · reprise", icon: "pause.circle")
                lessonSummary(lesson)
            case .returning(let lesson):
                heading("Reprise des cours", icon: "calendar")
                lessonSummary(lesson)
            case .noUpcomingClass:
                heading("Aucun cours à venir", icon: "calendar")
            case nil:
                heading("Cours à synchroniser", icon: "arrow.clockwise")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .containerBackground(for: .widget) { Color.clear }
        .widgetURL(URL(string: "pronoteplus-watch://courses"))
    }

    private func heading(_ title: LocalizedStringKey, icon: String) -> some View {
        Label(title, systemImage: icon)
            .font(.caption.bold())
            .widgetAccentable()
    }

    private func lessonSummary(_ lesson: WatchComplicationSchedule.Lesson, prefix: String? = nil) -> some View {
        let subject = prefix.map { "\($0) · \(lesson.subject)" } ?? lesson.subject
        let time = Calendar.current.isDate(entry.date, inSameDayAs: lesson.start)
            ? lesson.start.formatted(.dateTime.hour().minute())
            : lesson.start.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute())
        let details = lesson.room.isEmpty ? time : "\(time) · \(lesson.room)"
        return VStack(alignment: .leading, spacing: 1) {
            Text(subject).font(.caption2.weight(.semibold)).lineLimit(1)
            Text(details).font(.caption2).lineLimit(1).minimumScaleFactor(0.75)
        }
    }
}

private struct CurrentAndNextComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WatchComplicationStore.currentAndNextKind, provider: WatchScheduleProvider()) {
            CurrentAndNextView(entry: $0)
        }
        .configurationDisplayName("Cours en cours et suivant")
        .description("Affiche le temps restant et les détails du prochain cours.")
        .supportedFamilies([.accessoryRectangular])
    }
}

private struct NextLessonComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WatchComplicationStore.nextLessonKind, provider: WatchScheduleProvider()) {
            NextLessonView(entry: $0)
        }
        .configurationDisplayName("Prochain cours")
        .description("Affiche la matière, l’heure et la salle du prochain cours.")
        .supportedFamilies([.accessoryRectangular, .accessoryInline])
    }
}

private struct DayEndComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WatchComplicationStore.dayEndKind, provider: WatchScheduleProvider()) {
            DayEndView(entry: $0)
        }
        .configurationDisplayName("Fin de journée")
        .description("Affiche le temps restant avant la fin du dernier cours.")
        .supportedFamilies([.accessoryRectangular, .accessoryInline, .accessoryCircular])
    }
}

@main
struct PronoteWatchWidgets: WidgetBundle {
    var body: some Widget {
        NextLessonComplication()
        DayEndComplication()
        CurrentAndNextComplication()
    }
}
