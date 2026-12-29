import SwiftUI

struct WatchSchoolScreen: View {
    let data: WatchSchoolSnapshot?
    let options: WatchSchoolSnapshot.Options
    let phoneReachable: Bool
    var onRefresh: () -> Void = {}
    var onHomework: (WatchSchoolSnapshot.Homework) -> Void = { _ in }
    var demoPage: String? = nil
    @State private var page: Page = .home
    @State private var dayIndex: Int?
    @State private var periodID: String?
    @State private var taskID: String?
    @State private var gradeID: String?

    private enum Page: String {
        case home = "Pronote+", courses = "Cours", homework = "Devoirs", grades = "Notes"
    }

    private let accent = Color(red: 0.39, green: 0.92, blue: 0.77)
    private let surface = Color(red: 0.10, green: 0.15, blue: 0.17)
    private var locale: Locale { Locale(identifier: "fr_FR") }
    private var days: [WatchSchoolSnapshot.Day] { data?.days ?? [] }
    private var homework: [WatchSchoolSnapshot.Homework] { data?.homework ?? [] }
    private var periods: [WatchSchoolSnapshot.Period] {
        (data?.periods ?? []).filter { !$0.grades.isEmpty || !$0.average.isEmpty }
    }
    private var selectedPeriod: WatchSchoolSnapshot.Period? {
        periods.first { $0.id == periodID }
            ?? periods.first { $0.name == data?.currentPeriod }
            ?? periods.first
    }
    private var visiblePage: Page {
        switch page {
        case .courses where !options.schedule, .homework where !options.homework, .grades where !options.grades:
            return .home
        default: return page
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 9) {
                header
                switch visiblePage {
                case .home: home
                case .courses: courses
                case .homework: tasks
                case .grades: grades
                }
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 10)
        }
        .id(visiblePage)
        .foregroundStyle(.white)
        .tint(accent)
        .background(Color(red: 0.035, green: 0.065, blue: 0.075).ignoresSafeArea())
        .preferredColorScheme(.dark)
        .onAppear {
            if let demoPage, let initial = Page(rawValue: demoPage) { page = initial }
        }
    }

    private var header: some View {
        HStack(spacing: 6) {
            if visiblePage != .home {
                Button { page = .home } label: {
                    Image(systemName: "chevron.left").frame(minWidth: 28, minHeight: 34)
                }
                .buttonStyle(.plain)
                .foregroundStyle(accent)
                .accessibilityLabel("Accueil")
            }
            Text(visiblePage.rawValue).font(.headline).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
        }
    }

    private var home: some View {
        VStack(alignment: .leading, spacing: 8) {
            if options.schedule {
                TimelineView(.everyMinute) { context in
                    nextLesson(at: context.date)
                }
                nav(.courses, icon: "calendar", tint: accent)
            }
            if options.homework { nav(.homework, icon: "checklist", tint: .orange) }
            if options.grades { nav(.grades, icon: "chart.bar.xaxis", tint: .cyan) }
            if data?.account == nil {
                Text("Ouvre Pronote+ sur l’iPhone pour recevoir tes données.").font(.footnote)
                    .foregroundStyle(.secondary)
            } else if let date = data?.updatedAt {
                Label(phoneReachable ? "Copie du " + dayLabel(date) + " à " + time(date)
                      : "Copie locale · " + dayLabel(date) + ", " + time(date),
                      systemImage: phoneReachable ? "arrow.triangle.2.circlepath" : "internaldrive")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            if phoneReachable {
                Button("Synchroniser", action: onRefresh)
                    .font(.caption2).buttonStyle(.plain).foregroundStyle(accent)
            }
        }
    }

    private func nextLesson(at now: Date) -> some View {
        let next = days.flatMap(\.lessons).first { $0.isClass && $0.end > now }
        return card {
            Label(next.map { $0.start <= now ? "Cours en cours" : "Prochain cours" } ?? "Prochain cours",
                  systemImage: "clock")
                .font(.caption2.weight(.semibold)).foregroundStyle(accent)
            if let next {
                Text(next.subject).font(.headline)
                Text(dayLabel(next.start) + " · " + time(next.start)).font(.caption)
                lessonDetails(next)
            } else {
                Text("Aucun cours à venir dans la copie.").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func nav(_ destination: Page, icon: String, tint: Color) -> some View {
        Button {
            taskID = nil
            gradeID = nil
            page = destination
        } label: {
            HStack(spacing: 8) {
                Image(systemName: icon).foregroundStyle(tint).frame(width: 20)
                Text(destination.rawValue).font(.subheadline.weight(.semibold))
                Spacer()
                Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.secondary)
            }.padding(.horizontal, 10).frame(minHeight: 42)
                .background(surface, in: RoundedRectangle(cornerRadius: 13))
        }.buttonStyle(.plain)
    }

    @ViewBuilder private var courses: some View {
        let fallback = days.firstIndex { Calendar.current.startOfDay(for: $0.date) >= Calendar.current.startOfDay(for: .now) }
            ?? max(days.count - 1, 0)
        let index = min(dayIndex ?? fallback, max(days.count - 1, 0))
        if days.indices.contains(index) {
            let day = days[index]
            HStack {
                arrow("chevron.left", label: "Jour précédent", enabled: index > 0) { dayIndex = index - 1 }
                Spacer(minLength: 0)
                Text(dayLabel(day.date)).font(.caption.weight(.semibold)).multilineTextAlignment(.center)
                Spacer(minLength: 0)
                arrow("chevron.right", label: "Jour suivant", enabled: index + 1 < days.count) { dayIndex = index + 1 }
            }
            if day.lessons.isEmpty { empty("Aucun cours enregistré ce jour-là.") }
            ForEach(day.lessons) { lesson in
                card {
                    Text(time(lesson.start) + " – " + time(lesson.end)).font(.caption2).foregroundStyle(accent)
                    Text(lesson.subject).font(.subheadline.weight(.semibold)).strikethrough(lesson.cancelled)
                    if lesson.cancelled { Text("Annulé").font(.caption2).foregroundStyle(.orange) }
                    else if !lesson.status.isEmpty { Text(lesson.status).font(.caption2).foregroundStyle(.orange) }
                    lessonDetails(lesson)
                }
            }
        } else { empty("Aucun cours dans la copie.") }
    }

    @ViewBuilder private func lessonDetails(_ lesson: WatchSchoolSnapshot.Lesson) -> some View {
        if !lesson.room.isEmpty {
            Label("Salle " + lesson.room, systemImage: "door.left.hand.open").font(.caption)
        }
        if !lesson.teacher.isEmpty {
            Text(lesson.teacher).font(.caption2).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var tasks: some View {
        if let item = homework.first(where: { $0.id == taskID }) {
            Button("Tous les devoirs") { taskID = nil }.font(.caption).buttonStyle(.plain).foregroundStyle(accent)
            card {
                Text(item.subject).font(.headline)
                Text(dayLabel(item.dueDate) + " · " + item.source).font(.caption2).foregroundStyle(.secondary)
                Text(item.instructions).font(.body)
                Button { onHomework(item) } label: {
                    Label(item.done ? "Marquer à faire" : "Marquer fait",
                          systemImage: item.done ? "arrow.uturn.backward" : "checkmark")
                }.font(.caption).buttonStyle(.bordered)
            }
        } else if homework.isEmpty {
            empty("Aucun devoir dans la copie.")
        } else {
            let today = Calendar.current.startOfDay(for: .now)
            let upcoming = homework.filter { $0.dueDate >= today }
            let past = homework.filter { $0.dueDate < today }.reversed()
            ForEach(upcoming) { taskRow($0) }
            if !past.isEmpty {
                Text("Échéances passées").font(.caption).foregroundStyle(.secondary)
                ForEach(Array(past)) { taskRow($0) }
            }
        }
    }

    private func taskRow(_ item: WatchSchoolSnapshot.Homework) -> some View {
        Button { taskID = item.id } label: {
            card {
                Label(item.subject, systemImage: item.done ? "checkmark.circle.fill" : "circle")
                    .font(.subheadline.weight(.semibold))
                Text(dayLabel(item.dueDate) + " · " + item.source).font(.caption2).foregroundStyle(.secondary)
                Text(item.instructions).font(.caption2).lineLimit(2)
            }
        }.buttonStyle(.plain)
    }

    @ViewBuilder private var grades: some View {
        if let period = selectedPeriod, let index = periods.firstIndex(where: { $0.id == period.id }) {
            HStack {
                arrow("chevron.left", label: "Période précédente", enabled: index > 0) {
                    periodID = periods[index - 1].id
                    gradeID = nil
                }
                Spacer(minLength: 0)
                Text(period.name).font(.caption.weight(.semibold)).multilineTextAlignment(.center)
                Spacer(minLength: 0)
                arrow("chevron.right", label: "Période suivante", enabled: index + 1 < periods.count) {
                    periodID = periods[index + 1].id
                    gradeID = nil
                }
            }
            if !period.average.isEmpty {
                card {
                    Text("Moyenne générale").font(.caption)
                    Text(period.average).font(.title3.bold()).foregroundStyle(accent)
                }
            }
            ForEach(period.grades) { grade in gradeRow(grade) }
        } else { empty("Aucune note dans la copie.") }
    }

    private func gradeRow(_ grade: WatchSchoolSnapshot.Grade) -> some View {
        Button { gradeID = gradeID == grade.id ? nil : grade.id } label: {
            card {
                HStack(alignment: .top) {
                    Text(grade.subject).font(.caption.weight(.semibold))
                    Spacer(minLength: 5)
                    Text(grade.score).font(.caption.weight(.semibold)).foregroundStyle(accent)
                }
                if let title = grade.title, !title.isEmpty { Text(title).font(.caption2) }
                if gradeID == grade.id {
                    if let date = grade.date { Text(dayLabel(date)).font(.caption2).foregroundStyle(.secondary) }
                    if !grade.classAverage.isEmpty {
                        Text("Moyenne classe " + grade.classAverage).font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
        }.buttonStyle(.plain)
    }

    private func arrow(_ icon: String, label: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.caption).frame(width: 30, height: 34)
        }.buttonStyle(.plain).foregroundStyle(accent).disabled(!enabled).opacity(enabled ? 1 : 0.3)
            .accessibilityLabel(label)
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 4, content: content)
            .frame(maxWidth: .infinity, alignment: .leading).padding(10)
            .background(surface, in: RoundedRectangle(cornerRadius: 13))
    }

    private func empty(_ message: String) -> some View {
        Text(message).font(.caption).foregroundStyle(.secondary).padding(.vertical, 8)
    }

    private func dayLabel(_ date: Date) -> String {
        date.formatted(.dateTime.locale(locale).weekday(.abbreviated).day().month(.abbreviated))
    }

    private func time(_ date: Date) -> String {
        date.formatted(.dateTime.locale(locale).hour().minute())
    }
}
