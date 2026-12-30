import Foundation

struct WatchSchoolSnapshot: Codable {
    let account: String?
    let updatedAt: Date
    let days: [Day]
    var homework: [Homework]
    let periods: [Period]
    let currentPeriod: String?
    let options: Options

    struct Options: Codable, Equatable {
        var schedule = true
        var homework = true
        var grades = true
        var appearance: Appearance? = nil
    }

    struct Appearance: Codable, Equatable {
        var theme: Theme = .classic
        var background: Background = .gradient
        var animations = true
    }

    enum Theme: String, Codable, CaseIterable, Identifiable {
        case classic = "Pronote+"
        case aero = "Frutiger Aero"
        case persona3 = "Persona 3"
        case persona4 = "Persona 4"
        case persona5 = "Persona 5"

        var id: String { rawValue }
    }

    enum Background: String, Codable, CaseIterable, Identifiable {
        case solid = "Uni"
        case gradient = "Dégradé"
        case pattern = "Motifs"

        var id: String { rawValue }
    }

    struct Day: Codable, Identifiable {
        var id: Date { date }
        let date: Date
        let lessons: [Lesson]
    }

    struct Lesson: Codable, Identifiable {
        let id: String
        let subject: String
        let teacher: String
        let room: String
        let start: Date
        let end: Date
        let cancelled: Bool
        let status: String

        var isClass: Bool {
            let name = subject.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            return !cancelled && !name.contains("repas") && !name.contains("dejeuner") && name != "pas de cours"
        }
    }

    struct Homework: Codable, Identifiable {
        let id: String
        let subject: String
        let instructions: String
        let dueDate: Date
        let source: String
        var done: Bool
    }

    struct Period: Codable, Identifiable {
        let id: String
        let name: String
        let average: String
        let grades: [Grade]
        var subjectAverages: [SubjectAverage]? = nil
    }

    struct SubjectAverage: Codable, Identifiable {
        var id: String { subject }
        let subject: String
        let average: String
    }

    struct Grade: Codable, Identifiable {
        let id: String
        let subject: String
        let title: String?
        let score: String
        let classAverage: String
        let date: Date?
    }

    struct HomeworkChange: Codable {
        let account: String
        let id: String
        let done: Bool
        let time: Date
    }

    static let snapshotKey = "schoolSnapshot"
    static let homeworkChangeKey = "schoolHomeworkChange"
}
