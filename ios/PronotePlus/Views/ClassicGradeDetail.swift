import SwiftUI
import Charts

extension GradeItem {
    func formattedScore(_ value: String) -> String {
        guard !value.contains("/"), let number = Double(value.replacingOccurrences(of: ",", with: ".")) else { return value }
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "fr_FR")
        formatter.minimumFractionDigits = 2
        formatter.maximumFractionDigits = 2
        let score = formatter.string(from: NSNumber(value: number)) ?? value
        return outOf.isEmpty ? score : score + "/" + outOf
    }
    var displayValue: String {
        let value = grade.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = value.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
        if normalized.contains("absent") || normalized == "abs" { return "Abs" }
        if normalized.contains("non note") || normalized == "n.not" || value.isEmpty { return "Non noté" }
        guard gradeNum != nil else { return value }
        return formattedScore(value)
    }
}

@MainActor
final class GradePreviewStore: ObservableObject {
    @Published private var values: [String: String] {
        didSet { UserDefaults.standard.set(values, forKey: "grade.localPreviews") }
    }
    init() { values = UserDefaults.standard.dictionary(forKey: "grade.localPreviews") as? [String: String] ?? [:] }
    private func key(_ grade: GradeItem, _ scope: String) -> String { scope + "|" + grade.id + "|" + grade.date }
    func value(_ grade: GradeItem, scope: String) -> String? { values[key(grade, scope)] }
    func set(_ value: String?, grade: GradeItem, scope: String) { values[key(grade, scope)] = value }
    func display(_ grade: GradeItem, scope: String) -> String {
        guard let value = value(grade, scope: scope) else { return grade.displayValue }
        return value + "/" + grade.outOf
    }
}

private struct GradeComparison: Identifiable {
    let id: String
    let value: Double
}

struct ClassicGradeDetail: View {
    @EnvironmentObject var previews: GradePreviewStore
    @EnvironmentObject var style: ClassicStyle
    @Environment(\.dismiss) private var dismiss
    let grade: GradeItem
    let scope: String
    @State private var editing = false
    @State private var draft = ""
    @State private var validation: String?
    private var comparison: [GradeComparison] {
        guard let number = grade.gradeNum, grade.outOfNum > 0 else { return [] }
        var points = [GradeComparison(id: "Ma note", value: number / grade.outOfNum * 20)]
        let average = grade.average.split(separator: "/").first.map(String.init) ?? ""
        if let n = Double(average.replacingOccurrences(of: ",", with: ".")) {
            points.append(GradeComparison(id: "Classe", value: n / grade.outOfNum * 20))
        }
        return points
    }
    var body: some View {
        NavigationStack {
            Form {
                Section("Évaluation") {
                    LabeledContent("Matière", value: grade.subject)
                    if let title = grade.title, !title.isEmpty { Text(title) }
                    LabeledContent("Date", value: grade.date)
                    LabeledContent("Note affichée", value: previews.display(grade, scope: scope))
                    if previews.value(grade, scope: scope) != nil {
                        LabeledContent("Note Pronote", value: grade.displayValue)
                    }
                    LabeledContent("Coefficient", value: grade.coefficient.formatted())
                    if !grade.average.isEmpty { LabeledContent("Moyenne classe", value: grade.formattedScore(grade.average)) }
                    if let maximum = grade.classMax, !maximum.isEmpty { LabeledContent("Meilleure note de la classe", value: grade.formattedScore(maximum)) }
                    if let minimum = grade.classMin, !minimum.isEmpty { LabeledContent("Note la plus basse", value: grade.formattedScore(minimum)) }
                    if !grade.comment.isEmpty { Text(grade.comment) }
                }
                if style.preferences.charts {
                Section("Comparaison sur 20") {
                    if comparison.isEmpty {
                        Text("Aucune note chiffrée pour cette évaluation.").foregroundStyle(.secondary)
                    } else {
                        Chart(comparison) { point in
                            BarMark(x: .value("Évaluation", point.id), y: .value("Note", point.value))
                                .foregroundStyle(by: .value("Série", point.id))
                                .annotation(position: .top) { Text(point.value.formatted(.number.precision(.fractionLength(1)))).font(.caption) }
                        }.chartYScale(domain: 0...20).frame(height: 180)
                        Text("Données Pronote ramenées sur 20.").font(.caption).foregroundStyle(.secondary)
                    }
                }
                }
                Section("Aperçu local") {
                    Text("Cet aperçu change uniquement l’affichage dans Pronote+. La note officielle reste inchangée.")
                        .font(.footnote).foregroundStyle(.secondary)
                    if editing {
                        TextField("Note sur " + grade.outOf, text: $draft).keyboardType(.decimalPad)
                        Button("Appliquer l’aperçu") {
                            let value = draft.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard let n = Double(value.replacingOccurrences(of: ",", with: ".")),
                                  n.isFinite, n >= 0, n <= grade.outOfNum else {
                                validation = "Saisis une note comprise dans le barème."
                                return
                            }
                            previews.set(value, grade: grade, scope: scope)
                            editing = false; validation = nil
                        }
                    } else if grade.gradeNum != nil, grade.outOfNum > 0 {
                        Button("Modifier l’aperçu") { draft = previews.value(grade, scope: scope) ?? grade.grade; editing = true }
                    }
                    if let validation { Text(validation).foregroundStyle(.red) }
                    if previews.value(grade, scope: scope) != nil {
                        Button("Restaurer la note officielle", role: .destructive) {
                            previews.set(nil, grade: grade, scope: scope); editing = false; validation = nil
                        }
                    }
                }
            }
            .navigationTitle("Détail de la note")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fermer") { dismiss() } } }
        }
    }
}
