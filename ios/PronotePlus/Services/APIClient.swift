import Foundation
import Security
import SwiftUI

private struct ConnectionError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

private enum TokenStore {
    static let service = "PronotePlus.API"
    static let account = "server-token"

    static func read() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func save(_ token: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let attributes: [String: Any] = [kSecValueData as String: Data(token.utf8)]
        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var item = query
            item.merge(attributes) { _, new in new }
            item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            _ = SecItemAdd(item as CFDictionary, nil)
        }
    }
}

@MainActor
final class APIClient: ObservableObject {
    static let shared = APIClient()

    @Published var serverURL: String {
        didSet { UserDefaults.standard.set(serverURL, forKey: "server_url") }
    }
    @Published var apiToken: String {
        didSet { TokenStore.save(apiToken) }
    }

    private init() {
        let defaults = UserDefaults.standard
        serverURL = defaults.string(forKey: "server_url") ?? ""
        let oldToken = defaults.string(forKey: "api_token") ?? ""
        apiToken = TokenStore.read() ?? oldToken
        if !oldToken.isEmpty {
            TokenStore.save(apiToken)
            if TokenStore.read() != nil { defaults.removeObject(forKey: "api_token") }
        }
    }

    @Published var isConnected: Bool = false
    @Published var studentName: String = ""
    @Published var lastError: String?

    var hasServerConfiguration: Bool {
        !serverURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !apiToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func makeRequest(path: String, method: String = "GET", body: Data? = nil) throws -> URLRequest {
        guard hasServerConfiguration else {
            throw ConnectionError(message: "Renseignez l’adresse du serveur Android et sa clé API.")
        }
        let base = serverURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let origin = URL(string: base), let host = origin.host,
              origin.user == nil, origin.password == nil, origin.query == nil,
              origin.fragment == nil else {
            throw ConnectionError(message: "Adresse invalide. Saisissez une URL complète, par exemple http://100.64.1.2:8765.")
        }
        let parts = host.split(separator: ".", omittingEmptySubsequences: false).compactMap { Int($0) }
        let tailnet = parts.count == 4 && parts.allSatisfy { (0...255).contains($0) } &&
            host.split(separator: ".", omittingEmptySubsequences: false).count == 4 &&
            parts[0] == 100 && (64...127).contains(parts[1])
        guard origin.scheme?.lowercased() == "https" ||
                (origin.scheme?.lowercased() == "http" && (tailnet || host == "localhost" || host == "127.0.0.1")),
              let url = URL(string: "\(base)\(path)") else {
            throw ConnectionError(message: "Utilisez l’adresse HTTPS du serveur ou son adresse IP Tailscale avec http://.")
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 25
        req.httpMethod = method
        req.setValue("Bearer \(apiToken.trimmingCharacters(in: .whitespacesAndNewlines))", forHTTPHeaderField: "Authorization")
        if let body {
            req.httpBody = body
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return req
    }

    func fetch<T: Decodable>(_ path: String) async throws -> T {
        let req = try makeRequest(path: path)
        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        if http.statusCode == 401 {
            throw ConnectionError(message: "Clé API refusée. Vérifiez la valeur API_TOKEN du serveur.")
        }
        if http.statusCode == 404 {
            throw ConnectionError(message: "Ce serveur ne répond pas comme Pronote+. Vérifiez l’adresse et le port.")
        }
        guard (200...299).contains(http.statusCode) else {
            throw ConnectionError(message: "Le serveur a répondu avec le code \(http.statusCode).")
        }
        return try JSONDecoder().decode(T.self, from: data)
    }

    func checkStatus() async {
        do {
            let status: AuthStatusResponse = try await fetch("/auth/status")
            isConnected = status.connected
            studentName = status.studentName ?? ""
            lastError = status.error
        } catch {
            isConnected = false
            if let urlError = error as? URLError, urlError.code != .badURL {
                lastError = "Serveur inaccessible. Vérifiez que Tailscale est connecté et que le serveur Termux fonctionne."
            } else {
                lastError = error.localizedDescription
            }
        }
    }

    func loginWithQR(qrJSON: String, pin: String) async throws {
        guard let qrData = qrJSON.data(using: .utf8),
              let qrDict = try JSONSerialization.jsonObject(with: qrData) as? [String: Any] else {
            throw NSError(domain: "PronotePlus", code: 1, userInfo: [NSLocalizedDescriptionKey: "QR code invalide"])
        }
        let payload: [String: Any] = ["qr_data": qrDict, "pin": pin]
        let body = try JSONSerialization.data(withJSONObject: payload)
        let req = try makeRequest(path: "/auth/qr", method: "POST", body: body)
        let (_, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        guard (200...299).contains(http.statusCode) else {
            if http.statusCode == 401 {
                throw ConnectionError(message: "Clé API refusée. Vérifiez API_TOKEN dans Termux.")
            }
            throw ConnectionError(message: "Connexion refusée par le serveur. Vérifiez le QR et son PIN, puis réessayez avec un nouveau QR.")
        }
        await checkStatus()
    }

    func registerDeviceToken(_ token: String) async {
        guard !apiToken.isEmpty else { return }
        let body = try? JSONSerialization.data(withJSONObject: ["device_token": token])
        guard let req = try? makeRequest(path: "/devices/register", method: "POST", body: body) else { return }
        _ = try? await URLSession.shared.data(for: req)
    }

    func updatePreferences(_ prefs: [String: Bool]) async {
        let body = try? JSONSerialization.data(withJSONObject: ["preferences": prefs])
        guard let req = try? makeRequest(path: "/notifications/preferences", method: "PUT", body: body) else { return }
        _ = try? await URLSession.shared.data(for: req)
    }
}
