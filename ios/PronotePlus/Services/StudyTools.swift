import Foundation
import Combine
import EventKit

enum StudyHomeSection: String, CaseIterable, Identifiable {
    case intro, homework, timetable, grades, carnet, agenda
    var id: String { rawValue }
    var title: String {
        switch self {
        case .intro: return "Informations et CDI"
        case .homework: return "Travail à faire"
        case .timetable: return "Emploi du temps"
        case .grades: return "Dernières notes"
        case .carnet: return "Carnet de correspondance"
        case .agenda: return "Agenda"
        }
    }
}

struct StudyOptions: Codable {
    var nextClass = false
    var simulator = false
    var planner = false
    var vacation = false
    var calendar = false
    var goals: Bool? = false
    var zone = "C"
    var sessionMinutes = 20
    var homeOrder = StudyHomeSection.allCases.map(\.rawValue)
    var hiddenSections: Set<String> = []
}

@MainActor
final class StudyPreferences: ObservableObject {
    @Published private var goalTargets: [String: Double] {
        didSet {
            if let data = try? JSONEncoder().encode(goalTargets) {
                UserDefaults.standard.set(data, forKey: "study.goalTargets")
            }
        }
    }
    @Published var options: StudyOptions {
        didSet {
            if let data = try? JSONEncoder().encode(options) {
                UserDefaults.standard.set(data, forKey: "study.options")
            }
        }
    }
    init() {
        if let data = UserDefaults.standard.data(forKey: "study.goalTargets"),
           let saved = try? JSONDecoder().decode([String: Double].self, from: data) { goalTargets = saved }
        else { goalTargets = [:] }
        if let data = UserDefaults.standard.data(forKey: "study.options"),
           let saved = try? JSONDecoder().decode(StudyOptions.self, from: data) { options = saved }
        else { options = StudyOptions() }
    }
    private func goalKey(scope: String, period: String, subject: String) -> String {
        ClassicDiskCache.digest([scope, period, subject].joined(separator: "\u{1f}"))
    }
    func target(scope: String, period: String, subject: String) -> Double {
        goalTargets[goalKey(scope: scope, period: period, subject: subject)] ?? 14
    }
    func setTarget(_ value: Double, scope: String, period: String, subject: String) {
        goalTargets[goalKey(scope: scope, period: period, subject: subject)] = min(20, max(0, value))
    }
    var sections: [StudyHomeSection] {
        var result = options.homeOrder.compactMap(StudyHomeSection.init(rawValue:))
        for section in StudyHomeSection.allCases where !result.contains(section) { result.append(section) }
        return result.filter { !options.hiddenSections.contains($0.rawValue) }
    }
    func move(_ section: StudyHomeSection, by offset: Int) {
        var order = options.homeOrder
        if let index = order.firstIndex(of: section.rawValue), order.indices.contains(index + offset) {
            order.swapAt(index, index + offset)
            options.homeOrder = order
        }
    }
}

struct VacationPeriod: Codable, Identifiable {
    let description: String
    let start_date: String
    let end_date: String
    let population: String?
    var id: String { start_date + description }
    var start: Date? { VacationCalendar.parse(start_date) }
    var end: Date? { VacationCalendar.parse(end_date) }
}

private struct VacationResponse: Decodable { let results: [VacationPeriod] }

@MainActor
final class VacationCalendar: ObservableObject {
    @Published private(set) var periods: [VacationPeriod] = []
    @Published private(set) var failed = false
    private var loadedZone = ""
    private var loadedAt = Date.distantPast

    nonisolated static func parse(_ text: String) -> Date? {
        ISO8601DateFormatter().date(from: text)
    }
    func load(zone: String) async {
        guard ["A", "B", "C", "Corse"].contains(zone) else { return }
        if loadedZone == zone && Date().timeIntervalSince(loadedAt) < 86400 { return }
        if loadedZone != zone { loadedAt = .distantPast }
        let city = ["A": "Bordeaux", "B": "Nantes", "C": "Toulouse", "Corse": "Corse"][zone] ?? "Toulouse"
        let zoneName = zone == "Corse" ? "Corse" : "Zone " + zone
        var url = URLComponents(string: "https://data.education.gouv.fr/api/explore/v2.1/catalog/datasets/fr-en-calendrier-scolaire/records")!
        url.queryItems = [
            URLQueryItem(name: "where", value: "zones=\"\(zoneName)\" AND location=\"\(city)\""),
            URLQueryItem(name: "order_by", value: "start_date DESC"),
            URLQueryItem(name: "limit", value: "100")
        ]
        let key = "study.vacations." + zone
        if let data = UserDefaults.standard.data(forKey: key),
           let saved = try? JSONDecoder().decode([VacationPeriod].self, from: data) {
            periods = saved
        } else { periods = [] }
        loadedZone = zone
        guard NetworkAvailability.shared.isOnline, let endpoint = url.url else { return }
        do {
            let (data, response) = try await URLSession.shared.data(from: endpoint)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { throw URLError(.badServerResponse) }
            let result = try JSONDecoder().decode(VacationResponse.self, from: data)
            guard loadedZone == zone, !Task.isCancelled else { return }
            let filtered = result.results.filter {
                $0.description.localizedCaseInsensitiveContains("vacances") &&
                $0.population != "Enseignants"
            }
            periods = filtered
            failed = false
            loadedAt = .now
            UserDefaults.standard.set(try JSONEncoder().encode(filtered), forKey: key)
        } catch { if loadedZone == zone { failed = true } }
    }
    func upcoming(now: Date = .now) -> VacationPeriod? {
        periods.filter {
            guard let start = $0.start, let end = $0.end else { return false }
            return end > now && end > start
        }.min { ($0.start ?? .distantFuture) < ($1.start ?? .distantFuture) }
    }
}

