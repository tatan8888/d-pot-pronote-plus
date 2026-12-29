import SwiftUI
import PhotosUI
import UIKit

struct ClassicHomework: View {
    @EnvironmentObject var style: ClassicStyle
    @EnvironmentObject var library: HomeworkLibrary
    @ObservedObject private var entSync = ENTHomeworkSync.shared
    let openENT: () -> Void
    @State private var weekly = false
    @State private var subject = "Toutes les matières"
    @State private var completed = true
    @State private var pending = true
    @State private var week = Date()
    @State private var detail: LocalHomework?

    private var subjects: [String] { Array(Set(library.items.map(\.subject))).sorted() }
    private var visible: [LocalHomework] {
        let cal = Calendar.current
        let interval = cal.dateInterval(of: .weekOfYear, for: week)
        return library.items.filter {
            (subject == "Toutes les matières" || $0.subject == subject) &&
            ($0.done ? completed : pending) &&
            (weekly ? (interval?.contains($0.dueDate) ?? false) : $0.dueDate >= cal.startOfDay(for: .now))
        }
    }
    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 0) {
                selector("À venir", active: !weekly) { weekly = false }
                selector("Hebdomadaire", active: weekly) { weekly = true }
            }
            Menu {
                Button("Toutes les matières") { subject = "Toutes les matières" }
                ForEach(subjects, id: \.self) { s in Button(s) { subject = s } }
            } label: { filterLabel(subject) }
            Menu {
                Button("Tous les thèmes") {}
            } label: { filterLabel("Tous les thèmes") }
            HStack {
                Spacer()
                Toggle("À faire", isOn: $pending).toggleStyle(.button)
                Toggle("Fait", isOn: $completed).toggleStyle(.button)
            }.tint(style.header)
            if weekly {
                PeriodSelector(title: ClassicDates.day(week), previous: { week = ClassicDates.adding(-7, to: week) },
                               next: { week = ClassicDates.adding(7, to: week) })
            }
            if visible.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "tray").font(.system(size: 54)).foregroundStyle(style.accent)
                    Text("Aucun travail à faire selon les critères choisis").multilineTextAlignment(.center)
                }.frame(maxWidth: .infinity).padding(35).modifier(ClassicSurface())
            }
            ForEach(visible) { item in
                VStack(spacing: 0) {
                    HStack(alignment: .top, spacing: 10) {
                        SubjectStripe(subject: item.subject).frame(height: 52)
                        Button { detail = item } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.subject).font(.headline).fixedSize(horizontal: false, vertical: true)
                                Text(ClassicDates.day(item.dueDate) + " · " + item.source)
                                    .font(.footnote).foregroundStyle(style.muted)
                                Text(item.instructions).font(.subheadline)
                                    .fixedSize(horizontal: false, vertical: true)
                            }.frame(maxWidth: .infinity, alignment: .leading)
                        }.buttonStyle(.plain)
                        Button { library.toggle(item.id) } label: {
                            Image(systemName: item.done ? "checkmark.circle.fill" : "circle")
                                .font(.title2).foregroundStyle(style.accent)
                        }.accessibilityLabel(item.done ? "Marquer à faire" : "Marquer comme fait")
                    }.padding(12)
                    ClassicDivider()
                }.modifier(ClassicSurface())
            }
            Button(action: openENT) {
                Label("Ouvrir le cahier de textes ENT", systemImage: "safari")
                    .frame(maxWidth: .infinity).padding(12)
            }.buttonStyle(.bordered).tint(style.accent)
            Text(entSync.status).font(.footnote).foregroundStyle(style.muted)
            if entSync.hasPage {
                Button("Synchroniser les devoirs ENT") { entSync.refresh() }
            }
        }
        .foregroundStyle(style.ink)
        .sheet(item: $detail) { item in
            NavigationStack {
                Form {
                    LabeledContent("Matière", value: item.subject)
                    LabeledContent("Pour le", value: ClassicDates.day(item.dueDate))
                    Text(item.instructions).textSelection(.enabled)
                    Button(item.done ? "Marquer à faire" : "Marquer comme fait") {
                        library.toggle(item.id); detail = nil
                    }
                    if item.source == "ENT" {
                        Button("Supprimer l’import", role: .destructive) { library.remove(item.id); detail = nil }
                    }
                }.navigationTitle("Travail à faire")
            }
        }
    }
    private func selector(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 7) {
                Text(title)
                Rectangle().fill(active ? style.accent : .clear).frame(height: 4)
            }.frame(maxWidth: .infinity)
        }.foregroundStyle(active ? style.accent : style.ink)
    }
    private func filterLabel(_ title: String) -> some View {
        HStack {
            Spacer(); Text(title).fontWeight(.semibold); Spacer()
            Image(systemName: "chevron.down").font(.caption)
        }.padding(12).overlay(style.shape.strokeBorder(style.border, lineWidth: 1))
    }
}

