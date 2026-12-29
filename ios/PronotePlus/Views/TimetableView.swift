import SwiftUI

struct TimetableView: View {
    @EnvironmentObject var api: APIClient
    @State private var lessons: [LessonItem] = []

    var body: some View {
        NavigationStack {
            Group {
                if lessons.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "calendar")
                            .font(.largeTitle)
                            .foregroundStyle(.secondary)
                        Text("Aucun cours")
                            .font(.headline)
                        Text("Votre emploi du temps apparaîtra ici.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding()
                } else {
                    List(lessons) { lesson in
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(lesson.subject)
                                    .font(.headline)
                                    .strikethrough(lesson.cancelled)
                                Text("\(formatTime(lesson.start)) - \(formatTime(lesson.end)) • \(lesson.room.isEmpty ? "Salle ?" : lesson.room)")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                if !lesson.teacher.isEmpty {
                                    Text(lesson.teacher)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            if lesson.cancelled {
                                Text("Annulé")
                                    .font(.caption.bold())
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(.red.opacity(0.2), in: Capsule())
                                    .foregroundStyle(.red)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
            .navigationTitle("Emploi du temps")
            .refreshable { await load() }
            .task(id: api.isConnected) { await load() }
        }
    }

    private func formatTime(_ iso: String) -> String {
        if iso.count >= 16 {
            let start = iso.index(iso.startIndex, offsetBy: 11)
            let end = iso.index(iso.startIndex, offsetBy: 16)
            return String(iso[start..<end])
        }
        return iso
    }

    private func load() async {
        guard api.isConnected else { return }
        if let res: TimetableResponse = try? await api.fetch("/timetable?days=7") {
            lessons = res.lessons
        }
    }
}