@MainActor
final class StudyCalendarExporter: ObservableObject {
    static let shared = StudyCalendarExporter()
    private let store = EKEventStore()
    private let calendarKey = "study.appleCalendarID"
    private let marker = "pronoteplus-lesson:"
    @Published private(set) var status = ""
    private var lastRefresh = Date.distantPast

    func authorize() async -> Bool {
        do { return try await store.requestFullAccessToEvents() }
        catch { return false }
    }
    func refresh(api: APIClient, force: Bool = false) async {
        guard NetworkAvailability.shared.isOnline, api.isConnected,
              EKEventStore.authorizationStatus(for: .event) == .fullAccess,
              force || Date().timeIntervalSince(lastRefresh) > 86400 else { return }
        do {
            let response: TimetableResponse = try await api.fetch("/timetable?days=21&date=" + ClassicDates.key(.now))
            guard !Task.isCancelled else { return }
            if response.lessons.isEmpty {
                status = "Aucun cours disponible sur les 21 prochains jours."
                return
            }
            if sync(response.lessons) {
                lastRefresh = .now
                status = "Calendrier Pronote+ synchronisé."
            }
        } catch { status = "Synchronisation indisponible pour le moment." }
    }
    @discardableResult
    func sync(_ lessons: [LessonItem]) -> Bool {
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess, !lessons.isEmpty else { return false }
        do {
            let calendar: EKCalendar
            if let id = UserDefaults.standard.string(forKey: calendarKey),
               let existing = store.calendar(withIdentifier: id) { calendar = existing }
            else {
                guard let source = store.defaultCalendarForNewEvents?.source else {
                    status = "Aucun calendrier modifiable disponible."
                    return false
                }
                let created = EKCalendar(for: .event, eventStore: store)
                created.title = "Pronote+"
                created.source = source
                try store.saveCalendar(created, commit: true)
                UserDefaults.standard.set(created.calendarIdentifier, forKey: calendarKey)
                calendar = created
            }
            let dates = lessons.compactMap { ClassicDates.parse($0.start) }
            guard let first = dates.min(), let last = dates.max() else { return false }
            let predicate = store.predicateForEvents(withStart: first.addingTimeInterval(-86400),
                end: last.addingTimeInterval(86400), calendars: [calendar])
            let existing = store.events(matching: predicate)
            for lesson in lessons {
                guard !lesson.id.isEmpty else { continue }
                guard let start = ClassicDates.parse(lesson.start), let end = ClassicDates.parse(lesson.end), end > start else { continue }
                let tag = marker + lesson.id
                let event = existing.first { $0.notes?.components(separatedBy: "\n").contains(tag) == true }
                if lesson.cancelled {
                    if let event { try store.remove(event, span: .thisEvent, commit: false) }
                    continue
                }
                if lesson.subject.uppercased().contains("REPAS") { continue }
                let item = event ?? EKEvent(eventStore: store)
                let notes = [lesson.teacher, lesson.group ?? "", tag].filter { !$0.isEmpty }.joined(separator: "\n")
                if let event, event.title == lesson.subject, event.startDate == start, event.endDate == end,
                   event.location == lesson.room, event.notes == notes { continue }
                item.calendar = calendar
                item.title = lesson.subject
                item.startDate = start
                item.endDate = end
                item.location = lesson.room
                item.notes = notes
                try store.save(item, span: .thisEvent, commit: false)
            }
            try store.commit()
            return true
        } catch {
            store.reset()
            status = "Impossible d’enregistrer les cours dans Calendrier."
            return false
        }
    }
}