struct ClassicBulletin: View {
    @EnvironmentObject var style: ClassicStyle
    let period: PeriodItem?
    @State private var selected: SubjectAverageItem?
    var body: some View {
        VStack(spacing: 0) {
            if let period, !period.averages.isEmpty {
                ForEach(period.averages) { subject in
                    Button { selected = subject } label: {
                        HStack(alignment: .center, spacing: 10) {
                            SubjectStripe(subject: subject.subject).frame(height: 43)
                            Text(subject.subject).font(.system(size: style.fontSize, weight: .semibold))
                            Spacer()
                            if !subject.student.isEmpty { Text(subject.student).foregroundStyle(style.accent) }
                        }.padding(12)
                    }.buttonStyle(.plain)
                    ClassicDivider()
                }
            } else {
                Text("Aucun bilan disponible pour cette période.")
                    .padding(24).foregroundStyle(style.muted)
            }
        }
        .modifier(ClassicSurface())
        .sheet(item: $selected) { subject in
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        Text(subject.subject).font(.title2.bold())
                        Text("Appréciations").font(.headline)
                        Text(subject.appreciation?.isEmpty == false ? subject.appreciation! : "Aucune appréciation disponible dans les données reçues.")
                            .foregroundStyle(.secondary)
                        if !subject.student.isEmpty { LabeledContent("Moyenne", value: subject.student) }
                    }.padding()
                }.navigationTitle("Détails de la matière")
            }
            .presentationDetents([.medium, .large])
        }
    }
}

