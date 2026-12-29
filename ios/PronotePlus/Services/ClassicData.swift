import Foundation
import CryptoKit

struct ClassicSnapshot: Codable {
    var dashboard: DashboardResponse?
    var grades: GradesResponse?
    var schedules: [String: [LessonItem]] = [:]
}

enum ClassicDiskCache {
    private static func url(_ id: String) -> URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("SchoolCache", isDirectory: true)
            .appendingPathComponent(id + ".json")
    }
    static func read(_ id: String) -> ClassicSnapshot? {
        guard let data = try? Data(contentsOf: url(id)) else { return nil }
        return try? JSONDecoder().decode(ClassicSnapshot.self, from: data)
    }
    static func write(_ snapshot: ClassicSnapshot, id: String) {
        let destination = url(id)
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        try? FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: destination, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
    static func clear(_ id: String) {
        try? FileManager.default.removeItem(at: url(id))
    }
    static func digest(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

struct LocalHomework: Codable, Identifiable {
    let id: String
    let subject: String
    let instructions: String
    let dueDate: Date
    let source: String
    var done: Bool
}

@MainActor
final class HomeworkLibrary: ObservableObject {
    @Published private(set) var items: [LocalHomework] = []
    private let file = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("school-homework.json")

    init() {
        if let data = try? Data(contentsOf: file),
           let saved = try? JSONDecoder().decode([LocalHomework].self, from: data) { items = saved }
    }
    private func persist() {
        items.sort { $0.dueDate < $1.dueDate }
        if let data = try? JSONEncoder().encode(items) {
            try? data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
        let widget = items.map {
            HomeworkWidgetItem(id: $0.id, subject: $0.subject, title: $0.instructions, dueDate: $0.dueDate)
        }
        SharedHomework.save(widget)
    }
    func mergePronote(_ received: [HomeworkItem]) {
        let previous = Dictionary(items.filter { $0.source == "PRONOTE" }.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let rows = received.compactMap { item -> LocalHomework? in
            guard let date = ClassicDates.parse(item.date) else { return nil }
            let id = "pronote:" + item.id
            let done = previous[id]?.done ?? item.done
            if done { SharedHomework.setDone(true, id: id) }
            return LocalHomework(id: id, subject: item.subject, instructions: item.description,
                                 dueDate: date, source: "PRONOTE", done: done)
        }
        items.removeAll { $0.source == "PRONOTE" }
        items += rows
        persist()
    }
    func add(_ draft: ENTHomeworkDraft) {
        items.append(LocalHomework(id: "ent:" + UUID().uuidString, subject: draft.subject,
                                   instructions: draft.instructions, dueDate: draft.dueDate, source: "ENT", done: false))
        persist()
    }
    func mergeENT(_ received: [ENTSyncedHomework]) {
        for item in received {
            guard let date = item.dueDate else { continue }
            if !items.contains(where: { $0.id == item.id }) {
                // Older imports may contain only the first line of the instructions.
                let previous = items.firstIndex {
                    $0.id.hasPrefix("ent-sync:") && $0.subject == item.subject &&
                    $0.dueDate == date && !$0.instructions.isEmpty &&
                    item.instructions.hasPrefix($0.instructions + "\n")
                }
                let done = previous.map { items[$0].done } ?? SharedHomework.isDone(item.id)
                if let previous { items.remove(at: previous) }
                SharedHomework.setDone(done, id: item.id)
                items.append(LocalHomework(id: item.id, subject: item.subject, instructions: item.instructions,
                                           dueDate: date, source: "ENT", done: done))
            }
        }
        persist()
    }
    func removeSyncedENT() {
        items.removeAll { $0.id.hasPrefix("ent-sync:") }
        persist()
    }
    func toggle(_ id: String) {
        guard let item = items.first(where: { $0.id == id }) else { return }
        setCompletion(!item.done, id: id)
    }
    func setCompletion(_ done: Bool, id: String) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        guard items[index].done != done else { return }
        items[index].done = done
        SharedHomework.setDone(done, id: id)
        persist()
    }
    func refreshCompletion() {
        var changed = false
        for index in items.indices {
            let done = SharedHomework.isDone(items[index].id)
            if items[index].done != done { items[index].done = done; changed = true }
        }
        if changed { persist() }
    }
    func reloadFromDisk() {
        if let data = try? Data(contentsOf: file),
           let saved = try? JSONDecoder().decode([LocalHomework].self, from: data) {
            items = saved
        }
        refreshCompletion()
    }
    func remove(_ id: String) {
        guard items.contains(where: { $0.id == id && $0.source == "ENT" }) else { return }
        items.removeAll { $0.id == id }
        SharedHomework.setDone(false, id: id)
        persist()
    }
    func clear() {
        items = []
        try? FileManager.default.removeItem(at: file)
        SharedHomework.clear()
    }
}
