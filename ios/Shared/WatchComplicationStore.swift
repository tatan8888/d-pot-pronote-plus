import Foundation

#if os(watchOS)
import WidgetKit

enum WatchComplicationStore {
    static let nextLessonKind = "PronotePlusNextLesson"
    static let dayEndKind = "PronotePlusDayEnd"
    static let currentAndNextKind = "PronotePlusCurrentAndNext"
    private static let cacheName = "watch-complications.json"

    private static var cacheURL: URL? {
        let bundle = Bundle.main
        let companion = bundle.object(forInfoDictionaryKey: "WKCompanionAppBundleIdentifier") as? String
        return WatchComplicationGroup.candidates(bundleID: bundle.bundleIdentifier, companionID: companion)
            .lazy.compactMap { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0) }
            .first?.appendingPathComponent(cacheName)
    }

    static func save(_ snapshot: WatchSchoolSnapshot?) {
        guard let cacheURL else { return }
        let value = snapshot.flatMap { $0.options.schedule && $0.account != nil ? WatchComplicationSchedule(snapshot: $0) : nil }
        guard value != read() else { return }
        do {
            if let value {
                try JSONEncoder().encode(value).write(to: cacheURL, options: .atomic)
            } else {
                try FileManager.default.removeItem(at: cacheURL)
            }
        } catch { return }
        WidgetCenter.shared.reloadTimelines(ofKind: nextLessonKind)
        WidgetCenter.shared.reloadTimelines(ofKind: dayEndKind)
        WidgetCenter.shared.reloadTimelines(ofKind: currentAndNextKind)
    }

    static func read() -> WatchComplicationSchedule? {
        guard let cacheURL, let data = try? Data(contentsOf: cacheURL) else { return nil }
        return try? JSONDecoder().decode(WatchComplicationSchedule.self, from: data)
    }
}
#endif

enum WatchComplicationGroup {
    static func candidates(bundleID: String?, companionID: String?) -> [String] {
        // WatchBridge grants group.<signed iPhone bundle ID> to the app and widget.
        // The extension identifies the same host by removing its Watch suffix.
        let suffixes = [".watchkitapp.widgets", ".watchkitapp"]
        let inferredHost = bundleID.flatMap { id in
            suffixes.first(where: { id.hasSuffix($0) }).map { String(id.dropLast($0.count)) }
        }
        let hosts = [companionID, inferredHost].compactMap { $0 }.filter { !$0.isEmpty }
        let groups = hosts.map { "group." + $0 } + ["group.com.pronoteplus.app.watchkitapp"]
        var seen = Set<String>()
        return groups.filter { seen.insert($0).inserted }
    }
}

struct WatchComplicationSchedule: Codable, Equatable {
    struct Lesson: Codable, Equatable {
        let subject: String
        let room: String
        let start: Date
        let end: Date
    }

    struct Day: Codable, Equatable {
        let date: Date
        let lessons: [Lesson]
    }

    enum DayEnd: Equatable {
        case unavailable
        case noClass
        case countingDown(Date)
        case finished
    }

    enum CourseWindow: Equatable {
        case current(Lesson, next: Lesson?)
        case beforeClass(Lesson)
        case breakTime(Lesson)
        case returning(Lesson)
        case noUpcomingClass
    }

    let days: [Day]

    init(snapshot: WatchSchoolSnapshot) {
        days = snapshot.days.sorted { $0.date < $1.date }.map { day in
            let lessons = day.lessons.filter { $0.isClass && $0.start < $0.end }
                .sorted { $0.start < $1.start }
                .map { Lesson(subject: $0.subject, room: $0.room, start: $0.start, end: $0.end) }
            return Day(date: day.date, lessons: lessons)
        }
    }

    func nextLesson(after date: Date) -> Lesson? {
        days.lazy.flatMap(\.lessons).first { $0.start > date }
    }

    func courseWindow(at date: Date, calendar: Calendar = .current) -> CourseWindow {
        let next = nextLesson(after: date)
        let lessons = days.flatMap(\.lessons)
        if let current = lessons.last(where: { $0.start <= date && date < $0.end }) {
            return .current(current, next: next)
        }
        guard let next else { return .noUpcomingClass }
        guard calendar.isDate(next.start, inSameDayAs: date) else { return .returning(next) }
        let afterClass = lessons.contains { $0.end <= date && calendar.isDate($0.end, inSameDayAs: date) }
        return afterClass ? .breakTime(next) : .beforeClass(next)
    }

    func dayEnd(at date: Date, calendar: Calendar = .current) -> DayEnd {
        guard let today = days.first(where: { calendar.isDate($0.date, inSameDayAs: date) }) else {
            return .unavailable
        }
        guard let end = today.lessons.map(\.end).max() else { return .noClass }
        return end > date ? .countingDown(end) : .finished
    }

    func transitionDates(after date: Date, calendar: Calendar = .current) -> [Date] {
        let today = calendar.startOfDay(for: date)
        let midnights = (1...7).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }
        let tomorrow = midnights.first ?? date
        let horizon = midnights.last ?? tomorrow
        let courseBoundaries = days.flatMap(\.lessons).flatMap { [$0.start, $0.end] }
        let changes = (courseBoundaries + midnights).filter { $0 > date && $0 <= horizon }
        return [date] + Set(changes).sorted()
    }
}
