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
        var animation: AnimationStyle? = nil
        var motif: Motif? = nil
        var intensity: Double? = nil
        var cardOpacity: Double? = nil
        var accent: Accent? = nil
        var adaptiveHome: Bool? = nil

        var animationStyle: AnimationStyle { animation ?? (animations ? .fade : .none) }
        var selectedMotif: Motif { motif ?? (background == .pattern ? .diagonal : .none) }
    }

    enum Theme: String, Codable, CaseIterable, Identifiable {
        case classic = "Pronote+"
        case aero = "Frutiger Aero"
        case persona3 = "Persona 3"
        case persona4 = "Persona 4"
        case persona5 = "Persona 5"
        case persona5royal = "Persona 5 Royal"

        var id: String { rawValue }
        var suggestedBackground: Background {
            switch self {
            case .classic: return .gradient
            case .aero: return .aeroHills
            case .persona3: return .blueCity
            case .persona4: return .goldenSun
            case .persona5, .persona5royal: return .redCollage
            }
        }
    }

    enum Background: String, Codable, CaseIterable, Identifiable {
        case solid = "Uni"
        case gradient = "Dégradé"
        case pattern = "Motifs"
        case aeroHills = "Collines Aero"
        case blueCity = "Ville bleue"
        case goldenSun = "Soleil doré"
        case redCollage = "Collage rouge"

        var id: String { rawValue }
    }

    enum Motif: String, Codable, CaseIterable, Identifiable {
        case none = "Aucun", diagonal = "Diagonales", dots = "Points", grid = "Quadrillage", stars = "Étoiles"
        var id: String { rawValue }
    }

    enum AnimationStyle: String, Codable, CaseIterable, Identifiable {
        case none = "Aucune", fade = "Fondu", slide = "Glissement", pulse = "Impulsion"
        var id: String { rawValue }
    }

    enum Accent: String, Codable, CaseIterable, Identifiable {
        case theme = "Du thème", mint = "Menthe", ice = "Glace", amber = "Ambre", red = "Rouge", ivory = "Ivoire"
        var id: String { rawValue }
    }

    struct Day: Codable, Identifiable {
        var id: Date { date }
        let date: Date
        let lessons: [Lesson]
    }

    func preferredDayIndex(at now: Date) -> Int? {
        days.firstIndex { day in day.lessons.contains { $0.isClass && $0.end > now } }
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
