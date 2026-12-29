import Foundation
import WidgetKit
import ActivityKit

struct ScheduleActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        let subject: String
        let room: String
        let teacher: String
        let start: Date
        let end: Date
    }
}

struct ScheduleEntry: Codable, Identifiable {
    let id: String
    let subject: String
    let teacher: String
    let room: String
    let start: Date
    let end: Date
    let cancelled: Bool
}

enum SharedSchedule {
    static let group = "group.com.pronoteplus.app"
    private static let key = "schedule.entries"

    static func read() -> [ScheduleEntry] {
        guard let data = UserDefaults(suiteName: group)?.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([ScheduleEntry].self, from: data)) ?? []
    }

    static func entries(from lessons: [LessonItem]) -> [ScheduleEntry] {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        return lessons.compactMap { lesson -> ScheduleEntry? in
            guard let start = formatter.date(from: String(lesson.start.prefix(19))),
                  let end = formatter.date(from: String(lesson.end.prefix(19))) else { return nil }
            return ScheduleEntry(id: lesson.id, subject: lesson.subject, teacher: lesson.teacher,
                                 room: lesson.room, start: start, end: end, cancelled: lesson.cancelled)
        }.sorted { $0.start < $1.start }
    }

    static func save(_ lessons: [LessonItem]) {
        let entries = entries(from: lessons)
        if let data = try? JSONEncoder().encode(entries) {
            UserDefaults(suiteName: group)?.set(data, forKey: key)
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    static func clear() {
        UserDefaults(suiteName: group)?.removeObject(forKey: key)
        WidgetCenter.shared.reloadAllTimelines()
    }
}
