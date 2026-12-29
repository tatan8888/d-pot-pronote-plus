import SwiftUI
import Charts

enum ClassicDates {
    static func parse(_ text: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.isLenient = false
        if text.count >= 19 {
            formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
            if let date = formatter.date(from: String(text.prefix(19))) { return date }
        }
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.date(from: String(text.prefix(10)))
    }
    static func key(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }
    static func day(_ date: Date) -> String {
        date.formatted(.dateTime.locale(Locale(identifier: "fr_FR")).weekday(.wide).day().month(.abbreviated))
    }
    static func time(_ text: String) -> String {
        guard let date = parse(text) else { return "—" }
        let components = Calendar.current.dateComponents([.hour, .minute], from: date)
        return String(format: "%02dh%02d", components.hour ?? 0, components.minute ?? 0)
    }
    static func adding(_ days: Int, to date: Date) -> Date {
        Calendar.current.date(byAdding: .day, value: days, to: date) ?? date
    }
}

struct ClassicDateBadge: View {
    @EnvironmentObject var style: ClassicStyle
    let date: String
    private func part(_ format: String) -> String {
        guard let value = ClassicDates.parse(date) else { return "—" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "fr_FR")
        formatter.dateFormat = format
        return formatter.string(from: value)
    }
    var body: some View {
        VStack(spacing: 0) {
            Text(part("d")).font(style.font(14, weight: .medium))
            Text(part("MMM")).font(style.font(12))
        }
        .frame(width: 33, height: 33)
        .overlay(RoundedRectangle(cornerRadius: 3).stroke(style.muted, lineWidth: 1))
        .foregroundStyle(style.ink)
    }
}

struct ClassicSection<Content: View>: View {
    @EnvironmentObject var style: ClassicStyle
    let title: String
    var action: (() -> Void)? = nil
    @ViewBuilder var content: Content
    private var illustration: String {
        switch title {
        case "Emploi du temps", "Agenda": return "calendar"
        case "Dernières notes": return "chart.bar.xaxis"
        case "Carnet de correspondance": return "book.closed"
        case "CDI Borde Basse": return "books.vertical"
        default: return "pencil"
        }
    }
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                if let action {
                    Button("Tout voir ↗", action: action)
                        .font(style.font(13, weight: .medium))
                        .padding(.horizontal, 9).padding(.vertical, 4)
                        .overlay(Capsule().strokeBorder(style.border, lineWidth: 1))
                }
            }
            .padding(.horizontal, 9)
            if title != "Emploi du temps" {
                Text(title).font(style.font(16, weight: .semibold))
                    .foregroundStyle(style.accent)
                    .frame(maxWidth: .infinity).padding(.vertical, 10)
            }
            content
        }
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity)
        .background {
            ZStack(alignment: .bottomTrailing) {
                if style.preferences.glass || style.preferences.wallpaper {
                    style.shape.fill(.clear).modifier(ClassicSurface())
                } else {
                    style.background
                }
                Image(systemName: illustration)
                    .font(.system(size: 115, weight: .heavy))
                    .foregroundStyle(style.header.opacity(0.13))
                    .offset(x: 18, y: 22)
                    .accessibilityHidden(true)
            }.clipped()
        }
        .overlay(alignment: .top) { Rectangle().fill(.black.opacity(0.24)).frame(height: 8) }
    }
}

struct ClassicLessonRow: View {
    @EnvironmentObject var style: ClassicStyle
    let lesson: LessonItem
    var showEnd = true
    private var lines: Int {
        1 + (lesson.teacher.isEmpty ? 0 : 1) + ((lesson.group ?? "").isEmpty ? 0 : 1) + (lesson.room.isEmpty ? 0 : 1)
    }
    private var rowHeight: CGFloat { style.preferences.compact ? 48 : max(62, CGFloat(lines) * 17 + 20) }
    var body: some View {
        HStack(alignment: .top, spacing: 5) {
            VStack(alignment: .trailing) {
                Text(ClassicDates.time(lesson.start))
                if showEnd {
                    Spacer(minLength: 0)
                    Text(ClassicDates.time(lesson.end))
                }
            }
            .font(style.font(14))
            .frame(width: 48, height: rowHeight, alignment: .topTrailing)
            SubjectStripe(subject: lesson.subject, colorHex: lesson.color).frame(height: rowHeight)
            VStack(alignment: .leading, spacing: 0) {
                Text(lesson.subject).font(style.font(15, weight: .semibold))
                    .strikethrough(lesson.cancelled)
                if !lesson.teacher.isEmpty { Text(lesson.teacher) }
                if let group = lesson.group, !group.isEmpty { Text(group) }
                if !lesson.room.isEmpty { Text(lesson.room) }
                if lesson.cancelled { Text("Cours annulé").foregroundStyle(.red) }
            }
            .font(style.font(14))
            Spacer(minLength: 0)
        }
        .foregroundStyle(style.ink)
        .padding(.vertical, 5)
    }
}

