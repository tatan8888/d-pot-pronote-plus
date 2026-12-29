import SwiftUI

private struct SubjectGoal: Identifiable {
    let subject: String
    let official: Double?
    let sum: Double
    let weight: Double
    var id: String { subject }
    var average: Double? { official ?? (weight > 0 ? sum / weight : nil) }

    static func all(in period: PeriodItem?) -> [SubjectGoal] {
        guard let period else { return [] }
        let subjects = Set(period.averages.map(\.subject) + period.grades.map(\.subject))
        return subjects.sorted().map { subject in
            let rows = period.grades.filter {
                $0.subject == subject && $0.gradeNum != nil && $0.outOfNum > 0 && $0.coefficient > 0
            }
            let sum = rows.reduce(0.0) { $0 + ($1.gradeNum ?? 0) / $1.outOfNum * 20 * $1.coefficient }
            let weight = rows.reduce(0.0) { $0 + $1.coefficient }
            return SubjectGoal(subject: subject, official: period.averages.first { $0.subject == subject }?.studentNum,
                               sum: sum, weight: weight)
        }
    }
}

private func goalNumber(_ value: Double) -> String {
    value.formatted(.number.locale(Locale(identifier: "fr_FR")).precision(.fractionLength(1...2)))
}

struct StudyGoalsView: View {
    @EnvironmentObject private var study: StudyPreferences
    let period: PeriodItem?
    let scope: String
    private func target(_ goal: SubjectGoal) -> Double {
        study.target(scope: scope, period: period?.id ?? "", subject: goal.subject)
    }
    var body: some View {
        List {
            if let period { Section { Text(period.name).foregroundStyle(.secondary) } }
            let goals = SubjectGoal.all(in: period)
            if goals.isEmpty { Text("Charge les notes d’une période pour définir tes objectifs.") }
            ForEach(goals) { goal in
                NavigationLink {
                    StudyGoalDetail(goal: goal, scope: scope, period: period?.id ?? "")
                } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(goal.subject).font(.headline)
                        HStack {
                            Text(goal.average.map { goalNumber($0) + "/20" } ?? "Moyenne inconnue")
                            Spacer()
                            Text("Objectif " + goalNumber(target(goal)))
                        }.font(.subheadline)
                        if let average = goal.average {
                            ProgressView(value: min(20, max(0, average)), total: 20)
                            Text(average >= target(goal) ? "Objectif atteint" :
                                "Il manque " + goalNumber(target(goal) - average) + " point(s) de moyenne")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }.padding(.vertical, 4)
                }
            }
        }.navigationTitle("Objectifs par matière")
    }
}

private struct StudyGoalDetail: View {
    @EnvironmentObject private var study: StudyPreferences
    let goal: SubjectGoal
    let scope: String
    let period: String
    @State private var coefficient = 1.0
    private var target: Double { study.target(scope: scope, period: period, subject: goal.subject) }
    var body: some View {
        Form {
            Section("Objectif") {
                Stepper(goalNumber(target) + "/20", value: Binding(
                    get: { target },
                    set: { study.setTarget($0, scope: scope, period: period, subject: goal.subject) }
                ), in: 0...20, step: 0.5)
                if let average = goal.average {
                    LabeledContent("Moyenne actuelle", value: goalNumber(average) + "/20")
                    LabeledContent("Écart restant", value: goalNumber(max(0, target - average)) + " pt")
                } else { Text("Aucune moyenne disponible.") }
            }
            Section("Prochaine évaluation") {
                Stepper("Coefficient · " + goalNumber(coefficient), value: $coefficient, in: 0.5...20, step: 0.5)
                if goal.weight > 0 {
                    let needed = (target * (goal.weight + coefficient) - goal.sum) / coefficient
                    if needed > 20 {
                        Text("Il faudrait " + goalNumber(needed) + "/20 sur une seule note.")
                        if target < 20 {
                            let count = max(1, Int(ceil((target * goal.weight - goal.sum) / (coefficient * (20 - target)))))
                            Text("Au moins \(count) note(s) de 20/20 avec ce coefficient.")
                        } else { Text("Une moyenne de 20/20 ne peut pas être atteinte avec un nombre fini de notes de 20/20.") }
                    } else if needed <= 0 {
                        Text("Même 0/20 suffirait avec ce coefficient.")
                    } else {
                        Text("Note nécessaire · " + goalNumber(needed) + "/20")
                    }
                } else { Text("Les évaluations chiffrées sont nécessaires pour estimer la prochaine note.") }
            }
            Text("Estimation à partir des notes et coefficients disponibles. Les règles de calcul de Pronote peuvent différer.")
                .font(.footnote).foregroundStyle(.secondary)
        }.navigationTitle(goal.subject)
    }
}
