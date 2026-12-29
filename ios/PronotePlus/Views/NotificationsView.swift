import SwiftUI

struct NotificationsView: View {
    @EnvironmentObject var api: APIClient
    @State private var items: [NotificationItem] = []
    @State private var showPreferences = false
    @State private var prefs: [String: Bool] = [
        "grades": true,
        "averages": true,
        "timetable": true,
        "homework": true,
        "announcements": true,
        "school_life": true,
    ]

    var body: some View {
        NavigationStack {
            Group {
                if items.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "bell.slash")
                            .font(.largeTitle)
                            .foregroundStyle(.secondary)
                        Text("Aucune notification")
                            .font(.headline)
                        Text("Les alertes Pronote apparaîtront ici.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding()
                } else {
                    List(items) { item in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(item.title).font(.headline)
                                Spacer()
                                Text(item.category)
                                    .font(.caption2)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(.indigo.opacity(0.2), in: Capsule())
                            }
                            Text(item.body)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Text(item.createdAt.prefix(16).replacingOccurrences(of: "T", with: " "))
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
            .navigationTitle("Notifications")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showPreferences = true
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                    }
                }
            }
            .sheet(isPresented: $showPreferences) {
                NavigationStack {
                    Form {
                        Toggle("Nouvelles notes", isOn: binding(for: "grades"))
                        Toggle("Moyennes", isOn: binding(for: "averages"))
                        Toggle("Emploi du temps", isOn: binding(for: "timetable"))
                        Toggle("Devoirs", isOn: binding(for: "homework"))
                        Toggle("Annonces", isOn: binding(for: "announcements"))
                        Toggle("Vie scolaire", isOn: binding(for: "school_life"))
                    }
                    .navigationTitle("Catégories")
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("Fermer") { showPreferences = false }
                        }
                    }
                }
            }
            .refreshable { await load() }
            .task(id: api.isConnected) { await load() }
        }
    }

    private func binding(for key: String) -> Binding<Bool> {
        Binding(
            get: { prefs[key] ?? true },
            set: { newValue in
                prefs[key] = newValue
                Task { await api.updatePreferences(prefs) }
            }
        )
    }

    private func load() async {
        if let res: NotificationsResponse = try? await api.fetch("/notifications") {
            items = res.notifications
        }
        if let serverPrefs: [String: Bool] = try? await api.fetch("/notifications/preferences") {
            prefs = serverPrefs
        }
    }
}
