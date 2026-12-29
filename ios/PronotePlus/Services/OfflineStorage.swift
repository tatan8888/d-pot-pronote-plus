import Foundation
import Network
import Combine

@MainActor
final class NetworkAvailability: ObservableObject {
    static let shared = NetworkAvailability()
    @Published private(set) var isOnline = false
    @Published private(set) var hasStatus = false
    private let monitor = NWPathMonitor()

    private init() {
        monitor.pathUpdateHandler = { path in
            let online = path.status == .satisfied
            Task { @MainActor in
                self.isOnline = online
                self.hasStatus = true
            }
        }
        monitor.start(queue: DispatchQueue(label: "pronote.network"))
    }

    func waitForInitialStatus() async {
        for _ in 0..<20 where !hasStatus && !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
    }
}

enum SchoolResponseCache {
    private static let readable: Set<String> = [
        "/grades", "/timetable", "/dashboard", "/homework", "/report", "/carnet",
        "/information", "/information/detail", "/meals", "/profile/photo", "/notifications"
    ]
    private static func directory(_ account: String) -> URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("SchoolResponses", isDirectory: true)
            .appendingPathComponent(account, isDirectory: true)
    }
    private static func file(_ path: String, account: String) -> URL? {
        let endpoint = path.split(separator: "?").first.map(String.init) ?? path
        guard readable.contains(endpoint) else { return nil }
        return directory(account).appendingPathComponent(ClassicDiskCache.digest(path) + ".json")
    }
    static func hasData(_ account: String) -> Bool {
        let files = try? FileManager.default.contentsOfDirectory(at: directory(account), includingPropertiesForKeys: nil)
        return files?.isEmpty == false
    }
    static func read(_ path: String, account: String) -> Data? {
        guard let url = file(path, account: account) else { return nil }
        return try? Data(contentsOf: url)
    }
    static func write(_ data: Data, path: String, account: String) {
        guard let url = file(path, account: account) else { return }
        do {
            try FileManager.default.createDirectory(at: directory(account), withIntermediateDirectories: true)
            try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch { }
    }
    static func clear(_ account: String) {
        try? FileManager.default.removeItem(at: directory(account))
    }
}
