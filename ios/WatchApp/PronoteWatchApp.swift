import SwiftUI
import WatchConnectivity

@main
struct PronoteWatchApp: App {
    @StateObject private var store = WatchSchoolStore()
    @Environment(\.scenePhase) private var phase
    @AppStorage("watch.appearance.override") private var localAppearance = Data()

    var body: some Scene {
        WindowGroup {
            screen
                .onChange(of: phase) { _, value in
                    if value == .active { store.requestRefresh() }
                }
        }
    }

    @ViewBuilder private var screen: some View {
        #if targetEnvironment(simulator)
        if let page = ProcessInfo.processInfo.environment["PRONOTE_WATCH_DEMO"] {
            let themes: [String: WatchSchoolSnapshot.Theme] = [
                "Aero": .aero, "Persona3": .persona3, "Persona4": .persona4,
                "Persona5": .persona5, "Royal": .persona5royal
            ]
            let theme = themes[page]
            WatchSchoolScreen(data: .demo(), options: .init(), phoneReachable: false,
                              demoPage: theme == nil ? page : nil,
                              appearanceOverride: theme.map { .init(theme: $0, background: $0.suggestedBackground) })
        } else {
            liveScreen
        }
        #else
        liveScreen
        #endif
    }

    private var liveScreen: some View {
        WatchSchoolScreen(data: store.displayed, options: store.displayed?.options ?? .init(),
                          phoneReachable: store.reachable, onRefresh: store.requestRefresh,
                          onHomework: store.toggle,
                          appearanceOverride: try? JSONDecoder().decode(WatchSchoolSnapshot.Appearance.self, from: localAppearance),
                          onAppearance: { value in
                              localAppearance = value.flatMap { try? JSONEncoder().encode($0) } ?? Data()
                          })
    }
}

@MainActor
final class WatchSchoolStore: NSObject, ObservableObject, WCSessionDelegate {
    private struct Saved: Codable {
        var snapshot: WatchSchoolSnapshot?
        var pending: [String: WatchSchoolSnapshot.HomeworkChange] = [:]
    }

    @Published private var saved = Saved()
    @Published private(set) var reachable = false
    private let file = URL.applicationSupportDirectory.appendingPathComponent("school-watch.json")

    override init() {
        super.init()
        if let data = try? Data(contentsOf: file),
           let cached = try? JSONDecoder().decode(Saved.self, from: data) { saved = cached }
        WatchComplicationStore.save(saved.snapshot)
        if WCSession.isSupported() {
            WCSession.default.delegate = self
            WCSession.default.activate()
        }
    }

    var displayed: WatchSchoolSnapshot? {
        guard var snapshot = saved.snapshot else { return nil }
        for index in snapshot.homework.indices {
            let id = snapshot.homework[index].id
            if let change = saved.pending[id] { snapshot.homework[index].done = change.done }
        }
        return snapshot
    }

    func toggle(_ homework: WatchSchoolSnapshot.Homework) {
        guard let account = saved.snapshot?.account else { return }
        saved.pending[homework.id] = .init(account: account, id: homework.id, done: !homework.done, time: .now)
        persist()
        flushChanges()
    }

    func requestRefresh() {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated else { return }
        reachable = WCSession.default.isReachable
        flushChanges()
        if reachable {
            WCSession.default.sendMessage(["requestSchoolSnapshot": true], replyHandler: nil, errorHandler: nil)
        }
    }

    private func persist() {
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(saved).write(to: file, options: .atomic)
        } catch { }
    }

    private func flushChanges() {
        let session = WCSession.default
        guard session.activationState == .activated else { return }
        let queued = session.outstandingUserInfoTransfers.compactMap { transfer in
            (transfer.userInfo[WatchSchoolSnapshot.homeworkChangeKey] as? Data).flatMap {
                try? JSONDecoder().decode(WatchSchoolSnapshot.HomeworkChange.self, from: $0)
            }
        }
        for change in saved.pending.values where !queued.contains(where: { $0.id == change.id && $0.time == change.time }) {
            if let data = try? JSONEncoder().encode(change) {
                session.transferUserInfo([WatchSchoolSnapshot.homeworkChangeKey: data])
            }
        }
    }

    private func receive(_ value: WatchSchoolSnapshot) {
        guard value.updatedAt > (saved.snapshot?.updatedAt ?? .distantPast) else { return }
        var pending = saved.pending
        if saved.snapshot?.account != value.account { pending.removeAll() }
        for item in value.homework {
            if let change = pending[item.id], change.done == item.done, value.updatedAt >= change.time {
                pending.removeValue(forKey: item.id)
            }
        }
        let homeworkIDs = Set(value.homework.map(\.id))
        pending = pending.filter { homeworkIDs.contains($0.key) }
        saved = .init(snapshot: value, pending: pending)
        persist()
        WatchComplicationStore.save(value)
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        Task { @MainActor in self.requestRefresh() }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor in self.requestRefresh() }
    }

    nonisolated func session(_ session: WCSession, didReceive file: WCSessionFile) {
        guard file.metadata?[WatchSchoolSnapshot.snapshotKey] != nil,
              let data = try? Data(contentsOf: file.fileURL),
              let value = try? JSONDecoder().decode(WatchSchoolSnapshot.self, from: data) else { return }
        Task { @MainActor in self.receive(value) }
    }
}
