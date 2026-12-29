import Foundation
import Security
import SwiftUI
import UserNotifications
import UIKit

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
    @Published var useServer: Bool {
        didSet { UserDefaults.standard.set(useServer, forKey: "connection.useServer") }
    }
    @Published var pushEnabled: Bool {
        didSet { UserDefaults.standard.set(pushEnabled, forKey: "notifications.remote") }
    }
    @Published var pushStatus: String?

    private init() {
        let defaults = UserDefaults.standard
        useServer = defaults.bool(forKey: "connection.useServer")
        pushEnabled = defaults.bool(forKey: "notifications.remote")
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
    var hasAccount: Bool { useServer ? hasServerConfiguration : NativePronote.shared.hasAccount }
    var cacheIdentifier: String? {
        if useServer {
            return hasServerConfiguration ? ClassicDiskCache.digest(serverURL + "|" + apiToken) : nil
        }
        return NativePronote.shared.cacheIdentifier
    }
    var hasCachedData: Bool {
        guard let id = cacheIdentifier else { return false }
        return SchoolResponseCache.hasData(id) || ClassicDiskCache.read(id) != nil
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
        let account = cacheIdentifier
        let network = NetworkAvailability.shared
        if !network.hasStatus { await network.waitForInitialStatus() }
        func cached() throws -> T {
            guard let account, let data = SchoolResponseCache.read(path, account: account) else {
                throw URLError(.notConnectedToInternet)
            }
            return try JSONDecoder().decode(T.self, from: data)
        }
        func decode(_ data: Data) throws -> T {
            let result = try JSONDecoder().decode(T.self, from: data)
            if let account, account == cacheIdentifier { SchoolResponseCache.write(data, path: path, account: account) }
            return result
        }
        if network.hasStatus && !network.isOnline { return try cached() }
        do {
        if !useServer {
            let data = try await NativePronote.shared.response(path)
            return try decode(data)
        }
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
        return try decode(data)
        } catch let error as URLError where [.notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed].contains(error.code) {
            if path != "/auth/status" { return try cached() }
            throw error
        }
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
                lastError = useServer
                    ? "Serveur inaccessible. Vérifiez Tailscale et le serveur Termux."
                    : "Pronote est inaccessible. Vérifie ta connexion et réessaie."
            } else {
                lastError = error.localizedDescription
            }
        }
    }

    func loginWithQR(qrJSON: String, pin: String) async throws {
        if !useServer {
            try await NativePronote.shared.connectQR(qrJSON, pin: pin)
            await checkStatus()
            return
        }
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
        guard pushEnabled, useServer, hasServerConfiguration else { return }
        let body = try? JSONSerialization.data(withJSONObject: ["device_token": token])
        guard let req = try? makeRequest(path: "/devices/register", method: "POST", body: body) else { return }
        do {
            let (_, response) = try await URLSession.shared.data(for: req)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                pushStatus = "Le serveur a refusé le jeton APNs."
                return
            }
            pushStatus = "Notifications push enregistrées sur le serveur."
            UserDefaults.standard.set(token, forKey: "notifications.deviceToken")
        } catch { pushStatus = "Impossible d’enregistrer le jeton sur le serveur." }
    }

    func setPushEnabled(_ enabled: Bool) async {
        guard enabled else {
            if useServer, let token = UserDefaults.standard.string(forKey: "notifications.deviceToken"),
               let body = try? JSONSerialization.data(withJSONObject: ["device_token": token]),
               let req = try? makeRequest(path: "/devices/unregister", method: "POST", body: body) {
                if let (_, response) = try? await URLSession.shared.data(for: req),
                   (response as? HTTPURLResponse)?.statusCode == 200 {
                    UserDefaults.standard.removeObject(forKey: "notifications.deviceToken")
                }
            }
            pushEnabled = false
            UIApplication.shared.unregisterForRemoteNotifications()
            pushStatus = "Notifications push désactivées."
            return
        }
        guard useServer, hasServerConfiguration else {
            pushEnabled = false
            pushStatus = "Les push nécessitent un serveur APNs configuré et une signature autorisée."
            return
        }
        do {
            let allowed = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
            guard allowed else {
                pushEnabled = false
                pushStatus = "Autorise les notifications dans les réglages iOS."
                return
            }
            pushEnabled = true
            pushStatus = "Enregistrement auprès d’Apple…"
            UIApplication.shared.registerForRemoteNotifications()
        } catch { pushEnabled = false; pushStatus = error.localizedDescription }
    }

    func updatePreferences(_ prefs: [String: Bool]) async {
        if !useServer {
            NativePronote.shared.updatePreferences(prefs)
            return
        }
        let body = try? JSONSerialization.data(withJSONObject: ["preferences": prefs])
        guard let req = try? makeRequest(path: "/notifications/preferences", method: "PUT", body: body) else { return }
        _ = try? await URLSession.shared.data(for: req)
    }

    func loginWithPassword(url: String, username: String, password: String, accountPIN: String? = nil) async throws {
        try await NativePronote.shared.connectPassword(url: url, username: username, password: password, accountPIN: accountPIN)
        if pushEnabled { await setPushEnabled(false) }
        useServer = false
        await checkStatus()
        await requestLocalPermission()
    }

    func loginDirectQR(_ json: String, pin: String, accountPIN: String? = nil) async throws {
        try await NativePronote.shared.connectQR(json, pin: pin, accountPIN: accountPIN)
        if pushEnabled { await setPushEnabled(false) }
        useServer = false
        await checkStatus()
        await requestLocalPermission()
    }

    func loginENT(url: String) async throws {
        try await NativePronote.shared.connectENT(url: url)
        if pushEnabled { await setPushEnabled(false) }
        useServer = false
        await checkStatus()
        await requestLocalPermission()
    }

    func requestLocalPermission() async {
        do {
            let allowed = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
            pushStatus = allowed ? "Alertes autorisées." : "Autorise les notifications dans les réglages iOS."
        } catch { pushStatus = error.localizedDescription }
    }

    func disconnect() async {
        if let cacheIdentifier {
            ClassicDiskCache.clear(cacheIdentifier)
            SchoolResponseCache.clear(cacheIdentifier)
        }
        SharedHomework.clear()
        if pushEnabled { await setPushEnabled(false) }
        if !useServer { NativePronote.shared.disconnect() }
        await ScheduleLiveController.shared.stop()
        isConnected = false
        studentName = ""
        lastError = nil
    }
}
