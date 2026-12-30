import SwiftUI

struct WatchSchoolScreen: View {
    let data: WatchSchoolSnapshot?
    let options: WatchSchoolSnapshot.Options
    let phoneReachable: Bool
    var onRefresh: () -> Void = {}
    var onHomework: (WatchSchoolSnapshot.Homework) -> Void = { _ in }
    var demoPage: String? = nil
    var appearanceOverride: WatchSchoolSnapshot.Appearance? = nil
    var onAppearance: (WatchSchoolSnapshot.Appearance?) -> Void = { _ in }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var page: Page = .home
    @State private var dayIndex: Int?
    @State private var periodID: String?
    @State private var taskID: String?
    @State private var gradeID: String?
    @State private var subject: String?
    @State private var subjectView = true

    private enum Page: String {
        case home = "Pronote+", courses = "Cours", homework = "Devoirs", grades = "Notes", settings = "Réglages"
    }

    private var appearance: WatchSchoolSnapshot.Appearance { appearanceOverride ?? options.appearance ?? .init() }
    private var accent: Color { palette.accent }
    private var surface: Color { palette.surface }
    private var palette: WatchSchoolPalette { .init(theme: appearance.theme) }
    private var locale: Locale { Locale(identifier: "fr_FR") }
    private var days: [WatchSchoolSnapshot.Day] { data?.days ?? [] }
    private var homework: [WatchSchoolSnapshot.Homework] { data?.homework ?? [] }
    private var periods: [WatchSchoolSnapshot.Period] {
        (data?.periods ?? []).filter { !$0.grades.isEmpty || !$0.average.isEmpty || !($0.subjectAverages ?? []).isEmpty }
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
        VStack(spacing: 0) {
            header.padding(.horizontal, 12).padding(.bottom, 4)
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    switch visiblePage {
                    case .home: home
                    case .courses: courses
                    case .homework: tasks
                    case .grades: grades
                    case .settings: settings
                    }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .padding(.horizontal, 10)
                .padding(.bottom, 10)
            }
            .scrollBounceBehavior(.basedOnSize)
            .id(visiblePage)
            .transition(.opacity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .foregroundStyle(.white)
        .tint(accent)
        .background(WatchSchoolBackground(palette: palette, style: appearance.background).ignoresSafeArea())
        .preferredColorScheme(.dark)
        .onAppear {
            if let demoPage, let initial = Page(rawValue: demoPage) { page = initial }
        }
    }

    private var header: some View {
        HStack(spacing: 5) {
            if visiblePage != .home {
                Button { navigate(.home) } label: {
                    Image(systemName: "chevron.left").frame(minWidth: 28, minHeight: 32)
                }
                .buttonStyle(.plain)
                .foregroundStyle(accent)
                .accessibilityLabel("Accueil")
            }
            Text(visiblePage.rawValue).font(.headline).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            if visiblePage == .home {
                Button { navigate(.settings) } label: {
                    Image(systemName: "gearshape").frame(width: 34, height: 32)
                }
                .buttonStyle(.plain)
                .foregroundStyle(accent)
                .accessibilityLabel("Réglages")
            }
        }
    }

    private var home: some View {
        VStack(alignment: .leading, spacing: 8) {
            if options.schedule {
                TimelineView(.everyMinute) { context in
                    nextLesson(at: context.date)
                }
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                if options.schedule { nav(.courses, icon: "calendar", tint: accent) }
                if options.homework { nav(.homework, icon: "checklist", tint: .orange) }
                if options.grades { nav(.grades, icon: "chart.bar.xaxis", tint: .cyan) }
                nav(.settings, icon: "gearshape", tint: .secondary)
            }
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
                Text(dayLabel(next.start) + " · " + time(next.start)).font(.caption2)
                let info = [next.room.isEmpty ? "" : "Salle " + next.room, next.teacher]
                    .filter { !$0.isEmpty }.joined(separator: " · ")
                if !info.isEmpty { Text(info).font(.caption2).foregroundStyle(.secondary) }
            } else {
                Text("Aucun cours à venir dans la copie.").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func nav(_ destination: Page, icon: String, tint: Color) -> some View {
        Button { navigate(destination) } label: {
            HStack(spacing: 5) {
                Image(systemName: icon).font(.caption2).foregroundStyle(tint)
                Text(destination.rawValue).font(.caption2.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.75)
            }.frame(maxWidth: .infinity, minHeight: 42)
                .background(surface, in: RoundedRectangle(cornerRadius: 12))
        }.buttonStyle(.plain)
    }

    private func navigate(_ destination: Page) {
        withAnimation(appearance.animations && !reduceMotion ? .easeOut(duration: 0.19) : nil) {
            taskID = nil
            gradeID = nil
            subject = nil
            page = destination
        }
    }

    @ViewBuilder private var settings: some View {
        Text("Thème").font(.caption).foregroundStyle(.secondary)
        ForEach(WatchSchoolSnapshot.Theme.allCases) { theme in
            settingChoice(theme.rawValue, selected: theme == appearance.theme,
                          color: WatchSchoolPalette(theme: theme).accent) {
                updateAppearance { $0.theme = theme }
            }
        }
        Text("Fond").font(.caption).foregroundStyle(.secondary)
        ForEach(WatchSchoolSnapshot.Background.allCases) { background in
            settingChoice(background.rawValue, selected: background == appearance.background) {
                updateAppearance { $0.background = background }
            }
        }
        settingChoice("Animations", selected: appearance.animations) {
            updateAppearance { $0.animations.toggle() }
        }
        if appearanceOverride != nil {
            Button("Reprendre les réglages de l’iPhone") { onAppearance(nil) }
                .font(.caption2).buttonStyle(.bordered)
        }
    }

    private func settingChoice(_ title: String, selected: Bool, color: Color? = nil,
                               action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                if let color { Circle().fill(color).frame(width: 9, height: 9) }
                Text(title).font(.caption)
                Spacer(minLength: 4)
                if selected { Image(systemName: "checkmark").font(.caption2).foregroundStyle(accent) }
            }
            .padding(.horizontal, 9).frame(minHeight: 40)
            .background(surface, in: RoundedRectangle(cornerRadius: 10))
        }.buttonStyle(.plain)
            .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func updateAppearance(_ update: (inout WatchSchoolSnapshot.Appearance) -> Void) {
        var value = appearance
        update(&value)
        withAnimation(reduceMotion || !value.animations ? nil : .easeInOut(duration: 0.24)) {
            onAppearance(value)
        }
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
                    subject = nil
                }
                Spacer(minLength: 0)
                Text(period.name).font(.caption.weight(.semibold)).multilineTextAlignment(.center)
                Spacer(minLength: 0)
                arrow("chevron.right", label: "Période suivante", enabled: index + 1 < periods.count) {
                    periodID = periods[index + 1].id
                    gradeID = nil
                    subject = nil
                }
            }
            if !period.average.isEmpty {
                card {
                    Text("Moyenne générale").font(.caption)
                    Text(period.average).font(.title3.bold()).foregroundStyle(accent)
                }
            }
            gradeSelection(period)
        } else { empty("Aucune note dans la copie.") }
    }

    @ViewBuilder private func gradeSelection(_ period: WatchSchoolSnapshot.Period) -> some View {
        HStack(spacing: 6) {
            gradeFilter("Matières", selected: subjectView) { subjectView = true }
            gradeFilter("Récentes", selected: !subjectView) { subjectView = false; subject = nil }
        }
        if !subjectView {
            ForEach(period.grades) { gradeRow($0) }
        } else if let subject {
            Button("Toutes les matières") { self.subject = nil; gradeID = nil }
                .font(.caption).buttonStyle(.plain).foregroundStyle(accent)
            Text(subject).font(.subheadline.bold())
            let grades = period.grades.filter { $0.subject == subject }
            if grades.isEmpty { empty("Aucune évaluation enregistrée.") }
            ForEach(grades) { gradeRow($0) }
        } else {
            let subjects = Set(period.grades.map(\.subject)).union((period.subjectAverages ?? []).map(\.subject))
            if subjects.isEmpty { empty("Aucune matière enregistrée.") }
            ForEach(subjects.sorted { $0.localizedCompare($1) == .orderedAscending }, id: \.self) { name in
                let score = period.subjectAverages?.first { $0.subject == name }?.average ?? ""
                Button { subject = name; gradeID = nil } label: {
                    card {
                        HStack(alignment: .firstTextBaseline, spacing: 5) {
                            Text(name).font(.caption.weight(.semibold))
                            Spacer(minLength: 0)
                            if !score.isEmpty { Text(score).font(.caption.weight(.semibold)).foregroundStyle(accent) }
                            Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }.buttonStyle(.plain)
            }
        }
    }

    private func gradeFilter(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(selected ? .semibold : .regular))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, 4)
                .frame(maxWidth: .infinity, minHeight: 40)
                .foregroundStyle(selected ? accent : .white)
                .background(selected ? accent.opacity(0.15) : surface, in: RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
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
            .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(accent.opacity(0.12)))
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

private struct WatchSchoolPalette {
    let accent: Color
    let base: Color
    let surface: Color

    init(theme: WatchSchoolSnapshot.Theme) {
        switch theme {
        case .classic:
            accent = Color(red: 0.39, green: 0.92, blue: 0.77)
            base = Color(red: 0.035, green: 0.065, blue: 0.075)
            surface = Color(red: 0.10, green: 0.15, blue: 0.17)
        case .aero:
            accent = Color(red: 0.46, green: 0.93, blue: 0.72)
            base = Color(red: 0.02, green: 0.12, blue: 0.20)
            surface = Color(red: 0.09, green: 0.22, blue: 0.29)
        case .persona3:
            accent = Color(red: 0.43, green: 0.83, blue: 1)
            base = Color(red: 0.028, green: 0.06, blue: 0.18)
            surface = Color(red: 0.095, green: 0.16, blue: 0.31)
        case .persona4:
            accent = Color(red: 1, green: 0.83, blue: 0.37)
            base = Color(red: 0.15, green: 0.10, blue: 0.02)
            surface = Color(red: 0.24, green: 0.18, blue: 0.07)
        case .persona5:
            accent = Color(red: 1, green: 0.40, blue: 0.45)
            base = Color(red: 0.13, green: 0.025, blue: 0.045)
            surface = Color(red: 0.23, green: 0.08, blue: 0.115)
        }
    }
}

private struct WatchSchoolBackground: View {
    let palette: WatchSchoolPalette
    let style: WatchSchoolSnapshot.Background

    var body: some View {
        ZStack {
            palette.base
            if style != .solid {
                LinearGradient(colors: [palette.accent.opacity(0.20), .clear, .black.opacity(0.24)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            }
            if style == .pattern {
                Canvas { context, size in
                    var lines = Path()
                    for offset in stride(from: -size.height, through: size.width, by: 18) {
                        lines.move(to: CGPoint(x: offset, y: 0))
                        lines.addLine(to: CGPoint(x: offset + size.height, y: size.height))
                    }
                    context.stroke(lines, with: .color(palette.accent.opacity(0.15)), lineWidth: 2)
                }
            }
        }.accessibilityHidden(true)
    }
}
