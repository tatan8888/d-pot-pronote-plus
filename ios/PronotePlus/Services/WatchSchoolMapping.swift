import Foundation

struct WatchScheduleRefresh {
    let account: String
    let firstDay: Date
    let lessons: [LessonItem]

    static let event = Notification.Name("watchScheduleRefreshed")
}

extension WatchSchoolSnapshot {
    init(account: String?, school: ClassicSnapshot, homework: [LocalHomework], options: Options) {
        self.account = account
        self.options = options
        updatedAt = .now
        days = school.schedules.compactMap { key, rows in
            guard let date = ClassicDates.parse(key) else { return nil }
            let lessons: [Lesson] = rows.compactMap { lesson in
                guard let start = ClassicDates.parse(lesson.start),
                      let end = ClassicDates.parse(lesson.end) else { return nil }
                return Lesson(id: lesson.id, subject: lesson.subject, teacher: lesson.teacher, room: lesson.room,
                              start: start, end: end, cancelled: lesson.cancelled, status: lesson.status)
            }
            return Day(date: date, lessons: lessons.sorted { $0.start < $1.start })
        }.sorted { $0.date < $1.date }
        self.homework = homework.map {
            Homework(id: $0.id, subject: $0.subject, instructions: $0.instructions, dueDate: $0.dueDate,
                     source: $0.source, done: $0.done)
        }.sorted { $0.dueDate < $1.dueDate }
        currentPeriod = school.grades?.currentPeriod
        periods = (school.grades?.periods ?? []).map(Self.mapPeriod)
    }

    private static func mapPeriod(_ period: PeriodItem) -> Period {
        let grades = period.grades.sorted { $0.date > $1.date }.map { grade in
            Grade(id: grade.id, subject: grade.subject, title: grade.title, score: grade.displayValue,
                  classAverage: grade.formattedScore(grade.average), date: ClassicDates.parse(grade.date))
        }
        let subjects = period.averages.map { SubjectAverage(subject: $0.subject, average: $0.student) }
        return Period(id: period.id, name: period.name, average: period.overallAverage,
                      grades: grades, subjectAverages: subjects)
    }
}