struct ClassicReportView: View {
    @EnvironmentObject var style: ClassicStyle
    let report: SchoolReport?
    @State private var selected: ReportSubject?
    private func move(_ offset: Int) {
        guard let report, let selected,
              let index = report.subjects.firstIndex(where: { $0.id == selected.id }),
              report.subjects.indices.contains(index + offset) else { return }
        self.selected = report.subjects[index + offset]
    }
    var body: some View {
        VStack(spacing: 0) {
            if let report, report.available {
                ForEach(report.subjects) { subject in
                    Button { selected = subject } label: {
                        HStack(spacing: 10) {
                            SubjectStripe(subject: subject.name).frame(height: 52)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(subject.name).font(.headline)
                                Text(subject.teachers.joined(separator: ", ")).font(.subheadline)
                            }
                            Spacer()
                            if !subject.average.isEmpty { Text(subject.average).font(.headline) }
                        }.padding(12)
                    }.buttonStyle(.plain)
                    ClassicDivider()
                }
                if !report.comments.isEmpty {
                    Text(report.comments.joined(separator: "\n\n")).padding(14)
                }
            } else {
                Text(report == nil ? "Chargement du bilan…" : "Ce bilan n’est pas publié ou accessible.")
                    .padding(24).foregroundStyle(style.muted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(ClassicSurface())
        .sheet(isPresented: Binding(get: { selected != nil }, set: { if !$0 { selected = nil } })) {
            if let subject = selected {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Spacer()
                    Text("Détails de la matière").font(.headline)
                    Spacer()
                    Button { selected = nil } label: { Image(systemName: "xmark") }
                }
                HStack {
                    Button { move(-1) } label: { Image(systemName: "chevron.left").padding(8) }
                    Menu {
                        ForEach(report?.subjects ?? []) { s in Button(s.name) { selected = s } }
                    } label: {
                        VStack {
                            Text(subject.name).fontWeight(.semibold)
                            Text(subject.teachers.joined(separator: ", ")).font(.subheadline)
                        }.frame(maxWidth: .infinity).padding(10)
                            .overlay(style.shape.strokeBorder(style.border, lineWidth: 1))
                    }
                    Button { move(1) } label: { Image(systemName: "chevron.right").padding(8) }
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Appréciations").font(.headline)
                        Text(subject.comments.isEmpty ? "Aucune appréciation publiée." : subject.comments.joined(separator: "\n\n"))
                            .textSelection(.enabled)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(20).padding(.top, 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .foregroundStyle(style.ink)
            .presentationDetents([.large])
            .presentationBackground(style.background)
            }
        }
    }
}

struct ClassicCarnetView: View {
    @EnvironmentObject var style: ClassicStyle
    let carnet: SchoolCarnet?
    @State private var kind: String?
    @State private var search = ""
    @State private var searching = false
    private var kinds: [String] { Array(Set((carnet?.events ?? []).map(\.kind))).sorted() }
    var body: some View {
        VStack(spacing: 12) {
            HStack {
                if kind != nil { Button { kind = nil; search = "" } label: { Image(systemName: "arrow.left") } }
                if searching {
                    TextField("Rechercher", text: $search).textFieldStyle(.roundedBorder)
                    Button("Fermer") { searching = false; search = "" }
                }
                Spacer()
                Button { searching.toggle(); search = "" } label: {
                    Image(systemName: "magnifyingglass").padding(12).background(style.header, in: Circle())
                        .foregroundStyle(.white)
                }
            }
            if let kind {
                Text(kind).font(.headline)
                ForEach((carnet?.events ?? []).filter {
                    $0.kind == kind && (search.isEmpty || $0.reasons.joined().localizedCaseInsensitiveContains(search) || $0.start.contains(search))
                }) { event in
                    VStack(alignment: .leading, spacing: 5) {
                        Text(event.start.replacingOccurrences(of: "T", with: " ").prefix(16)).font(.headline)
                        if !event.hours.isEmpty { Text(event.hours) }
                        if !event.reasons.isEmpty { Text("Motif : " + event.reasons.joined(separator: ", ")) }
                        Text(event.justified ? "Justifié" : "Non justifié").foregroundStyle(style.muted)
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(14).modifier(ClassicSurface())
                }
            } else if let carnet {
                ForEach(kinds.filter { search.isEmpty || $0.localizedCaseInsensitiveContains(search) }, id: \.self) { name in
                    let events = carnet.events.filter { $0.kind == name }
                    Button { kind = name } label: {
                        HStack {
                            Text(name).font(.headline)
                            Spacer()
                            Text("\(events.count)").foregroundStyle(style.accent)
                            Image(systemName: "chevron.right").font(.caption)
                        }.padding(14).modifier(ClassicSurface())
                    }.buttonStyle(.plain)
                }
                if carnet.events.isEmpty { Text("Aucun événement pour cette période.").foregroundStyle(style.muted).padding() }
            } else {
                Text("Chargement du carnet…").foregroundStyle(style.muted).padding()
            }
        }
    }
}

struct ClassicSettings: View {
    @EnvironmentObject var style: ClassicStyle
    @EnvironmentObject var api: APIClient
    @EnvironmentObject var appearance: AppearanceStore
    @ObservedObject private var entSync = ENTHomeworkSync.shared
    let subjects: [String]
    let openAccount: () -> Void
    let openENT: () -> Void
    @State private var notificationStatus = false
    @State private var photo: PhotosPickerItem?
    @State private var profilePhoto: PhotosPickerItem?
    @State private var profileError: String?
    @State private var prefs: [String: Bool] = [:]
    @State private var iconError: String?
    private func notification(_ title: String, _ key: String) -> some View {
        Toggle(title, isOn: Binding(get: { prefs[key] ?? true }, set: { value in
            prefs[key] = value
            let updated = prefs
            Task { await api.updatePreferences(updated) }
        }))
    }
    private func subjectColor(_ subject: String) -> some View {
        ColorPicker(subject, selection: Binding(
            get: { style.subjectColor(subject) },
            set: { style.preferences.subjectColors[subject] = $0.hexString }
        ), supportsOpacity: false)
    }
    private func icon(_ name: String?) {
        UIApplication.shared.setAlternateIconName(name) { error in
            if let error { Task { @MainActor in iconError = error.localizedDescription } }
        }
    }
    private func color(_ title: String, _ key: WritableKeyPath<ClassicPreferences, String>) -> some View {
        ColorPicker(title, selection: Binding(
            get: { Color(hex: style.preferences[keyPath: key]) },
            set: { style.preferences[keyPath: key] = $0.hexString; style.preferences.preset = "Personnalisé" }
        ), supportsOpacity: false)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            group("Apparence") {
                ForEach(["Classique", "Clair", "Liquid Glass", "Frutiger Aero", "Royal", "Persona 3", "Persona 4", "Persona 5"], id: \.self) { preset in
                    Button { style.apply(preset) } label: {
                        HStack {
                            Text(preset); Spacer()
                            if style.preferences.preset == preset { Image(systemName: "checkmark") }
                        }
                    }
                }
                color("Bandeau", \.header)
                color("Fond", \.background)
                color("Surfaces", \.surface)
                color("Texte accentué", \.accent)
                color("Bordures", \.border)
                Toggle("Motifs du bandeau", isOn: Binding(
                    get: { style.preferences.headerPattern != false },
                    set: { style.preferences.headerPattern = $0 }
                ))
                slider("Arrondi", value: $style.preferences.radius, range: 0...40)
                slider("Épaisseur des bords", value: $style.preferences.borderWidth, range: 0...5)
                Toggle("Liquid Glass", isOn: $style.preferences.glass)
                if style.preferences.glass {
                    slider("Opacité", value: $style.preferences.opacity, range: 0.15...1)
                }
                Toggle("Afficher un fond paysage", isOn: $style.preferences.wallpaper)
                if style.preferences.wallpaper {
                    slider("Flou du fond", value: $style.preferences.blur, range: 0...30)
                    Toggle("Utiliser mon image", isOn: $style.preferences.personalWallpaper)
                    if style.preferences.personalWallpaper {
                        PhotosPicker(selection: $photo, matching: .images) {
                            Label("Choisir une image", systemImage: "photo")
                        }
                    } else {
                        Picker("Fond", selection: Binding(
                            get: { style.preferences.wallpaperTheme ?? "Frutiger Aero" },
                            set: { style.preferences.wallpaperTheme = $0 }
                        )) {
                            ForEach(ThemeWallpaper.names, id: \.self) { Text($0).tag($0) }
                        }
                        Toggle("Animer le fond", isOn: Binding(
                            get: { style.preferences.animatedWallpaper != false },
                            set: { style.preferences.animatedWallpaper = $0 }
                        ))
                    }
                }
                Toggle("Animations", isOn: $style.preferences.animations)
                slider("Taille du texte", value: $style.preferences.textSize, range: 14...25)
                Toggle("Affichage compact", isOn: $style.preferences.compact)
            }
            group("Options supplémentaires") {
                Toggle("Courbes des notes", isOn: $style.preferences.charts)
                Text("Les courbes s’affichent dans Mes notes lorsque des évaluations sont disponibles.")
                    .font(.footnote).foregroundStyle(style.muted)
            }
            group("Outils et accueil") {
                StudySettingsView()
            }
            if !subjects.isEmpty {
                group("Couleurs des matières") {
                    ForEach(subjects, id: \.self) { subject in subjectColor(subject) }
                    Button("Rétablir les couleurs") { style.preferences.subjectColors = [:] }
                }
            }
            group("Icône de l’application") {
                Image("PronoteMark").resizable().scaledToFit().frame(width: 48, height: 48)
                Button("Icône classique") { icon(nil) }
                Button("Icône Royal") { icon("Royal") }
                Button("Icône Nuit") { icon("Nuit") }
                Button("Icône Frutiger Aero") { icon("Aero") }
                if let iconError { Text(iconError).font(.footnote) }
            }
            group("Photo de profil") {
                PhotosPicker(selection: $profilePhoto, matching: .images) {
                    Label("Choisir une photo", systemImage: "photo")
                }
                Button("Utiliser la photo Pronote") {
                    do { try style.setProfileImage(nil); profileError = nil }
                    catch { profileError = error.localizedDescription }
                }
                if let profileError { Text(profileError).font(.footnote).foregroundStyle(.red) }
            }
            group("Connexions") {
                Button("Configurer Pronote", action: openAccount)
                Button("Mon ENT Occitanie", action: openENT)
                Text(entSync.status).font(.footnote).foregroundStyle(style.muted)
                if entSync.hasPage {
                    Button("Synchroniser les devoirs ENT") { entSync.refresh() }
                    Button("Arrêter la synchronisation ENT", role: .destructive) { entSync.forget() }
                }
            }
            group("Notifications") {
                notification("Nouvelles notes", "grades")
                notification("Moyennes", "averages")
                notification("Emploi du temps", "timetable")
                notification("Devoirs", "homework")
                notification("Annonces", "announcements")
                notification("Vie scolaire", "school_life")
                Button("Autoriser les notifications") {
                    Task { await api.requestLocalPermission(); notificationStatus = true }
                }
                if notificationStatus { Text("Vérifie les autorisations dans les réglages iOS.").font(.footnote) }
                Toggle("Push APNs", isOn: Binding(get: { api.pushEnabled }, set: { value in Task { await api.setPushEnabled(value) } }))
                Text("Les push nécessitent un serveur et une signature Apple autorisée.").font(.footnote).foregroundStyle(style.muted)
                if let status = api.pushStatus { Text(status).font(.footnote) }
            }
        }.foregroundStyle(style.ink).tint(style.accent)
        .task {
            if let saved: [String: Bool] = try? await api.fetch("/notifications/preferences") { prefs = saved }
        }
        .onChange(of: photo) { _, item in
            Task {
                guard let item, let data = try? await item.loadTransferable(type: Data.self) else { return }
                try? appearance.setWallpaper(data)
            }
        }
        .onChange(of: profilePhoto) { _, item in
            Task { @MainActor in
                guard let item, let data = try? await item.loadTransferable(type: Data.self) else { return }
                do { try style.setProfileImage(data); profileError = nil }
                catch { profileError = error.localizedDescription }
                profilePhoto = nil
            }
        }
    }
    private func group<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.title3.bold()).foregroundStyle(style.accent)
            content()
        }.frame(maxWidth: .infinity, alignment: .leading).padding(14).modifier(ClassicSurface())
    }
    private func slider(_ label: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading) {
            Text(label + " · " + value.wrappedValue.formatted(.number.precision(.fractionLength(1))))
            Slider(value: value, in: range)
        }
    }
}