struct ClassicTimetable: View {
    @EnvironmentObject var style: ClassicStyle
    @Binding var day: Date
    let lessons: [LessonItem]
    var showDay = true
    var isAvailable = true
    var body: some View {
        VStack(spacing: 8) {
            if showDay {
                PeriodSelector(title: ClassicDates.day(day), previous: { day = ClassicDates.adding(-1, to: day) },
                               next: { day = ClassicDates.adding(1, to: day) })
            }
            if showDay {
                Text("Emploi du temps")
                    .font(style.font(16, weight: .semibold)).foregroundStyle(style.accent).frame(maxWidth: .infinity)
            }
            if lessons.isEmpty {
                Text(isAvailable ? "Pas de cours" : "Cette journée n’a pas encore été enregistrée.")
                    .foregroundStyle(style.muted).padding()
            } else {
                let sorted = lessons.sorted { $0.start < $1.start }
                ForEach(Array(sorted.enumerated()), id: \.offset) { index, lesson in
                    ClassicLessonRow(lesson: lesson, showEnd: index == sorted.count - 1 ||
                        (ClassicDates.parse(lesson.end).flatMap { end in
                            ClassicDates.parse(sorted[index + 1].start).map { $0.timeIntervalSince(end) > 60 }
                        } ?? true))
                    if index + 1 < sorted.count,
                       let end = ClassicDates.parse(lesson.end),
                       let next = ClassicDates.parse(sorted[index + 1].start),
                       next.timeIntervalSince(end) >= 1800 {
                        HStack(alignment: .top, spacing: 5) {
                            Text(ClassicDates.time(lesson.end)).frame(width: 48, alignment: .trailing)
                            Capsule().fill(style.muted).frame(width: 6, height: 40)
                            Text("Pas de cours").italic().foregroundStyle(style.muted)
                            Spacer()
                        }.font(style.font(14)).padding(.vertical, 5)
                    }
                }
            }
        }
        .padding(.horizontal, 12).frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct EvaluationPoint: Identifiable {
    let id: String
    let date: Date
    let value: Double
}

struct GradeChart: View {
    @EnvironmentObject var style: ClassicStyle
    let grades: [GradeItem]
    private var points: [EvaluationPoint] {
        grades.compactMap { grade in
            guard let value = grade.gradeNum, grade.outOfNum > 0,
                  let date = ClassicDates.parse(grade.date) else { return nil }
            return EvaluationPoint(id: grade.id, date: date, value: value / grade.outOfNum * 20)
        }.sorted { $0.date < $1.date }
    }
    var body: some View {
        if points.count >= 2 {
            VStack(alignment: .leading, spacing: 8) {
                Text("Évaluations sur 20").font(.headline)
                Chart(points) { point in
                    LineMark(x: .value("Date", point.date), y: .value("Note", point.value))
                        .foregroundStyle(style.accent)
                    PointMark(x: .value("Date", point.date), y: .value("Note", point.value))
                        .foregroundStyle(style.accent)
                }
                .chartYScale(domain: 0...20)
                .frame(height: 160)
                Text("Les notes sont ramenées sur 20. Cette courbe ne représente pas la moyenne officielle.")
                    .font(.caption).foregroundStyle(style.muted)
            }.padding(14).modifier(ClassicSurface())
        } else {
            Text("Deux évaluations chiffrées datées sont nécessaires pour afficher la courbe.")
                .font(.footnote).foregroundStyle(style.muted).padding(10)
        }
    }
}

struct ClassicGrades: View {
    @EnvironmentObject var style: ClassicStyle
    @EnvironmentObject var previews: GradePreviewStore
    @EnvironmentObject var api: APIClient
    let data: GradesResponse
    @Binding var selectedID: String
    @State private var bySubject = false
    @State private var searching = false
    @State private var search = ""
    @State private var detail: GradeItem?
    private var index: Int {
        data.periods.firstIndex { $0.id == selectedID }
            ?? data.periods.firstIndex { $0.name == data.currentPeriod } ?? 0
    }
    private var period: PeriodItem? { data.periods.indices.contains(index) ? data.periods[index] : nil }
    private func move(_ offset: Int) {
        let target = index + offset
        if data.periods.indices.contains(target) { selectedID = data.periods[target].id }
    }
    private var filtered: [GradeItem] {
        (period?.grades ?? []).filter {
            search.isEmpty || $0.subject.localizedCaseInsensitiveContains(search) ||
                ($0.title ?? "").localizedCaseInsensitiveContains(search) || $0.comment.localizedCaseInsensitiveContains(search)
        }.sorted { $0.date > $1.date }
    }
    var body: some View {
        VStack(spacing: 0) {
            PeriodSelector(title: period?.name ?? "Période", previous: { move(-1) }, next: { move(1) },
                           canPrevious: index > 0, canNext: index + 1 < data.periods.count)
                .padding(.vertical, 8)
            HStack(spacing: 0) {
                tab("Date", selected: !bySubject) { bySubject = false }
                tab("Matière", selected: bySubject) { bySubject = true }
            }
            HStack {
                if searching {
                    TextField("Rechercher une matière", text: $search)
                        .textFieldStyle(.roundedBorder)
                    Button("Fermer") { searching = false; search = "" }
                }
                Spacer()
                if !searching {
                    Button { searching = true } label: { Image(systemName: "magnifyingglass").padding(12) }
                        .background(style.header, in: Circle()).foregroundStyle(.white)
                }
            }.padding(.horizontal, 18)
            if style.preferences.charts { GradeChart(grades: filtered).padding(.horizontal, 8) }
            if let period {
                if bySubject {
                    let subjects = Array(Set(filtered.map(\.subject))).sorted()
                    ForEach(subjects, id: \.self) { subject in
                        let avg = period.averages.first { $0.subject == subject }
                        HStack {
                            SubjectStripe(subject: subject).frame(height: 24)
                            Text(subject).font(.headline)
                            Spacer()
                            Text(avg?.student.isEmpty == false ? avg!.student : "—").font(.headline)
                        }.foregroundStyle(style.accent).padding(.horizontal, 20).padding(.vertical, 12)
                        ForEach(filtered.filter { $0.subject == subject }) { grade in gradeRow(grade, grouped: true) }
                    }
                } else {
                    ForEach(filtered) { grade in gradeRow(grade) }
                }
                if filtered.isEmpty { Text("Aucune note pour cette période").foregroundStyle(style.muted).padding() }
            }
        }
        .sheet(item: $detail) { grade in
            ClassicGradeDetail(grade: grade, scope: api.cacheIdentifier ?? "local")
        }
    }
    private func tab(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Text(title).font(.system(size: style.fontSize, weight: selected ? .semibold : .regular))
                Rectangle().fill(selected ? style.accent : .clear).frame(height: 4)
            }.frame(maxWidth: .infinity).padding(.top, 8)
        }.foregroundStyle(selected ? style.accent : style.ink)
    }
    private func gradeRow(_ grade: GradeItem, grouped: Bool = false) -> some View {
        Button { detail = grade } label: {
            VStack(spacing: 0) {
                HStack(alignment: .top, spacing: 7) {
                    SubjectStripe(subject: grade.subject).frame(height: 32)
                    ClassicDateBadge(date: grade.date)
                    VStack(alignment: .leading, spacing: 1) {
                        if !grouped { Text(grade.subject).font(style.font(14, weight: .semibold)) }
                        if let title = grade.title, !title.isEmpty {
                            Text(title).font(style.font(14, weight: .semibold))
                        }
                        if !grade.average.isEmpty {
                            Text("Moyenne classe : " + grade.formattedScore(grade.average)).font(style.font(14)).foregroundStyle(style.muted)
                        }
                    }
                    Spacer(minLength: 4)
                    Text(previews.display(grade, scope: api.cacheIdentifier ?? "local"))
                        .font(style.font(15, weight: .semibold))
                }.padding(.leading, 20).padding(.trailing, 24).padding(.vertical, grouped ? 15 : 17)
                ClassicDivider().padding(.horizontal, 8)
            }.background(style.surface)
        }.buttonStyle(.plain)
    }
}
