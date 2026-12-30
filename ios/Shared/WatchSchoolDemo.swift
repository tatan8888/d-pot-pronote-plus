import Foundation

extension WatchSchoolSnapshot {
    static func demo() -> WatchSchoolSnapshot {
        let now = Date()
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: now) ?? now
        let first = WatchSchoolSnapshot.Lesson(id: "1", subject: "Mathématiques", teacher: "Mme Martin", room: "203",
                                               start: now.addingTimeInterval(1800), end: now.addingTimeInterval(5400),
                                               cancelled: false, status: "")
        let second = WatchSchoolSnapshot.Lesson(id: "2", subject: "Histoire", teacher: "M. Petit", room: "106",
                                                start: now.addingTimeInterval(7200), end: now.addingTimeInterval(10800),
                                                cancelled: false, status: "Salle modifiée")
        return .init(account: "demo", updatedAt: now, days: [.init(date: now, lessons: [first, second])],
                     homework: [.init(id: "task", subject: "Français", instructions: "Relire le chapitre et répondre aux questions 1 à 3.",
                                      dueDate: tomorrow, source: "ENT", done: false)],
                     periods: [.init(id: "term", name: "Trimestre 2", average: "14,25",
                                     grades: [.init(id: "grade", subject: "Anglais", title: "Compréhension écrite", score: "16,00/20",
                                                    classAverage: "13,50/20", date: now)],
                                     subjectAverages: [.init(subject: "Anglais", average: "16,00"),
                                                       .init(subject: "Mathématiques", average: "12,50"),
                                                       .init(subject: "Histoire", average: "14,25")])],
                     currentPeriod: "Trimestre 2", options: .init())
    }
}
