import Foundation
import WatchConnectivity

@MainActor
final class WatchSchoolSync: NSObject, WCSessionDelegate {
    static let shared = WatchSchoolSync()
    private var snapshot: WatchSchoolSnapshot?
    private var applyCompletion: ((WatchSchoolSnapshot.HomeworkChange) -> Void)?

    func publish(_ value: WatchSchoolSnapshot,
                 onCompletion: @escaping (WatchSchoolSnapshot.HomeworkChange) -> Void) {
        guard WCSession.isSupported() else { return }
        snapshot = value
        applyCompletion = onCompletion
        let session = WCSession.default
        if session.delegate !== self {
            session.delegate = self
            session.activate()
        }
        send()
    }

    private func send() {
        let session = WCSession.default
        guard session.activationState == .activated, session.isPaired, session.isWatchAppInstalled,
              let snapshot, let data = try? JSONEncoder().encode(snapshot) else { return }
        let date = snapshot.updatedAt.timeIntervalSince1970
        let queued = session.outstandingFileTransfers.filter { $0.file.metadata?[WatchSchoolSnapshot.snapshotKey] != nil }
        guard !queued.contains(where: {
            ($0.file.metadata?[WatchSchoolSnapshot.snapshotKey] as? Double) == date
        }) else { return }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("WatchSchool", isDirectory: true)
        let file = directory.appendingPathComponent(UUID().uuidString + ".json")
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            session.transferFile(file, metadata: [WatchSchoolSnapshot.snapshotKey: date])
            for transfer in queued { transfer.cancel() }
        } catch { }
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        Task { @MainActor in self.send() }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) { }
    nonisolated func sessionDidDeactivate(_ session: WCSession) { session.activate() }
    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in self.send() }
    }

    nonisolated func session(_ session: WCSession, didFinish fileTransfer: WCSessionFileTransfer, error: Error?) {
        guard fileTransfer.file.metadata?[WatchSchoolSnapshot.snapshotKey] != nil else { return }
        try? FileManager.default.removeItem(at: fileTransfer.file.fileURL)
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        guard message["requestSchoolSnapshot"] as? Bool == true else { return }
        Task { @MainActor in self.send() }
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
        guard let data = userInfo[WatchSchoolSnapshot.homeworkChangeKey] as? Data,
              let change = try? JSONDecoder().decode(WatchSchoolSnapshot.HomeworkChange.self, from: data) else { return }
        Task { @MainActor in self.applyCompletion?(change) }
    }
}
