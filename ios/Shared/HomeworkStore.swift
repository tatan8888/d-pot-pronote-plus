import Foundation
import WidgetKit

struct HomeworkWidgetItem: Codable, Equatable, Identifiable {
    let id: String
    let subject: String
    let title: String
    let dueDate: Date
}

struct HomeworkWidgetSnapshot: Codable {
    let entries: [HomeworkWidgetItem]
    let refreshedAt: Date
}

enum SharedHomework {
    static let widgetKind = "PronotePlusHomework"
    static let widgetURL = URL(string: "pronoteplus://homework")!
    private static let key = "homework.widget.snapshot"
    private static let completionPrefix = "homework.done."

    private static var defaults: UserDefaults? {
        UserDefaults(suiteName: SharedSchedule.group)
    }

    static func read() -> HomeworkWidgetSnapshot? {
        guard let data = defaults?.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(HomeworkWidgetSnapshot.self, from: data)
    }

    static func save(_ entries: [HomeworkWidgetItem], refreshedAt: Date = .now) {
        let snapshot = HomeworkWidgetSnapshot(entries: entries, refreshedAt: refreshedAt)
        guard let data = try? JSONEncoder().encode(snapshot), let defaults else { return }
        let previous = read()
        defaults.set(data, forKey: key)
        if previous?.entries != entries || previous?.refreshedAt != refreshedAt {
            WidgetCenter.shared.reloadTimelines(ofKind: widgetKind)
        }
    }

    static func isDone(_ id: String) -> Bool {
        defaults?.bool(forKey: completionPrefix + id) ?? false
    }

    static func setDone(_ done: Bool, id: String) {
        guard let defaults, isDone(id) != done else { return }
        let key = completionPrefix + id
        if done {
            defaults.set(true, forKey: key)
        } else {
            defaults.removeObject(forKey: key)
        }
        WidgetCenter.shared.reloadTimelines(ofKind: widgetKind)
    }

    static func clear() {
        guard let defaults else { return }
        defaults.removeObject(forKey: key)
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix(completionPrefix) {
            defaults.removeObject(forKey: key)
        }
        WidgetCenter.shared.reloadTimelines(ofKind: widgetKind)
    }
}
