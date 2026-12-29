import SwiftUI

struct StudySettingsView: View {
    @EnvironmentObject private var study: StudyPreferences
    @EnvironmentObject private var api: APIClient
    @ObservedObject private var exporter = StudyCalendarExporter.shared
    @State private var requestingCalendar = false
    @State private var permissionMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle("Prochain cours et compte à rebours", isOn: $study.options.nextClass)
            Toggle("Simulateur de notes", isOn: $study.options.simulator)
            Toggle("Objectifs de moyenne par matière", isOn: Binding(
                get: { study.options.goals ?? false }, set: { study.options.goals = $0 }
            ))
            Toggle("Planning intelligent", isOn: $study.options.planner)
            if study.options.planner {
                Stepper("Durée proposée · \(study.options.sessionMinutes) min", value: $study.options.sessionMinutes,
                        in: 5...90, step: 5)
            }
            Toggle("Compte à rebours des vacances", isOn: $study.options.vacation)
            if study.options.vacation {
                Picker("Zone scolaire", selection: $study.options.zone) {
                    ForEach(["A", "B", "C", "Corse"], id: \.self) { Text($0 == "Corse" ? $0 : "Zone " + $0).tag($0) }
                }
                Text("Dates officielles de l’Éducation nationale.").font(.footnote).foregroundStyle(.secondary)
            }
            Toggle("Synchroniser avec Calendrier Apple", isOn: Binding(
                get: { study.options.calendar },
                set: { enabled in
                    if !enabled { study.options.calendar = false; return }
                    guard !requestingCalendar else { return }
                    requestingCalendar = true
                    Task { @MainActor in
                        let allowed = await exporter.authorize()
                        requestingCalendar = false
                        study.options.calendar = allowed
                        permissionMessage = allowed ? nil : "Autorise l’accès aux calendriers dans les réglages iOS."
                    }
                }
            )).disabled(requestingCalendar)
            if study.options.calendar {
                Button("Synchroniser maintenant") { Task { await exporter.refresh(api: api, force: true) } }
                Text("Un calendrier Pronote+ est créé. Désactiver l’option arrête les mises à jour et conserve les événements.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if let permissionMessage { Text(permissionMessage).font(.footnote).foregroundStyle(.secondary) }
            if !exporter.status.isEmpty { Text(exporter.status).font(.footnote).foregroundStyle(.secondary) }
            Divider()
            Text("Sections de l’accueil").font(.headline)
            Text("Affiche ou masque les sections et change leur ordre.").font(.footnote).foregroundStyle(.secondary)
            ForEach(study.options.homeOrder.compactMap(StudyHomeSection.init(rawValue:))) { section in
                HStack {
                    Toggle(section.title, isOn: Binding(
                        get: { !study.options.hiddenSections.contains(section.rawValue) },
                        set: { visible in
                            if visible { study.options.hiddenSections.remove(section.rawValue) }
                            else { study.options.hiddenSections.insert(section.rawValue) }
                        }
                    ))
                    Button { study.move(section, by: -1) } label: { Image(systemName: "chevron.up") }
                        .accessibilityLabel("Monter " + section.title)
                    Button { study.move(section, by: 1) } label: { Image(systemName: "chevron.down") }
                        .accessibilityLabel("Descendre " + section.title)
                }
            }
            Button("Rétablir l’ordre par défaut") {
                study.options.homeOrder = StudyHomeSection.allCases.map(\.rawValue)
                study.options.hiddenSections = []
            }
        }
    }
}
