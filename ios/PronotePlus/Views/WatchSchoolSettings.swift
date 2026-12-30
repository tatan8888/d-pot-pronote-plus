import SwiftUI

struct WatchSchoolSettings: View {
    @AppStorage("watch.schedule") private var schedule = true
    @AppStorage("watch.homework") private var homework = true
    @AppStorage("watch.grades") private var grades = true
    @AppStorage("watch.theme") private var theme: WatchSchoolSnapshot.Theme = .classic
    @AppStorage("watch.background") private var background: WatchSchoolSnapshot.Background = .gradient
    @AppStorage("watch.animations") private var animations = true
    @AppStorage("watch.alerts.cancellations") private var cancellations = true
    @AppStorage("watch.alerts.rooms") private var rooms = true
    @AppStorage("watch.alerts.times") private var times = true
    @AppStorage("watch.alerts.absences") private var absences = true
    @State private var showPreview = false
    let onChange: () -> Void

    static var options: WatchSchoolSnapshot.Options {
        let defaults = UserDefaults.standard
        return .init(schedule: defaults.object(forKey: "watch.schedule") as? Bool ?? true,
                     homework: defaults.object(forKey: "watch.homework") as? Bool ?? true,
                     grades: defaults.object(forKey: "watch.grades") as? Bool ?? true,
                     appearance: .init(theme: WatchSchoolSnapshot.Theme(rawValue: defaults.string(forKey: "watch.theme") ?? "") ?? .classic,
                                       background: WatchSchoolSnapshot.Background(rawValue: defaults.string(forKey: "watch.background") ?? "") ?? .gradient,
                                       animations: defaults.object(forKey: "watch.animations") as? Bool ?? true))
    }

    private var selection: WatchSchoolSnapshot.Options {
        .init(schedule: schedule, homework: homework, grades: grades,
              appearance: .init(theme: theme, background: background, animations: animations))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            Label("Apple Watch", systemImage: "applewatch").font(.headline)
            Toggle("Cours et salle", isOn: $schedule)
            Toggle("Devoirs", isOn: $homework)
            Toggle("Notes et moyennes", isOn: $grades)
            appearanceControls
            alertControls
            Text("Les réglages et la copie des données sont envoyés à la montre lorsqu’elle est disponible.")
                .font(.footnote).foregroundStyle(.secondary)
        }
        .padding(14).modifier(ClassicSurface())
        .onChange(of: selection) { _, _ in onChange() }
        .sheet(isPresented: $showPreview) {
            WatchSchoolPreview(options: selection)
        }
    }

    @ViewBuilder private var appearanceControls: some View {
        Picker("Thème Watch", selection: $theme) {
            ForEach(WatchSchoolSnapshot.Theme.allCases) { Text($0.rawValue).tag($0) }
        }
        Picker("Fond Watch", selection: $background) {
            ForEach(WatchSchoolSnapshot.Background.allCases) { Text($0.rawValue).tag($0) }
        }
        Toggle("Animations", isOn: $animations)
        Button("Aperçu interactif") { showPreview = true }
    }

    private var alertControls: some View {
        DisclosureGroup("Alertes de cours sur iPhone et Watch") {
            Toggle("Professeur absent", isOn: $absences)
            Toggle("Cours annulé ou retiré", isOn: $cancellations)
            Toggle("Changement de salle", isOn: $rooms)
            Toggle("Changement d’horaire", isOn: $times)
            Text("Ces réglages filtrent les alertes locales Pronote+. Active aussi leur recopie dans Watch → Notifications.")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }
}

private struct WatchSchoolPreview: View {
    let options: WatchSchoolSnapshot.Options
    @Environment(\.dismiss) private var dismiss
    @State private var offline = false
    @State private var demo = WatchSchoolSnapshot.demo()
    @State private var previewAppearance: WatchSchoolSnapshot.Appearance?

    var body: some View {
        NavigationStack {
            ViewThatFits(in: .vertical) {
                controls
                ScrollView { controls }
            }
            .padding()
            .navigationTitle("Aperçu Apple Watch")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fermer") { dismiss() } } }
        }
    }

    private var controls: some View {
        VStack(spacing: 18) {
            WatchSchoolScreen(data: demo, options: options, phoneReachable: !offline, onRefresh: {
                demo = WatchSchoolSnapshot.demo()
            }, onHomework: { task in
                if let index = demo.homework.firstIndex(where: { $0.id == task.id }) {
                    demo.homework[index].done.toggle()
                }
            }, appearanceOverride: previewAppearance, onAppearance: { previewAppearance = $0 })
            .frame(width: 208, height: 245)
            .clipShape(RoundedRectangle(cornerRadius: 35))
            .padding(8)
            .background(.black, in: RoundedRectangle(cornerRadius: 43))
            Toggle("Simuler le mode hors ligne", isOn: $offline)
            Text("Données fictives · touche les rubriques pour essayer l’app.")
                .font(.footnote).foregroundStyle(.secondary)
        }.frame(maxWidth: 350).padding(.vertical)
    }

}
