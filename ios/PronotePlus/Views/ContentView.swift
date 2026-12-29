import SwiftUI
import WidgetKit
import UIKit

private struct SchoolGroup: Identifiable {
    let title: String
    let pages: [SchoolPage]
    var id: String { title }
}

private enum SchoolPage: String, CaseIterable {
    case home = "Page d’accueil", timetable = "Emploi du temps"
    case resources = "Contenus et ressources", homework = "Travail à faire", forums = "Forums pédagogiques"
    case carnet = "Carnet", grades = "Mes notes", report = "Relevé", bulletin = "Bulletin"
    case classBulletin = "Bulletin de la classe", skills = "Bilan périodique"
    case information = "Informations & sondages", appointments = "Mes rendez-vous", agenda = "Agenda", canteen = "Menu"
    case messages = "Messagerie ENT", account = "Compte", documents = "Documents", settings = "Réglages"

    static let groups: [SchoolGroup] = [
        .init(title: "Cahier de textes", pages: [.resources, .homework, .forums]),
        .init(title: "Vie scolaire", pages: [.carnet]),
        .init(title: "Notes", pages: [.grades, .report, .bulletin, .classBulletin]),
        .init(title: "Compétences", pages: [.skills]),
        .init(title: "Communication", pages: [.information, .appointments, .agenda, .canteen, .messages]),
        .init(title: "Mes données", pages: [.account, .documents, .settings])
    ]
}

struct ContentView: View {
    @EnvironmentObject private var api: APIClient
    @StateObject private var style = ClassicStyle()
    @StateObject private var library = HomeworkLibrary()
    @StateObject private var previews = GradePreviewStore()
    @ObservedObject private var live = ScheduleLiveController.shared
    @Environment(\.scenePhase) private var scenePhase
    @State private var page: SchoolPage = .home
    @State private var scrollID = UUID()
    @State private var profilePhoto: UIImage?
    @State private var homeGrade: GradeItem?
    @State private var menu = false
    @State private var expanded: String?
    @State private var showAccount = false
    @State private var ent: ENTDestination?
    @State private var snapshot = ClassicSnapshot()
    @State private var selectedPeriod = ""
    @State private var homeDay = Date()
    @State private var timetableDay = Date()
    @State private var lastFetch: [String: Date] = [:]
    @State private var error: String?
    @State private var activeCache: String?
    @State private var loadingKeys: Set<String> = []
    @State private var reports: [String: SchoolReport] = [:]
    @State private var carnets: [String: SchoolCarnet] = [:]

    private var period: PeriodItem? {
        guard let grades = snapshot.grades else { return nil }
        return grades.periods.first { $0.id == selectedPeriod }
            ?? grades.periods.first { $0.name == grades.currentPeriod }
    }
    private var loadKey: String {
        let day = page == .home ? ClassicDates.key(homeDay) : page == .timetable ? ClassicDates.key(timetableDay) : ""
        let selection = [SchoolPage.grades, .report, .bulletin, .classBulletin, .skills, .carnet].contains(page) ? selectedPeriod : ""
        return "\(page.rawValue)|\(day)|\(selection)|\(api.isConnected)"
    }

