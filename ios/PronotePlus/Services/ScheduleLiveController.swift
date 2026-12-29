import ActivityKit
import SwiftUI

@MainActor
final class ScheduleLiveController: ObservableObject {
    static let shared = ScheduleLiveController()
    @Published private(set) var active = false
    @Published var error: String?

    private init() { active = !Activity<ScheduleActivityAttributes>.activities.isEmpty }

    private func state(_ lesson: ScheduleEntry) -> ScheduleActivityAttributes.ContentState {
        .init(subject: lesson.subject, room: lesson.room, teacher: lesson.teacher, start: lesson.start, end: lesson.end)
    }

    func start(_ lessons: [LessonItem]) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            error = "Les activités en direct sont désactivées dans les réglages iOS."
            return
        }
        guard let next = SharedSchedule.entries(from: lessons).first(where: { !$0.cancelled && $0.end > .now }) else {
            error = "Aucun cours à afficher."
            return
        }
        do {
            let content = ActivityContent(state: state(next), staleDate: next.end)
            _ = try Activity.request(attributes: ScheduleActivityAttributes(), content: content, pushType: nil)
            active = true
            error = nil
        } catch { self.error = error.localizedDescription }
    }

    func update(_ lessons: [LessonItem]) async {
        let activities = Activity<ScheduleActivityAttributes>.activities
        active = !activities.isEmpty
        guard !activities.isEmpty else { return }
        guard let next = SharedSchedule.entries(from: lessons).first(where: { !$0.cancelled && $0.end > .now }) else {
            await stop()
            return
        }
        for activity in activities {
            await activity.update(ActivityContent(state: state(next), staleDate: next.end))
        }
    }

    func stop() async {
        for activity in Activity<ScheduleActivityAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
        active = false
    }
}
