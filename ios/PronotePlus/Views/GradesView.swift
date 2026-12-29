import Charts
import SwiftUI

struct GradesView: View {
    @EnvironmentObject var api: APIClient
    @State private var data: GradesResponse?
    @State private var selectedPeriodIndex = 0

    var body: some View {
        NavigationStack {
            Group {
                if let periods = data?.periods, !periods.isEmpty {
                    let period = periods[min(selectedPeriodIndex, periods.count - 1)]
                    List {
                        if periods.count > 1 {
                            Picker("Période", selection: $selectedPeriodIndex) {
                                ForEach(periods.indices, id: \.self) { idx in
                                    Text(periods[idx].name).tag(idx)
                                }
                            }
                            .pickerStyle(.segmented)
                        }

                        if !period.grades.isEmpty {
                            Section("Évolution des notes") {
                                Chart(period.grades.reversed()) { g in
                                    if let val = g.gradeNum {
                                        let normalized = (val / max(g.outOfNum, 1)) * 20.0
                                        LineMark(
                                            x: .value("Date", g.date),
                                            y: .value("Note /20", normalized)
                                        )
                                        .foregroundStyle(.indigo)
                                        PointMark(
                                            x: .value("Date", g.date),
                                            y: .value("Note /20", normalized)
                                        )
                                        .foregroundStyle(.indigo)
                                    }
                                }
                                .frame(height: 180)
                            }
                        }

                        Section("Moyennes par matière") {
                            ForEach(period.averages) { avg in
                                HStack {
                                    Text(avg.subject)
                                    Spacer()
                                    Text(avg.student)
                                        .fontWeight(.bold)
                                    Text("(classe \(avg.classAverage))")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }

                        Section("Dernières notes") {
                            ForEach(period.grades) { g in
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Text(g.subject).fontWeight(.semibold)
                                        Spacer()
                                        Text("\(g.grade)/\(g.outOf)")
                                            .font(.headline)
                                            .foregroundStyle(.indigo)
                                    }
                                    HStack {
                                        Text("Coeff. \(String(format: "%.1f", g.coefficient))")
                                        if !g.average.isEmpty {
                                            Text("• Classe : \(g.average)")
                                        }
                                        Spacer()
                                        Text(g.date)
                                    }
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    if !g.comment.isEmpty {
                                        Text(g.comment)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .padding(.vertical, 2)
                            }
                        }
                    }
                } else {
                    VStack(spacing: 12) {
                        Image(systemName: "chart.bar")
                            .font(.largeTitle)
                            .foregroundStyle(.secondary)
                        Text("Aucune note")
                            .font(.headline)
                        Text("Connectez votre compte Pronote pour voir vos notes.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding()
                }
            }
            .navigationTitle("Notes")
            .refreshable { await load() }
            .task(id: api.isConnected) { await load() }
        }
    }

    private func load() async {
        guard api.isConnected else { return }
        data = try? await api.fetch("/grades")
    }
}