    var body: some View {
        ZStack(alignment: .trailing) {
            ClassicBackground()
            VStack(spacing: 0) {
                header
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: page == .home ? 0 : (style.preferences.compact ? 6 : 12)) {
                        if !api.isConnected, api.hasAccount, let message = api.lastError {
                            VStack(alignment: .leading, spacing: 8) {
                                Text(message).font(.footnote)
                                Button("Vérifier la connexion") { showAccount = true }
                            }.padding(12).modifier(ClassicSurface())
                        }
                        if let error {
                            HStack {
                                Text(error).font(.footnote)
                                Spacer()
                                Button { self.error = nil } label: { Image(systemName: "xmark") }
                            }.padding(12).modifier(ClassicSurface())
                        }
                        if needsPronote && !api.isConnected && snapshot.dashboard == nil {
                            VStack(alignment: .leading, spacing: 12) {
                                Text("Connecter Pronote").font(.title2.bold())
                                Text("Ajoute ton compte pour afficher tes notes et ton emploi du temps.")
                                Button("Configurer Pronote") { showAccount = true }.buttonStyle(.borderedProminent)
                                Button("Connecter Mon ENT Occitanie") { ent = .home }
                            }.padding(16).modifier(ClassicSurface())
                        } else {
                            content
                        }
                    }
                    .frame(maxWidth: 720)
                    .padding(.horizontal, [.home, .timetable, .grades].contains(page) ? 0 : 8)
                    .padding(.vertical, page == .home ? 0 : 10)
                    .frame(maxWidth: .infinity)
                }
                .id(scrollID)
                .refreshable { await load(force: true) }
                if page == .grades, let period {
                    averageFooter(period)
                }
            }
            .font(style.font(style.fontSize))
            .foregroundStyle(style.ink)
            if menu {
                Color.black.opacity(0.45).ignoresSafeArea().onTapGesture { closeMenu() }.transition(.opacity)
                drawer.transition(.move(edge: .trailing))
            }
        }
        .environmentObject(style)
        .environmentObject(library)
        .environmentObject(previews)
        .tint(style.accent)
        .sheet(isPresented: $showAccount, onDismiss: { Task { await api.checkStatus() } }) {
            AccountConnectionView().environmentObject(api)
        }
        .sheet(item: $ent) { destination in
            ENTConnectionView(destination: destination, onImportHomework: { draft in
                library.add(draft)
                page = .homework
            })
        }
        .sheet(item: $homeGrade) { grade in
            ClassicGradeDetail(grade: grade, scope: api.cacheIdentifier ?? "local")
                .environmentObject(previews)
                .environmentObject(style)
        }
        .onOpenURL { url in
            guard url.scheme == "pronoteplus" else { return }
            if url.host == "homework" { go(.homework) }
            if url.host == "schedule" { go(.timetable) }
        }
        .onChange(of: api.cacheIdentifier) { _, id in restore(id) }
        .onAppear { restore(api.cacheIdentifier) }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { library.reloadFromDisk(); ENTHomeworkSync.shared.refresh() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .entHomeworkUpdated)) { _ in
            library.reloadFromDisk()
        }
        .task(id: loadKey) { await load() }
        .task(id: api.isConnected) {
            guard api.isConnected, !api.useServer,
                  let response: ProfilePhotoResponse = try? await api.fetch("/profile/photo"),
                  !Task.isCancelled else { return }
            if let data = Data(base64Encoded: response.photo) { profilePhoto = UIImage(data: data) }
        }
    }

    private var needsPronote: Bool {
        ![.settings, .homework, .messages, .account, .documents].contains(page)
    }
    private var header: some View {
        ZStack(alignment: .topLeading) {
            style.header
            if style.preferences.headerPattern != false {
                Image("PronotePattern").resizable()
                    .frame(width: 190, height: 328)
                    .offset(x: -48, y: -34)
                    .frame(width: 108, height: 88, alignment: .topLeading)
                    .clipped().allowsHitTesting(false)
            }
            HStack(spacing: 8) {
                ZStack {
                    Circle().fill(.white.opacity(0.22))
                    if let photo = style.profileImage ?? profilePhoto {
                        Image(uiImage: photo).resizable().scaledToFill().clipShape(Circle())
                    } else {
                        Image(systemName: "person.fill").foregroundStyle(.white.opacity(0.85))
                    }
                }.frame(width: 48, height: 48)
                Spacer()
                Button { go(.home) } label: {
                    Image("PronoteHomeGlyph").renderingMode(.template).resizable().scaledToFit()
                        .frame(width: 20, height: 20).frame(width: 40, height: 44)
                }.accessibilityLabel("Accueil")
                Button { openMenu() } label: {
                    Image("PronoteMenuGlyph").renderingMode(.template).resizable().scaledToFit()
                        .frame(width: 22, height: 22).frame(width: 42, height: 44)
                }
                    .accessibilityLabel("Menu")
            }
            .padding(.horizontal, 16).padding(.top, 18)
            Text(api.studentName.isEmpty ? (snapshot.dashboard?.studentName ?? "Pronote+") : api.studentName)
                .font(style.font(14)).lineLimit(1)
                .padding(.leading, 82).padding(.top, 8).padding(.trailing, 88)
            Text(page.rawValue).font(style.font(18, weight: .semibold))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .padding(.bottom, 8)
        }
        .foregroundStyle(.white)
        .frame(height: 88)
        .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: max(16, style.radius), bottomTrailingRadius: max(16, style.radius)))
    }
    private func openMenu() { withAnimation(style.preferences.animations ? .easeInOut(duration: 0.22) : nil) { menu = true } }
    private func closeMenu() { withAnimation(style.preferences.animations ? .easeInOut(duration: 0.22) : nil) { menu = false } }
    private func go(_ destination: SchoolPage) {
        page = destination
        scrollID = UUID()
        if destination == .home { homeDay = .now }
        error = nil
        closeMenu()
        if destination == .messages { ent = .messages }
    }
    private var drawer: some View {
        GeometryReader { geo in
            HStack(spacing: 0) {
                Spacer(minLength: 22)
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(api.studentName.isEmpty ? "Compte élève" : api.studentName).font(.headline)
                        Text("Espace élève").font(.subheadline).padding(.top, 4)
                        ClassicDivider().padding(.vertical, 12)
                        menuButton(.timetable)
                        ForEach(SchoolPage.groups) { group in
                            VStack(alignment: .leading, spacing: 0) {
                                Button {
                                    expanded = expanded == group.title ? nil : group.title
                                } label: {
                                    HStack {
                                        Text(group.title).fontWeight(.semibold)
                                        Spacer()
                                        Image(systemName: expanded == group.title ? "chevron.up" : "chevron.down").font(.caption)
                                    }.padding(.vertical, 14)
                                }
                                if expanded == group.title {
                                    ForEach(group.pages, id: \.self) { item in
                                        menuButton(item).padding(.leading, 14)
                                    }
                                }
                            }
                        }
                        Button("Changer de compte") { closeMenu(); showAccount = true }.padding(.vertical, 14)
                    }.padding(16)
                }
                .frame(width: max(180, geo.size.width - 92))
                .background(style.surface)
                VStack(spacing: 16) {
                    Button { closeMenu() } label: { Image(systemName: "line.3.horizontal") }
                    Divider()
                    Button { go(.settings) } label: { Image(systemName: "slider.horizontal.3") }
                        .accessibilityLabel("Réglages")
                    Divider()
                    Button { go(.account) } label: { Image(systemName: "person.crop.rectangle") }
                    Spacer()
                    Button { closeMenu(); showAccount = true } label: { Image(systemName: "person.crop.circle") }
                        .accessibilityLabel("Connexion")
                }
                .font(.title2).foregroundStyle(.black.opacity(0.7)).padding(12)
                .frame(width: 64).background(Color(white: 0.82))
            }
        }
        .foregroundStyle(style.ink)
    }
    private func menuButton(_ item: SchoolPage) -> some View {
        Button { go(item) } label: {
            Text(item.rawValue).frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 12)
        }.buttonStyle(.plain)
    }

    @ViewBuilder private var content: some View {
        switch page {
        case .home:
            ClassicHomeIntro(openENT: { ent = .home })
            ClassicSection(title: "Travail à faire pour les prochains jours", action: { go(.homework) }) {
                let upcoming = library.items.filter { !$0.done && $0.dueDate >= Calendar.current.startOfDay(for: .now) }
                if upcoming.isEmpty { empty("Aucun travail à faire à venir") }
                ForEach(Array(upcoming.prefix(3))) { item in
                    HStack {
                        SubjectStripe(subject: item.subject).frame(height: 34)
                        VStack(alignment: .leading) {
                            Text(item.subject).font(.headline)
                            Text(ClassicDates.day(item.dueDate)).font(.caption).foregroundStyle(style.muted)
                        }
                        Spacer()
                    }.padding(.vertical, 6)
                }
            }
            ClassicSection(title: "Emploi du temps", action: { timetableDay = homeDay; go(.timetable) }) {
                PeriodSelector(title: ClassicDates.day(homeDay), previous: { homeDay = ClassicDates.adding(-1, to: homeDay) },
                               next: { homeDay = ClassicDates.adding(1, to: homeDay) })
                    .frame(maxWidth: 250).frame(maxWidth: .infinity)
                ClassicTimetable(day: $homeDay, lessons: snapshot.schedules[ClassicDates.key(homeDay)] ?? [], showDay: false)
            }
            ClassicSection(title: "Dernières notes", action: { go(.grades) }) {
                if let p = period, !p.grades.isEmpty {
                    ForEach(Array(p.grades.sorted { $0.date > $1.date }.prefix(3))) { g in
                        Button { homeGrade = g } label: {
                            HStack {
                                Text(g.subject); Spacer()
                                Text(previews.display(g, scope: api.cacheIdentifier ?? "local")).fontWeight(.semibold)
                            }.padding(8)
                        }.buttonStyle(.plain)
                    }
                } else { empty("Aucune nouvelle note") }
            }
            ClassicSection(title: "Carnet de correspondance", action: { go(.carnet) }) { empty("Aucun événement chargé") }
            ClassicSection(title: "Agenda", action: { go(.agenda) }) { empty("Ouvre l’agenda pour consulter les événements disponibles.") }
            if let dashboard = snapshot.dashboard {
                Button {
                    if live.active { Task { await live.stop() } } else { live.start(dashboard.nextLessons) }
                } label: {
                    Label(live.active ? "Arrêter l’activité en direct" : "Afficher le prochain cours sur l’écran verrouillé",
                          systemImage: "lock.rectangle")
                }.buttonStyle(.bordered)
                if let message = live.error { Text(message).font(.footnote) }
            }
        case .timetable:
            ClassicTimetable(day: $timetableDay, lessons: snapshot.schedules[ClassicDates.key(timetableDay)] ?? [])
        case .grades:
            if let grades = snapshot.grades {
                ClassicGrades(data: grades, selectedID: $selectedPeriod)
            } else { empty("Notes indisponibles pour le moment.") }
        case .homework:
            ClassicHomework(openENT: { ent = .homework })
        case .resources:
            VStack(alignment: .leading, spacing: 12) {
                Text("Contenus et ressources").font(.headline)
                Text("Consulte les séances et documents disponibles dans le cahier de textes.")
                Button("Ouvrir le cahier de textes ENT") { ent = .homework }
                Button("Travail à faire") { go(.homework) }
            }.padding(16).modifier(ClassicSurface())
        case .report, .bulletin, .skills:
            if let grades = snapshot.grades {
                let index = grades.periods.firstIndex { $0.id == period?.id } ?? 0
                PeriodSelector(title: period?.name ?? "Période", previous: { select(index - 1) },
                               next: { select(index + 1) }, canPrevious: index > 0,
                               canNext: index + 1 < grades.periods.count)
                ClassicReportView(report: reports[period?.id ?? grades.periods.first?.id ?? ""])
            } else { empty("Aucun bilan chargé.") }
        case .classBulletin:
            empty("Le bulletin de la classe dépend des autorisations de l’établissement.")
        case .carnet:
            if let grades = snapshot.grades {
                let index = grades.periods.firstIndex { $0.id == period?.id } ?? 0
                PeriodSelector(title: period?.name ?? "Période", previous: { select(index - 1) },
                               next: { select(index + 1) }, canPrevious: index > 0,
                               canNext: index + 1 < grades.periods.count)
                ClassicCarnetView(carnet: carnets[period?.id ?? grades.periods.first?.id ?? ""])
            } else { empty("Carnet en cours de chargement.") }
        case .messages:
            Button("Ouvrir la messagerie ENT") { ent = .messages }.buttonStyle(.borderedProminent)
        case .information:
            ClassicInformationView()
        case .canteen:
            ClassicMealsView()
        case .appointments, .agenda:
            empty("Aucune donnée disponible pour cette rubrique avec la connexion actuelle.")
        case .account:
            VStack(alignment: .leading, spacing: 12) {
                Text("Compte").font(.headline)
                Text(api.studentName.isEmpty ? "Compte non connecté" : api.studentName)
                Button("Sécurisation et connexion du compte") { showAccount = true }
                ClassicDivider()
                Button("Préférences d’affichage") { go(.settings) }
            }.padding(16).modifier(ClassicSurface())
        case .documents:
            VStack(alignment: .leading, spacing: 0) {
                Text("Documents reçus").font(.footnote).foregroundStyle(style.muted).padding(12)
                Button("À signer") { error = "Aucun document à signer n’est disponible dans les données reçues." }.padding(12)
                ClassicDivider()
                Button("Bulletins et bilans") { go(.bulletin) }.padding(12)
                ClassicDivider()
                Button("Autres") { error = "Aucun document supplémentaire n’est disponible dans les données reçues." }.padding(12)
            }.frame(maxWidth: .infinity, alignment: .leading).modifier(ClassicSurface())
        case .settings:
            ClassicSettings(subjects: Array(Set(snapshot.grades?.periods.flatMap { $0.averages.map(\.subject) } ?? [])).sorted(),
                            openAccount: { showAccount = true }, openENT: { ent = .home })
        case .forums:
            empty("Les forums pédagogiques ne sont pas disponibles avec cette connexion.")
        }
    }
    private func empty(_ text: String) -> some View {
        Text(text).font(.system(size: style.fontSize)).foregroundStyle(style.muted)
            .frame(maxWidth: .infinity).padding(16)
    }
    private func averageFooter(_ period: PeriodItem) -> some View {
        VStack(spacing: 4) {
            HStack {
                Text(period.overallAverage.isEmpty ? "Moyenne générale estimée" : "Moyenne générale élève").fontWeight(.bold); Spacer()
                Text(period.overallAverage.isEmpty ? (period.estimatedAverage ?? "—") : period.overallAverage).fontWeight(.bold)
            }
            HStack {
                Text("Moyenne générale classe"); Spacer()
                Text(period.classOverallAverage.isEmpty ? "—" : period.classOverallAverage)
            }.font(.subheadline)
        }.padding(14).foregroundStyle(style.accent).modifier(ClassicSurface()).padding(8)
    }
    private func select(_ index: Int) {
        guard let grades = snapshot.grades, grades.periods.indices.contains(index) else { return }
        selectedPeriod = grades.periods[index].id
    }
    private func restore(_ id: String?) {
        guard id != activeCache else { return }
        activeCache = id
        profilePhoto = nil
        snapshot = id.flatMap { ClassicDiskCache.read($0) } ?? ClassicSnapshot()
        selectedPeriod = ""; lastFetch = [:]; reports = [:]; carnets = [:]; error = nil
        if id == nil { library.clear() }
    }
    private func save() {
        if let id = activeCache { ClassicDiskCache.write(snapshot, id: id) }
    }
    private func fresh(_ key: String, force: Bool) -> Bool {
        !force && (lastFetch[key].map { Date().timeIntervalSince($0) < 180 } ?? false)
    }
    private func load(force: Bool = false) async {
        guard api.isConnected else { return }
        let target = page
        let key = loadKey
        guard !fresh(key, force: force), !loadingKeys.contains(key) else { return }
        loadingKeys.insert(key)
        defer { loadingKeys.remove(key) }
        do {
            switch target {
            case .home:
                let dayKey = ClassicDates.key(homeDay)
                if let schedule: TimetableResponse = try? await api.fetch("/timetable?days=7&date=" + dayKey), !Task.isCancelled {
                    snapshot.schedules[dayKey] = []
                    for (day, rows) in Dictionary(grouping: schedule.lessons, by: { String($0.start.prefix(10)) }) {
                        snapshot.schedules[day] = rows
                    }
                    if Calendar.current.isDateInToday(homeDay) {
                        SharedSchedule.save(schedule.lessons)
                        await live.update(schedule.lessons)
                    }
                }
                if let grades: GradesResponse = try? await api.fetch("/grades"), !Task.isCancelled {
                    snapshot.grades = grades
                }
                if let homework: HomeworkResponse = try? await api.fetch("/homework"), !Task.isCancelled {
                    library.mergePronote(homework.homework)
                    snapshot.dashboard = DashboardResponse(
                        studentName: api.studentName,
                        overallAverage: period?.overallAverage ?? "",
                        nextLessons: snapshot.schedules.values.flatMap { $0 }
                            .filter { $0.end > isoNow }.sorted { $0.start < $1.start }.prefix(5).map { $0 },
                        upcomingHomework: Array(homework.homework.prefix(5)), unreadNotifications: 0
                    )
                }
            case .timetable:
                let dayKey = ClassicDates.key(timetableDay)
                let response: TimetableResponse = try await api.fetch("/timetable?days=1&date=" + dayKey)
                guard !Task.isCancelled else { return }
                snapshot.schedules[dayKey] = response.lessons.filter { String($0.start.prefix(10)) == dayKey }
            case .grades, .report, .bulletin, .classBulletin, .skills, .carnet:
                let suffix = selectedPeriod.isEmpty ? "" : "?period=" + (selectedPeriod.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")
                let response: GradesResponse = try await api.fetch("/grades" + suffix)
                guard !Task.isCancelled else { return }
                let old = snapshot.grades
                let merged = response.periods.map { p -> PeriodItem in
                    if p.grades.isEmpty, p.averages.isEmpty, p.overallAverage.isEmpty,
                       let saved = old?.periods.first(where: { $0.id == p.id }) { return saved }
                    return p
                }
                snapshot.grades = GradesResponse(currentPeriod: response.currentPeriod, periods: merged)
                if page == target, target == .report || target == .bulletin || target == .skills || target == .carnet {
                    let id = selectedPeriod.isEmpty
                        ? (response.periods.first { $0.name == response.currentPeriod }?.id ?? "") : selectedPeriod
                    if !id.isEmpty {
                        let path = "?period=" + (id.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")
                        if target == .carnet {
                            let data: SchoolCarnet = try await api.fetch("/carnet" + path)
                            carnets[id] = data
                        } else {
                            let data: SchoolReport = try await api.fetch("/report" + path)
                            reports[id] = data
                        }
                    }
                }
            case .homework:
                let response: HomeworkResponse = try await api.fetch("/homework")
                guard !Task.isCancelled else { return }
                library.mergePronote(response.homework)
            default: return
            }
            lastFetch[key] = .now
            save()
        } catch {
            if !Task.isCancelled && target == page {
                self.error = "Actualisation indisponible. Les données déjà chargées restent affichées."
                save()
            }
        }
    }

    private var isoNow: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        return formatter.string(from: .now)
    }
}

struct HomeworkResponse: Codable {
    let homework: [HomeworkItem]
}

private struct ProfilePhotoResponse: Codable {
    let photo: String
}
