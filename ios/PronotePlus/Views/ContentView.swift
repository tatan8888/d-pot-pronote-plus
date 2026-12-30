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
    @ObservedObject private var network = NetworkAvailability.shared
    @StateObject private var style = ClassicStyle()
    @StateObject private var study = StudyPreferences()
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
    @State private var homeFollowsNextClass = true
    @State private var nextClassDay: Date?
    @State private var networkNotice: String?
    @State private var previousNetwork: Bool?
    @State private var noticeTask: Task<Void, Never>?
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
        let day = page == .home
            ? (homeFollowsNextClass ? "next-" + ClassicDates.key(.now) : ClassicDates.key(homeDay))
            : page == .timetable ? ClassicDates.key(timetableDay) : ""
        let selection = [SchoolPage.grades, .report, .bulletin, .classBulletin, .skills, .carnet].contains(page) ? selectedPeriod : ""
        return "\(page.rawValue)|\(day)|\(selection)|\(api.isConnected)"
    }

    private var layout: some View {
        ZStack(alignment: .trailing) {
            ClassicBackground()
            VStack(spacing: 0) {
                header
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: page == .home ? 0 : (style.preferences.compact ? 6 : 12)) {
                        if network.isOnline, !api.isConnected, api.hasAccount, let message = api.lastError {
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
                        if needsPronote && !api.isConnected && !api.hasCachedData && snapshot.dashboard == nil {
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
                .scrollBounceBehavior(.basedOnSize)
                .refreshable { await load(force: true) }
                if page == .grades, let period {
                    averageFooter(period)
                }
            }
            .font(style.font(style.fontSize))
            .foregroundStyle(style.ink)
            GeometryReader { geometry in
                ZStack(alignment: .trailing) {
                    Color.black.opacity(menu ? 0.45 : 0)
                        .ignoresSafeArea()
                        .onTapGesture { closeMenu() }
                    drawer.offset(x: menu ? 0 : geometry.size.width)
                }
            }
            .allowsHitTesting(menu)
            .accessibilityHidden(!menu)
        }
    }

    private var presentedLayout: some View {
        layout
        .environmentObject(style)
        .environmentObject(study)
        .environmentObject(library)
        .environmentObject(previews)
        .tint(style.accent)
        .overlay(alignment: .top) {
            if let networkNotice {
                HStack(spacing: 7) {
                    Image(systemName: network.isOnline ? "wifi" : "wifi.slash")
                        .font(.system(size: 13, weight: .semibold))
                    Text(networkNotice).font(.system(size: 13, weight: .semibold))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .foregroundStyle(.white)
                .background(.regularMaterial, in: Capsule())
                .background(Color.black.opacity(0.65), in: Capsule())
                .shadow(color: .black.opacity(0.15), radius: 5, y: 2)
                .padding(.top, 4)
                .allowsHitTesting(false)
                .accessibilityElement(children: .combine)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .onAppear { handleNetworkStatus() }
        .onChange(of: network.hasStatus) { _, _ in handleNetworkStatus() }
        .onChange(of: network.isOnline) { _, _ in handleNetworkStatus() }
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
    }

    private var navigationLayout: some View {
        presentedLayout
        .onOpenURL { url in
            guard url.scheme == "pronoteplus" else { return }
            if url.host == "homework" { go(.homework) }
            if url.host == "schedule" { go(.timetable) }
        }
        .onChange(of: api.cacheIdentifier) { _, id in restore(id) }
        .onAppear {
            restore(api.cacheIdentifier)
            publishWatch()
        }
    }

    private var activeLayout: some View {
        navigationLayout
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { handleActivation() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .entHomeworkUpdated)) { _ in
            library.reloadFromDisk()
        }
        .onReceive(library.$items) { items in publishWatch(homework: items) }
    }

    private func handleActivation() {
        library.reloadFromDisk()
        ENTHomeworkSync.shared.refresh()
        if study.options.calendar { Task { await StudyCalendarExporter.shared.refresh(api: api) } }
        guard page == .home && homeFollowsNextClass else { return }
        let remaining = (snapshot.schedules[ClassicDates.key(homeDay)] ?? []).contains { isUpcomingClass($0) }
        if !remaining {
            homeDay = .now
            lastFetch.removeValue(forKey: loadKey)
            Task { await load(force: true) }
        }
    }

    private var watchScheduleLayout: some View {
        activeLayout.onReceive(NotificationCenter.default.publisher(for: WatchScheduleRefresh.event)) { notice in
            if let refresh = notice.object as? WatchScheduleRefresh { applyWatchScheduleRefresh(refresh) }
        }
    }

    private var loadingLayout: some View {
        watchScheduleLayout
        .task(id: loadKey + "|" + String(network.isOnline)) { await load() }
        .task(id: String(study.options.calendar) + "|" + String(network.isOnline) + "|" + String(api.isConnected) + "|" + (api.cacheIdentifier ?? "")) {
            if study.options.calendar { await StudyCalendarExporter.shared.refresh(api: api) }
        }
    }

    var body: some View {
        loadingLayout
        .task(id: String(api.isConnected) + "|" + (api.cacheIdentifier ?? "") + "|" + String(network.isOnline)) {
            guard (api.isConnected || api.hasCachedData), !api.useServer,
                  let response: ProfilePhotoResponse = try? await api.fetch("/profile/photo"),
                  !Task.isCancelled else { return }
            if let data = Data(base64Encoded: response.photo) { profilePhoto = UIImage(data: data) }
        }
    }

    private func dismissNotice() {
        noticeTask?.cancel()
        withAnimation { networkNotice = nil }
    }
    private func handleNetworkStatus() {
        guard network.hasStatus, previousNetwork != network.isOnline else { return }
        let previous = previousNetwork
        previousNetwork = network.isOnline
        guard !network.isOnline || previous == false else { return }
        noticeTask?.cancel()
        withAnimation {
            networkNotice = network.isOnline ? "Connexion rétablie" : "Mode hors ligne"
        }
        if network.isOnline { lastFetch.removeAll() }
        noticeTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard !Task.isCancelled else { return }
            dismissNotice()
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
                if network.hasStatus && !network.isOnline {
                    Image(systemName: "wifi.slash").font(.caption)
                        .accessibilityLabel("Mode hors ligne")
                }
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
        if destination == .home {
            homeFollowsNextClass = true
            if let nextClassDay,
               (snapshot.schedules[ClassicDates.key(nextClassDay)] ?? []).contains(where: isUpcomingClass) {
                homeDay = nextClassDay
            } else {
                if nextClassDay != nil { lastFetch.removeValue(forKey: loadKey) }
                nextClassDay = nil
                homeDay = .now
            }
        }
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
                    Button { closeMenu() } label: { Image(systemName: "xmark") }
                        .accessibilityLabel("Fermer le menu")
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
            if study.options.nextClass || study.options.simulator || study.options.planner || study.options.vacation || study.options.goals == true {
                StudyToolsHome(lessons: snapshot.schedules.values.flatMap { $0 }, period: period,
                               scope: api.cacheIdentifier ?? "local")
            }
            ForEach(study.sections) { section in homeSection(section) }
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
            ClassicTimetable(day: $timetableDay, lessons: snapshot.schedules[ClassicDates.key(timetableDay)] ?? [],
                             isAvailable: network.isOnline || snapshot.schedules[ClassicDates.key(timetableDay)] != nil)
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
            WatchSchoolSettings(onChange: { publishWatch() })
            ClassicSettings(subjects: Array(Set(snapshot.grades?.periods.flatMap { $0.averages.map(\.subject) } ?? [])).sorted(),
                            openAccount: { showAccount = true }, openENT: { ent = .home })
        case .forums:
            empty("Les forums pédagogiques ne sont pas disponibles avec cette connexion.")
        }
    }

    @ViewBuilder private func homeSection(_ section: StudyHomeSection) -> some View {
        switch section {
        case .intro:
            ClassicHomeIntro(openENT: { ent = .home })
        case .homework:
            ClassicSection(title: "Travail à faire pour les prochains jours", action: { go(.homework) }) {
                let upcoming = library.items.filter { !$0.done && $0.dueDate >= Calendar.current.startOfDay(for: .now) }
                if upcoming.isEmpty { empty("Aucun travail à faire à venir") }
                ForEach(Array(upcoming.prefix(3))) { item in
                    HStack(alignment: .top) {
                        SubjectStripe(subject: item.subject).frame(height: 34)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.subject).font(.headline).fixedSize(horizontal: false, vertical: true)
                            Text(ClassicDates.day(item.dueDate)).font(.caption).foregroundStyle(style.muted)
                            if !item.instructions.isEmpty {
                                Text(item.instructions).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        Spacer()
                    }.padding(.vertical, 6)
                }
            }
        case .timetable:
            ClassicSection(title: "Emploi du temps", action: { timetableDay = homeDay; go(.timetable) }) {
                PeriodSelector(title: ClassicDates.day(homeDay), previous: {
                    homeFollowsNextClass = false
                    homeDay = ClassicDates.adding(-1, to: homeDay)
                }, next: {
                    homeFollowsNextClass = false
                    homeDay = ClassicDates.adding(1, to: homeDay)
                }).frame(maxWidth: 250).frame(maxWidth: .infinity)
                ClassicTimetable(day: $homeDay, lessons: snapshot.schedules[ClassicDates.key(homeDay)] ?? [],
                                 showDay: false, isAvailable: network.isOnline || snapshot.schedules[ClassicDates.key(homeDay)] != nil)
            }
        case .grades:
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
        case .carnet:
            ClassicSection(title: "Carnet de correspondance", action: { go(.carnet) }) { empty("Aucun événement chargé") }
        case .agenda:
            ClassicSection(title: "Agenda", action: { go(.agenda) }) { empty("Ouvre l’agenda pour consulter les événements disponibles.") }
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
        publishWatch()
    }
    private func save() {
        if let id = activeCache { ClassicDiskCache.write(snapshot, id: id) }
        publishWatch()
    }

    private func publishWatch(homework: [LocalHomework]? = nil) {
        guard activeCache == api.cacheIdentifier else { return }
        let rows = homework ?? library.items
        let account = activeCache ?? (rows.isEmpty ? nil : "ent-local")
        let value = WatchSchoolSnapshot(account: account, school: snapshot, homework: rows,
                                        options: WatchSchoolSettings.options)
        WatchSchoolSync.shared.publish(value) { change in
            let currentAccount = api.cacheIdentifier ?? (library.items.isEmpty ? nil : "ent-local")
            guard change.account == currentAccount else { return }
            library.setCompletion(change.done, id: change.id)
            publishWatch()
        }
    }
    private func fresh(_ key: String, force: Bool) -> Bool {
        !force && (lastFetch[key].map { Date().timeIntervalSince($0) < 180 } ?? false)
    }
    private func isUpcomingClass(_ lesson: LessonItem) -> Bool {
        let subject = lesson.subject.uppercased()
        return !lesson.cancelled && lesson.end > isoNow &&
            !subject.contains("REPAS") && !subject.contains("DÉJEUNER") &&
            !subject.contains("DEJEUNER") && subject != "PAS DE COURS"
    }
    private func storeSchedule(_ lessons: [LessonItem], from day: Date) {
        snapshot.schedules[ClassicDates.key(day)] = []
        for (key, rows) in Dictionary(grouping: lessons, by: { String($0.start.prefix(10)) }) {
            snapshot.schedules[key] = rows
        }
        if study.options.calendar && network.isOnline { StudyCalendarExporter.shared.sync(lessons) }
    }

    private func applyWatchScheduleRefresh(_ refresh: WatchScheduleRefresh) {
        guard activeCache == refresh.account, api.cacheIdentifier == refresh.account else { return }
        let rows = Dictionary(grouping: refresh.lessons, by: { String($0.start.prefix(10)) })
        let keyList = (0..<7).map { ClassicDates.key(ClassicDates.adding($0, to: refresh.firstDay)) }
        for key in keyList { snapshot.schedules[key] = rows[key] ?? [] }
        save()
    }
    private func mergeGrades(_ response: GradesResponse) {
        let old = snapshot.grades
        let merged = response.periods.map { period -> PeriodItem in
            if period.grades.isEmpty, period.averages.isEmpty, period.overallAverage.isEmpty,
               let saved = old?.periods.first(where: { $0.id == period.id }) { return saved }
            return period
        }
        snapshot.grades = GradesResponse(currentPeriod: response.currentPeriod, periods: merged)
    }
    private func findNextClass(after first: [LessonItem], starting day: Date) async {
        var lessons = first
        // Look ahead during holidays, in bounded batches. Stop on network errors.
        for offset in [7, 28, 49] {
            if let next = lessons.filter(isUpcomingClass).min(by: { $0.start < $1.start }),
               let date = ClassicDates.parse(next.start) {
                guard !Task.isCancelled, page == .home, homeFollowsNextClass else { return }
                nextClassDay = date
                homeDay = date
                return
            }
            guard !Task.isCancelled, page == .home, homeFollowsNextClass else { return }
            let start = ClassicDates.adding(offset, to: day)
            guard let response: TimetableResponse = try? await api.fetch(
                "/timetable?days=21&date=" + ClassicDates.key(start)
            ), !Task.isCancelled else { return }
            storeSchedule(response.lessons, from: start)
            lessons = response.lessons
        }
        if let next = lessons.filter(isUpcomingClass).min(by: { $0.start < $1.start }),
           let date = ClassicDates.parse(next.start),
           page == .home, homeFollowsNextClass, !Task.isCancelled {
            nextClassDay = date
            homeDay = date
        }
    }
    private func load(force: Bool = false) async {
        guard api.isConnected || api.hasCachedData else { return }
        let target = page
        let key = loadKey
        guard !fresh(key, force: force), !loadingKeys.contains(key) else { return }
        loadingKeys.insert(key)
        defer { loadingKeys.remove(key) }
        do {
            switch target {
            case .home:
                let automatic = homeFollowsNextClass
                let startDay: Date = automatic ? .now : homeDay
                let dayKey = ClassicDates.key(startDay)
                var initialLessons: [LessonItem]?
                if let schedule: TimetableResponse = try? await api.fetch("/timetable?days=7&date=" + dayKey), !Task.isCancelled {
                    storeSchedule(schedule.lessons, from: startDay)
                    initialLessons = schedule.lessons
                    if Calendar.current.isDateInToday(startDay) {
                        SharedSchedule.save(schedule.lessons)
                        await live.update(schedule.lessons)
                    }
                }
                if let grades: GradesResponse = try? await api.fetch("/grades"), !Task.isCancelled {
                    mergeGrades(grades)
                }
                if let homework: HomeworkResponse = try? await api.fetch("/homework"), !Task.isCancelled {
                    library.mergePronote(homework.homework)
                    snapshot.dashboard = DashboardResponse(
                        studentName: api.studentName.isEmpty ? (snapshot.dashboard?.studentName ?? "") : api.studentName,
                        overallAverage: period?.overallAverage ?? "",
                        nextLessons: snapshot.schedules.values.flatMap { $0 }
                            .filter { $0.end > isoNow }.sorted { $0.start < $1.start }.prefix(5).map { $0 },
                        upcomingHomework: Array(homework.homework.prefix(5)), unreadNotifications: 0
                    )
                }
                if automatic, let initialLessons, network.isOnline, !Task.isCancelled {
                    await findNextClass(after: initialLessons, starting: startDay)
                } else if automatic {
                    let upcoming = snapshot.schedules.values.flatMap { $0 }.filter(isUpcomingClass)
                        .min { $0.start < $1.start }
                    if let upcoming, let day = ClassicDates.parse(upcoming.start) { homeDay = day }
                }
            case .timetable:
                let dayKey = ClassicDates.key(timetableDay)
                if !network.isOnline && snapshot.schedules[dayKey] != nil { return }
                let response: TimetableResponse = try await api.fetch("/timetable?days=1&date=" + dayKey)
                guard !Task.isCancelled else { return }
                snapshot.schedules[dayKey] = response.lessons.filter { String($0.start.prefix(10)) == dayKey }
            case .grades, .report, .bulletin, .classBulletin, .skills, .carnet:
                let suffix = selectedPeriod.isEmpty ? "" : "?period=" + (selectedPeriod.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")
                let response: GradesResponse
                if !network.isOnline, let saved = snapshot.grades {
                    response = saved
                } else {
                    response = try await api.fetch("/grades" + suffix)
                }
                guard !Task.isCancelled else { return }
                mergeGrades(response)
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
            if !Task.isCancelled && target == page && network.isOnline {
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
