import SwiftUI

private enum StudySheet: String, Identifiable {
    case simulator, planner, goals
    var id: String { rawValue }
}

struct StudyToolsHome: View {
    @EnvironmentObject private var study: StudyPreferences
    @EnvironmentObject private var style: ClassicStyle
    @EnvironmentObject private var library: HomeworkLibrary
    @ObservedObject private var network = NetworkAvailability.shared
    @StateObject private var vacations = VacationCalendar()
    let lessons: [LessonItem]
    let period: PeriodItem?
    let scope: String
    @State private var sheet: StudySheet?

    var body: some View {
        VStack(spacing: 10) {
            if study.options.nextClass {
                TimelineView(.periodic(from: .now, by: 60)) { context in
                    let now = context.date
                    let next = lessons.filter {
                        !$0.cancelled && !$0.subject.uppercased().contains("REPAS") &&
                        (ClassicDates.parse($0.end) ?? .distantPast) > now
                    }.min { $0.start < $1.start }
                    card("Prochain cours", icon: "clock") {
                        if let next, let start = ClassicDates.parse(next.start) {
                            Text(next.subject).font(.headline)
                            Text([next.room, next.teacher].filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(.subheadline)
                            if start <= now { Text("En cours").foregroundStyle(style.accent) }
                            else {
                                let minutes = max(1, Int(ceil(start.timeIntervalSince(now) / 60)))
                                Text(minutes < 1440 ? "Dans \(minutes) min" : ClassicDates.day(start) + " · " + ClassicDates.time(next.start))
                                    .foregroundStyle(style.accent)
                            }
                        } else { Text("Aucun prochain cours enregistré.").foregroundStyle(style.muted) }
                    }
                }
            }
            if study.options.vacation {
                card("Prochaines vacances", icon: "sun.max") {
                    if let period = vacations.upcoming(), let start = period.start, let end = period.end {
                        Text(period.description).font(.headline)
                        if start <= .now {
                            Text("Vacances en cours · reprise le " + ClassicDates.day(end))
                        } else {
                            let cal = Calendar.current
                            let days = max(0, cal.dateComponents([.day], from: cal.startOfDay(for: .now),
                                                                 to: cal.startOfDay(for: start)).day ?? 0)
                            Text("Dans \(days) jour\(days == 1 ? "" : "s") · " + ClassicDates.day(start))
                        }
                    } else {
                        Text("Calendrier des vacances indisponible pour le moment.").foregroundStyle(style.muted)
                    }
                }
                .task(id: study.options.zone + String(network.isOnline)) {
                    await vacations.load(zone: study.options.zone)
                }
            }
            if study.options.simulator {
                Button { sheet = .simulator } label: {
                    card("Simulateur de notes", icon: "function") { Text("Tester une future note") }
                }.buttonStyle(.plain)
            }
            if study.options.planner {
                Button { sheet = .planner } label: {
                    card("Planning intelligent", icon: "calendar.badge.clock") {
                        Text("Répartir les devoirs sur les jours disponibles")
                    }
                }.buttonStyle(.plain)
            }
            if study.options.goals == true {
                Button { sheet = .goals } label: {
                    card("Objectifs par matière", icon: "target") {
                        Text("Suivre les moyennes et les notes nécessaires")
                    }
                }.buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 8)
        .sheet(item: $sheet) { selected in
            NavigationStack {
                Group {
                    switch selected {
                    case .simulator: StudyGradeSimulator(period: period)
                    case .planner: StudyPlanner(items: library.items, minutes: study.options.sessionMinutes)
                    case .goals: StudyGoalsView(period: period, scope: scope)
                    }
                }
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fermer") { sheet = nil } } }
            }
        }
    }

    private func card<Content: View>(_ title: String, icon: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Label(title, systemImage: icon).font(.headline).foregroundStyle(style.accent)
            content()
        }.frame(maxWidth: .infinity, alignment: .leading).padding(14).modifier(ClassicSurface())
    }
}

private struct StudyGradeSimulator: View {
    let period: PeriodItem?
    @State private var subject = ""
    @State private var score = 12.0
    @State private var coefficient = 1.0
    @State private var target = 12.0
    private var subjects: [String] { Array(Set((period?.grades ?? []).map(\.subject))).sorted() }
    private var weighted: (sum: Double, weight: Double) {
        let rows = (period?.grades ?? []).filter {
            $0.subject == subject && $0.gradeNum != nil && $0.outOfNum > 0 && $0.coefficient > 0
        }
        return (rows.reduce(0) { $0 + ($1.gradeNum ?? 0) / $1.outOfNum * 20 * $1.coefficient },
                rows.reduce(0) { $0 + $1.coefficient })
    }
    private func number(_ value: Double) -> String {
        value.formatted(.number.locale(Locale(identifier: "fr_FR")).precision(.fractionLength(2)))
    }
    var body: some View {
        Form {
            if subjects.isEmpty { Text("Charge les notes d’une période pour utiliser le simulateur.") }
            else {
                Picker("Matière", selection: $subject) {
                    ForEach(subjects, id: \.self) { Text($0).tag($0) }
                }
                Section("Note simulée") {
                    Stepper("Note · \(number(score))/20", value: $score, in: 0...20, step: 0.5)
                    Stepper("Coefficient · \(number(coefficient))", value: $coefficient, in: 0.5...20, step: 0.5)
                    let average = (weighted.sum + score * coefficient) / (weighted.weight + coefficient)
                    LabeledContent("Moyenne estimée", value: number(average) + "/20")
                }
                Section("Objectif") {
                    Stepper("Moyenne visée · \(number(target))/20", value: $target, in: 0...20, step: 0.5)
                    let needed = (target * (weighted.weight + coefficient) - weighted.sum) / coefficient
                    Text(needed > 20 ? "Objectif inaccessible avec cette seule note." :
                        needed <= 0 ? "Objectif déjà atteint avec ce coefficient." :
                        "Note nécessaire · \(number(needed))/20")
                }
                Text("Estimation pondérée des notes chiffrées disponibles. Aucune modification n’est envoyée à Pronote.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Simulateur")
        .onAppear { if subject.isEmpty { subject = subjects.first ?? "" } }
    }
}

private struct PlannedTask: Identifiable {
    let item: LocalHomework
    let day: Date
    var id: String { item.id }
}

private struct StudyPlanner: View {
    let items: [LocalHomework]
    let minutes: Int
    private var plan: [PlannedTask] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: .now)
        var counts: [Date: Int] = [:]
        var result: [PlannedTask] = []
        for item in items.filter({ !$0.done && $0.dueDate >= today }).sorted(by: { $0.dueDate < $1.dueDate }) {
            let due = cal.startOfDay(for: item.dueDate)
            var days: [Date] = []
            var day = today
            while day < due && days.count < 90 {
                let weekday = cal.component(.weekday, from: day)
                if weekday != 1 && weekday != 7 { days.append(day) }
                day = cal.date(byAdding: .day, value: 1, to: day) ?? due
            }
            let chosen = days.min {
                let a = counts[$0, default: 0], b = counts[$1, default: 0]
                return a == b ? $0 < $1 : a < b
            } ?? today
            counts[chosen, default: 0] += 1
            result.append(PlannedTask(item: item, day: chosen))
        }
        return result.sorted { $0.day < $1.day }
    }
    var body: some View {
        List {
            if plan.isEmpty { Text("Aucun devoir à répartir.") }
            ForEach(plan) { task in
                VStack(alignment: .leading, spacing: 4) {
                    Text(ClassicDates.day(task.day)).font(.caption).foregroundStyle(.secondary)
                    Text(task.item.subject).font(.headline)
                    Text("\(minutes) min proposées · pour le " + ClassicDates.day(task.item.dueDate))
                    Text(task.item.instructions).font(.subheadline)
                }
            }
        }
        .navigationTitle("Planning intelligent")
    }
}
