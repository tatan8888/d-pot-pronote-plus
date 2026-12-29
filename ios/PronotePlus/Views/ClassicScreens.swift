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
        date.formatted(.dateTime.locale(Locale(identifier: "fr_FR")).weekday(.short).day().month(.abbreviated))
    }
    static func time(_ text: String) -> String {
        guard let date = parse(text) else { return "—" }
        return date.formatted(.dateTime.locale(Locale(identifier: "fr_FR")).hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
            .replacingOccurrences(of: ":", with: "h")
    }
    static func adding(_ days: Int, to date: Date) -> Date {
        Calendar.current.date(byAdding: .day, value: days, to: date) ?? date
    }
}

struct ClassicSection<Content: View>: View {
    @EnvironmentObject var style: ClassicStyle
    let title: String
    var action: (() -> Void)? = nil
    @ViewBuilder var content: Content
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                if let action {
                    Button("Tout voir ↗", action: action)
                        .font(.footnote.weight(.medium))
                        .padding(.horizontal, 12).padding(.vertical, 5)
                        .overlay(style.shape.strokeBorder(style.border, lineWidth: 1))
                }
            }
            Text(title).font(.system(size: style.fontSize + 2, weight: .semibold))
                .foregroundStyle(style.accent)
                .frame(maxWidth: .infinity).padding(.vertical, 12)
            content
        }
        .padding(12)
        .modifier(ClassicSurface())
    }
}

struct ClassicLessonRow: View {
    @EnvironmentObject var style: ClassicStyle
    let lesson: LessonItem
    var body: some View {
        HStack(alignment: .top, spacing: 9) {
            VStack(alignment: .trailing) {
                Text(ClassicDates.time(lesson.start))
                Spacer(minLength: 16)
                Text(ClassicDates.time(lesson.end))
            }
            .font(.system(size: style.fontSize - 1)).frame(width: 56)
            SubjectStripe(subject: lesson.subject)
            VStack(alignment: .leading, spacing: 3) {
                Text(lesson.subject).font(.system(size: style.fontSize, weight: .semibold))
                    .strikethrough(lesson.cancelled)
                if !lesson.teacher.isEmpty { Text(lesson.teacher) }
                if !lesson.room.isEmpty { Text(lesson.room) }
                if lesson.cancelled { Text("Cours annulé").foregroundStyle(.red) }
            }
            .font(.system(size: style.fontSize - 1))
            Spacer(minLength: 0)
        }
        .foregroundStyle(style.ink)
        .frame(minHeight: style.preferences.compact ? 54 : 86, alignment: .top)
        .padding(.vertical, 8)
    }
}

struct ClassicTimetable: View {
    @EnvironmentObject var style: ClassicStyle
    @Binding var day: Date
    let lessons: [LessonItem]
    var showDay = true
    var body: some View {
        VStack(spacing: 10) {
            if showDay {
                PeriodSelector(title: ClassicDates.day(day), previous: { day = ClassicDates.adding(-1, to: day) },
                               next: { day = ClassicDates.adding(1, to: day) })
            }
            Text(day.formatted(.dateTime.locale(Locale(identifier: "fr_FR")).weekday(.wide).day().month()))
                .font(.headline).foregroundStyle(style.accent).frame(maxWidth: .infinity)
            if lessons.isEmpty {
                Text("Pas de cours").foregroundStyle(style.muted).padding()
            } else {
                let sorted = lessons.sorted { $0.start < $1.start }
                ForEach(Array(sorted.enumerated()), id: \.offset) { index, lesson in
                    ClassicLessonRow(lesson: lesson)
                    if index + 1 < sorted.count,
                       let end = ClassicDates.parse(lesson.end),
                       let next = ClassicDates.parse(sorted[index + 1].start),
                       next.timeIntervalSince(end) >= 1800 {
                        HStack(alignment: .top, spacing: 9) {
                            Text(ClassicDates.time(lesson.end)).frame(width: 56, alignment: .trailing)
                            Capsule().fill(style.muted).frame(width: 6, height: 34)
                            Text("Pas de cours").italic().foregroundStyle(style.muted)
                            Spacer()
                        }.font(.system(size: style.fontSize - 1))
                    }
                }
            }
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .modifier(ClassicSurface())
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
            search.isEmpty || $0.subject.localizedCaseInsensitiveContains(search) || $0.comment.localizedCaseInsensitiveContains(search)
        }.sorted { $0.date > $1.date }
    }
    var body: some View {
        VStack(spacing: 10) {
            PeriodSelector(title: period?.name ?? "Période", previous: { move(-1) }, next: { move(1) },
                           canPrevious: index > 0, canNext: index + 1 < data.periods.count)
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
            }
            if style.preferences.charts { GradeChart(grades: filtered) }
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
                        }.foregroundStyle(style.accent).padding(10)
                        ForEach(filtered.filter { $0.subject == subject }) { grade in gradeRow(grade) }
                    }
                } else {
                    ForEach(filtered) { grade in gradeRow(grade) }
                }
                if filtered.isEmpty { Text("Aucune note pour cette période").foregroundStyle(style.muted).padding() }
            }
        }
        .sheet(item: $detail) { grade in
            NavigationStack {
                Form {
                    LabeledContent("Matière", value: grade.subject)
                    LabeledContent("Date", value: grade.date)
                    LabeledContent("Note", value: "\(grade.grade)/\(grade.outOf)")
                    LabeledContent("Coefficient", value: grade.coefficient.formatted())
                    if !grade.average.isEmpty { LabeledContent("Moyenne classe", value: grade.average) }
                    if !grade.comment.isEmpty { Text(grade.comment) }
                }.navigationTitle("Détail de la note")
            }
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
    private func gradeRow(_ grade: GradeItem) -> some View {
        Button { detail = grade } label: {
            VStack(spacing: 0) {
                HStack(alignment: .top, spacing: 9) {
                    SubjectStripe(subject: grade.subject).frame(height: 48)
                    Text(ClassicDates.parse(grade.date).map(ClassicDates.day) ?? grade.date)
                        .font(.caption).frame(width: 48)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(grade.subject).font(.system(size: style.fontSize, weight: .semibold))
                        if let title = grade.title, !title.isEmpty {
                            Text(title).font(.subheadline)
                        }
                        if !grade.average.isEmpty { Text("Moyenne classe : " + grade.average).font(.footnote).foregroundStyle(style.muted) }
                    }
                    Spacer()
                    Text(grade.outOf.isEmpty ? grade.grade : "\(grade.grade)/\(grade.outOf)")
                        .font(.system(size: style.fontSize, weight: .semibold))
                }.padding(12)
                ClassicDivider()
            }.modifier(ClassicSurface())
        }.buttonStyle(.plain)
    }
}
