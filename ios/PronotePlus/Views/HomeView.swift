import SwiftUI

struct HomeView: View {
    @EnvironmentObject var api: APIClient
    @Binding var showSettings: Bool
    @State private var dashboard: DashboardResponse?
    @State private var isLoading = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if !api.isConnected {
                        VStack(spacing: 12) {
                            Image(systemName: "qrcode.viewfinder")
                                .font(.system(size: 44))
                                .foregroundStyle(.indigo)
                            Text("Compte Pronote non connecté")
                                .font(.headline)
                            Text("Connectez votre serveur Android et scannez votre QR code Pronote.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                            Button("Configurer / Scanner QR") {
                                showSettings = true
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.indigo)
                        }
                        .padding()
                        .frame(maxWidth: .infinity)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
                    } else if let dash = dashboard {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Moyenne générale")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                Text(dash.overallAverage.isEmpty ? "—" : "\(dash.overallAverage) / 20")
                                    .font(.system(size: 32, weight: .bold, design: .rounded))
                            }
                            Spacer()
                            Image(systemName: "graduationcap.fill")
                                .font(.largeTitle)
                                .foregroundStyle(.indigo)
                        }
                        .padding()
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))

                        VStack(alignment: .leading, spacing: 10) {
                            Text("Prochains cours")
                                .font(.headline)
                            if dash.nextLessons.isEmpty {
                                Text("Aucun cours à venir")
                                    .foregroundStyle(.secondary)
                            } else {
                                ForEach(dash.nextLessons) { lesson in
                                    HStack {
                                        VStack(alignment: .leading) {
                                            Text(lesson.subject)
                                                .fontWeight(.semibold)
                                                .strikethrough(lesson.cancelled)
                                            Text("\(lesson.room.isEmpty ? "Salle ?" : lesson.room) • \(lesson.teacher)")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        if lesson.cancelled {
                                            Text("Annulé")
                                                .font(.caption2.bold())
                                                .padding(.horizontal, 8)
                                                .padding(.vertical, 4)
                                                .background(.red.opacity(0.2), in: Capsule())
                                                .foregroundStyle(.red)
                                        }
                                    }
                                    .padding(.vertical, 4)
                                }
                            }
                        }
                        .padding()
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))

                        VStack(alignment: .leading, spacing: 10) {
                            Text("Devoirs à faire")
                                .font(.headline)
                            if dash.upcomingHomework.isEmpty {
                                Text("Aucun devoir à venir")
                                    .foregroundStyle(.secondary)
                            } else {
                                ForEach(dash.upcomingHomework) { hw in
                                    VStack(alignment: .leading, spacing: 4) {
                                        HStack {
                                            Text(hw.subject).fontWeight(.semibold)
                                            Spacer()
                                            Text(hw.date).font(.caption).foregroundStyle(.secondary)
                                        }
                                        Text(hw.description)
                                            .font(.subheadline)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(2)
                                    }
                                    .padding(.vertical, 4)
                                }
                            }
                        }
                        .padding()
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
                    }
                }
                .padding()
            }
            .navigationTitle(api.studentName.isEmpty ? "Pronote+" : api.studentName)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "gearshape.fill")
                    }
                }
            }
            .refreshable {
                await load()
            }
            .task(id: api.isConnected) {
                await load()
            }
        }
    }

    private func load() async {
        guard api.isConnected else { return }
        isLoading = true
        defer { isLoading = false }
        dashboard = try? await api.fetch("/dashboard")
    }
}
