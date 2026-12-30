import Foundation

struct AuthStatusResponse: Codable {
    let connected: Bool
    let studentName: String?
    let schoolName: String?
    let className: String?
    let error: String?

    enum CodingKeys: String, CodingKey {
        case connected
        case studentName = "student_name"
        case schoolName = "school_name"
        case className = "class_name"
        case error
    }
}

struct DashboardResponse: Codable {
    let studentName: String
    let overallAverage: String
    let nextLessons: [LessonItem]
    let upcomingHomework: [HomeworkItem]
    let unreadNotifications: Int

    enum CodingKeys: String, CodingKey {
        case studentName = "student_name"
        case overallAverage = "overall_average"
        case nextLessons = "next_lessons"
        case upcomingHomework = "upcoming_homework"
        case unreadNotifications = "unread_notifications"
    }
}

struct GradesResponse: Codable {
    let currentPeriod: String
    let periods: [PeriodItem]

    enum CodingKeys: String, CodingKey {
        case currentPeriod = "current_period"
        case periods
    }
}

struct PeriodItem: Codable, Identifiable {
    let id: String
    let name: String
    let overallAverage: String
    let classOverallAverage: String
    let grades: [GradeItem]
    let averages: [SubjectAverageItem]
    var estimatedAverage: String? {
        let values = averages.compactMap(\.studentNum)
        guard !values.isEmpty else { return nil }
        return (values.reduce(0, +) / Double(values.count))
            .formatted(.number.locale(Locale(identifier: "fr_FR")).precision(.fractionLength(2)))
    }

    enum CodingKeys: String, CodingKey {
        case id, name, grades, averages
        case overallAverage = "overall_average"
        case classOverallAverage = "class_overall_average"
    }
}

struct GradeItem: Codable, Identifiable {
    let id: String
    let subject: String
    let title: String?
    let grade: String
    let gradeNum: Double?
    let outOf: String
    let outOfNum: Double
    let coefficient: Double
    let average: String
    let comment: String
    let date: String
    let classMax: String?
    let classMin: String?

    enum CodingKeys: String, CodingKey {
        case id, subject, title, grade, coefficient, average, comment, date, classMax, classMin
        case gradeNum = "grade_num"
        case outOf = "out_of"
        case outOfNum = "out_of_num"
    }
}

struct SubjectAverageItem: Codable, Identifiable {
    var id: String { subject }
    let subject: String
    let student: String
    let studentNum: Double?
    let classAverage: String
    let appreciation: String?

    enum CodingKeys: String, CodingKey {
        case subject, student, appreciation
        case studentNum = "student_num"
        case classAverage = "class_average"
    }
}

struct TimetableResponse: Codable {
    let lessons: [LessonItem]
}

struct LessonItem: Codable, Identifiable {
    let id: String
    let subject: String
    let teacher: String
    let room: String
    let start: String
    let end: String
    let cancelled: Bool
    let status: String
    let group: String?
    let color: String?
}

struct HomeworkItem: Codable, Identifiable {
    let id: String
    let subject: String
    let description: String
    let date: String
    let done: Bool
}

struct NotificationsResponse: Codable {
    let notifications: [NotificationItem]
}

struct SchoolReport: Codable {
    let available: Bool
    let subjects: [ReportSubject]
    let comments: [String]
}

struct ReportSubject: Codable, Identifiable {
    let id: String
    let name: String
    let teachers: [String]
    let comments: [String]
    let average: String
    let classAverage: String
}

struct SchoolCarnet: Codable {
    let events: [SchoolEvent]
}

struct SchoolInformation: Codable, Identifiable {
    let id: String
    let title: String
    let author: String
    let date: String
    let category: String
    let read: Bool
}

struct SchoolInformationList: Codable {
    let items: [SchoolInformation]
}

struct SchoolInformationDetail: Codable {
    let paragraphs: [String]
}

struct SchoolMeal: Codable, Identifiable {
    let id: String
    let date: String
    let name: String
    let dishes: [String]
}

struct SchoolMeals: Codable {
    let meals: [SchoolMeal]
}

struct SchoolEvent: Codable, Identifiable {
    let id: String
    let kind: String
    let start: String
    let end: String
    let reasons: [String]
    let justified: Bool
    let hours: String
}

struct NotificationItem: Codable, Identifiable {
    let id: Int
    let category: String
    let title: String
    let body: String
    let createdAt: String
    let isRead: Bool
    var scheduleAlertKind: String? = nil

    enum CodingKeys: String, CodingKey {
        case id, category, title, body
        case createdAt = "created_at"
        case isRead = "is_read"
        case scheduleAlertKind = "schedule_alert_kind"
    }
}
