import SwiftUI
import WidgetKit
import PhotosUI

private enum Page: String, CaseIterable, Identifiable {
    case home = "Accueil", grades = "Notes", timetable = "Cours", alerts = "Alertes", settings = "Réglages"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .home: return "house.fill"
        case .grades: return "chart.bar.xaxis"
        case .timetable: return "calendar"
        case .alerts: return "bell.fill"
        case .settings: return "slider.horizontal.3"
        }
    }
}

struct ContentView: View {
    @EnvironmentObject private var api: APIClient
    @EnvironmentObject private var appearance: AppearanceStore
    @ObservedObject private var live = ScheduleLiveController.shared
    @State private var page: Page = .home
    @State private var showAccount = false
    @State private var dashboard: DashboardResponse?
    @State private var grades: GradesResponse?
    @State private var lessons: [LessonItem] = []
    @State private var alerts: [NotificationItem] = []
    @State private var message: String?
    @State private var loading = false

    var body: some View {
        ZStack {
            AppBackdrop()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    heading
                    if page == .settings {
                        AppearanceSettings(showAccount: $showAccount)
                    } else if !api.isConnected {
                        GlassPanel {
                            VStack(alignment: .leading, spacing: 12) {
                                Label("Ton espace scolaire", systemImage: "sparkles")
                                    .font(.title2.bold())
                                Text("Connecte ton compte Pronote pour retrouver tes cours et tes notes.")
                                    .font(.subheadline)
                                Button("Connecter mon compte") { showAccount = true }
                                    .buttonStyle(GlossButtonStyle())
                                if let error = api.lastError {
                                    Text(error).font(.footnote)
                                }
                            }.frame(maxWidth: .infinity, alignment: .leading)
                        }
                    } else {
                        if loading { ProgressView().tint(.white) }
                        if let message {
                            GlassPanel {
                                Text(message).font(.footnote).frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                        pageContent
                        Button {
                            Task { await load() }
                        } label: {
                            Label("Actualiser", systemImage: "arrow.clockwise")
                        }
                        .buttonStyle(GlossButtonStyle())
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 14)
                .padding(.bottom, 24)
            }
            .refreshable { await load() }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { navigation }
        .sheet(isPresented: $showAccount, onDismiss: {
            Task { await api.checkStatus() }
        }) {
            AccountConnectionView()
                .environmentObject(api)
                .environmentObject(appearance)
        }
        .task(id: "\(page.rawValue)-\(api.isConnected)") { await load() }
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Image(systemName: "graduationcap.fill")
                Text("PRONOTE+").tracking(3)
            }
            .font(.caption.weight(.heavy))
            .foregroundStyle(.white.opacity(0.9))
            Text(page.rawValue)
                .font(.system(size: 43, weight: .black, design: .rounded))
                .italic(appearance.theme == .royal)
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.32), radius: 5, x: 0, y: 3)
                .accessibilityAddTraits(.isHeader)
            if page == .home {
                Text(Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide)).capitalized)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .shadow(radius: 3)
            }
        }
    }

    private var navigation: some View {
        HStack(spacing: 2) {
            ForEach(Page.allCases) { item in
                Button {
                    withAnimation(appearance.animations ? .spring(response: 0.3, dampingFraction: 0.8) : nil) {
                        page = item
                    }
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: item.symbol).font(.system(size: 19, weight: .semibold))
                        Text(item.rawValue).font(.system(size: 10, weight: .bold))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
                    .foregroundStyle(page == item ? Color.white : Color.primary)
                    .background {
                        if page == item {
                            Capsule().fill(appearance.accent.gradient)
                        }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(page == item ? [.isSelected] : [])
            }
        }
        .padding(6)
        .modifier(NavigationGlass())
        .padding(.horizontal, 12)
        .padding(.bottom, 4)
    }

    @ViewBuilder private var pageContent: some View {
        switch page {
        case .home:
            if let dashboard {
                GlassPanel {
                    VStack(alignment: .leading, spacing: 6) {
                        Label("Moyenne générale", systemImage: "chart.line.uptrend.xyaxis").font(.subheadline.bold())
                        Text(dashboard.overallAverage.isEmpty ? "—" : "\(dashboard.overallAverage) / 20")
                            .font(.system(size: 34, weight: .heavy, design: .rounded))
                        Text(dashboard.studentName).font(.caption)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
                Button {
                    if live.active {
                        Task { await live.stop() }
                    } else {
                        live.start(dashboard.nextLessons)
                    }
                } label: {
                    Label(live.active ? "Arrêter l’activité en direct" : "Afficher sur l’écran verrouillé", systemImage: "lock.rectangle")
                }
                .buttonStyle(GlossButtonStyle())
                if let error = live.error { Text(error).font(.footnote).foregroundStyle(.white) }
                GlassPanel {
                    VStack(alignment: .leading, spacing: 12) {
                        Label("Prochains cours", systemImage: "clock.fill").font(.title3.bold())
                        if dashboard.nextLessons.isEmpty { Text("Aucun cours à venir").font(.subheadline) }
                        ForEach(dashboard.nextLessons) { LessonRow(lesson: $0) }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
                GlassPanel {
                    VStack(alignment: .leading, spacing: 10) {
                        Label("Devoirs", systemImage: "book.closed.fill").font(.title3.bold())
                        if dashboard.upcomingHomework.isEmpty { Text("Aucun devoir à venir").font(.subheadline) }
                        ForEach(dashboard.upcomingHomework) { hw in
                            VStack(alignment: .leading, spacing: 3) {
                                Text(hw.subject).font(.headline)
                                Text(hw.description).font(.subheadline)
                                Text(hw.date).font(.caption)
                            }
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        case .grades:
            if let grades {
                ForEach(grades.periods) { period in
                    GlassPanel {
                        VStack(alignment: .leading, spacing: 12) {
                            Text(period.name).font(.title3.bold())
                            Text("Moyenne \(period.overallAverage) / 20").font(.headline)
                            ForEach(period.averages) { avg in
                                HStack { Text(avg.subject); Spacer(); Text(avg.student).bold() }.font(.subheadline)
                            }
                            ForEach(period.grades) { grade in
                                HStack {
                                    VStack(alignment: .leading) {
                                        Text(grade.subject).font(.headline)
                                        Text(grade.date).font(.caption)
                                    }
                                    Spacer()
                                    Text("\(grade.grade)/\(grade.outOf)").font(.title3.bold())
                                }
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        case .timetable:
            if lessons.isEmpty { emptyPanel("Aucun cours disponible", symbol: "calendar") }
            ForEach(lessons) { lesson in
                GlassPanel { LessonRow(lesson: lesson).frame(maxWidth: .infinity, alignment: .leading) }
            }
        case .alerts:
            if alerts.isEmpty { emptyPanel("Aucune alerte pour le moment", symbol: "bell.slash") }
            ForEach(alerts) { alert in
                GlassPanel {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(alert.title).font(.headline)
                        Text(alert.body).font(.subheadline)
                        Text(alert.createdAt.prefix(16).replacingOccurrences(of: "T", with: " ")).font(.caption)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        case .settings: EmptyView()
        }
    }

    private func emptyPanel(_ title: String, symbol: String) -> some View {
        GlassPanel { Label(title, systemImage: symbol).frame(maxWidth: .infinity, alignment: .leading) }
    }

    private func load() async {
        guard api.isConnected, page != .settings else { return }
        loading = true
        message = nil
        defer { loading = false }
        do {
            switch page {
            case .home:
                dashboard = try await api.fetch("/dashboard")
                if let dashboard {
                    SharedSchedule.save(dashboard.nextLessons)
                    await live.update(dashboard.nextLessons)
                    if let week: TimetableResponse = try? await api.fetch("/timetable?days=7") {
                        SharedSchedule.save(week.lessons)
                        await live.update(week.lessons)
                    }
                }
            case .grades: grades = try await api.fetch("/grades")
            case .timetable:
                let result: TimetableResponse = try await api.fetch("/timetable?days=7")
                lessons = result.lessons
                SharedSchedule.save(lessons)
                    await live.update(lessons)
            case .alerts:
                let result: NotificationsResponse = try await api.fetch("/notifications")
                alerts = result.notifications
            case .settings: break
            }
        } catch { message = error.localizedDescription }
    }
}

private struct NavigationGlass: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffect(.regular, in: .rect(cornerRadius: 28))
        } else {
            content.background(.regularMaterial, in: Capsule())
        }
    }
}

struct LessonRow: View {
    let lesson: LessonItem
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: lesson.cancelled ? "xmark.circle.fill" : "book.fill")
                .font(.title3)
                .frame(width: 38, height: 38)
                .background(.white.opacity(0.18), in: Circle())
            VStack(alignment: .leading, spacing: 3) {
                Text(lesson.subject).font(.headline).strikethrough(lesson.cancelled)
                Text("\(lesson.room.isEmpty ? "Salle à préciser" : lesson.room) · \(lesson.teacher.isEmpty ? "Prof à préciser" : lesson.teacher)")
                    .font(.subheadline)
                Text(lesson.start.replacingOccurrences(of: "T", with: " ").prefix(16))
                    .font(.caption.weight(.semibold))
            }
            Spacer(minLength: 0)
        }
    }
}

private struct AppearanceSettings: View {
    @EnvironmentObject private var appearance: AppearanceStore
    @EnvironmentObject private var api: APIClient
    @Binding var showAccount: Bool
    @State private var iconMessage: String?
    @State private var chosenColor: Color = .cyan
    @State private var wallpaperPhoto: PhotosPickerItem?
    @State private var appearanceMessage: String?
    @State private var preferences = ["grades": true, "averages": true, "timetable": true]
    var body: some View {
        GlassPanel {
            VStack(alignment: .leading, spacing: 12) {
                Text("Apparence").font(.title2.bold())
                ForEach(AppTheme.allCases) { theme in
                    Button {
                        withAnimation(appearance.animations ? .easeInOut(duration: 0.3) : nil) { appearance.theme = theme }
                    } label: {
                        HStack {
                            Circle().fill(theme.accent.gradient).frame(width: 24, height: 24)
                            Text(theme.title).font(.headline)
                            Spacer()
                            if appearance.theme == theme { Image(systemName: "checkmark.circle.fill") }
                        }
                    }.buttonStyle(.plain)
                }
                ColorPicker("Couleur personnalisée", selection: $chosenColor)
                    .onChange(of: chosenColor) { appearance.customAccent = $0 }
                Button("Couleur du thème") { appearance.customAccent = nil }
                PhotosPicker(selection: $wallpaperPhoto, matching: .images) {
                    Label("Choisir un fond personnel", systemImage: "photo")
                }
                .onChange(of: wallpaperPhoto) { item in
                    Task {
                        do {
                            if let data = try await item?.loadTransferable(type: Data.self) {
                                try appearance.setWallpaper(data)
                            }
                        } catch { appearanceMessage = error.localizedDescription }
                    }
                }
                if appearance.wallpaper != nil {
                    Button("Rétablir le fond du thème") { try? appearance.setWallpaper(nil) }
                }
                Toggle("Animations", isOn: $appearance.animations)
                if let appearanceMessage { Text(appearanceMessage).font(.footnote) }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
        GlassPanel {
            VStack(alignment: .leading, spacing: 12) {
                Text("Icône de l’app").font(.title2.bold())
                ForEach(["Aero", "Royal", "Nuit"], id: \.self) { name in
                    Button(name) {
                        let icon = name == "Aero" ? nil : name
                        UIApplication.shared.setAlternateIconName(icon) { error in
                            DispatchQueue.main.async { iconMessage = error?.localizedDescription ?? "Icône modifiée." }
                        }
                    }
                }
                if let iconMessage { Text(iconMessage).font(.footnote) }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
        GlassPanel {
            VStack(alignment: .leading, spacing: 10) {
                Text("Compte").font(.title2.bold())
                Button("Configurer Pronote") { showAccount = true }.buttonStyle(GlossButtonStyle())
                Button("Autoriser les alertes sur iOS") { Task { await api.requestLocalPermission() } }
                ForEach(["grades", "averages", "timetable"], id: \.self) { key in
                    let title = ["grades": "Nouvelles notes", "averages": "Moyennes", "timetable": "Changements de cours"][key] ?? key
                    Toggle(title, isOn: Binding(
                        get: { preferences[key] ?? true },
                        set: { value in
                            preferences[key] = value
                            Task { await api.updatePreferences(preferences) }
                        }
                    ))
                }
                Toggle("Notifications push APNs", isOn: Binding(
                    get: { api.pushEnabled },
                    set: { enabled in Task { await api.setPushEnabled(enabled) } }
                ))
                Text("Les push nécessitent un serveur APNs configuré et un certificat autorisant cette capacité.")
                    .font(.footnote)
                if let status = api.pushStatus { Text(status).font(.footnote) }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
        .task {
            if let stored: [String: Bool] = try? await api.fetch("/notifications/preferences") {
                preferences = stored
            }
        }
    }
}
