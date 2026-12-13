import Foundation
import SwiftUI

@MainActor
final class APIClient: ObservableObject {
    static let shared = APIClient()

    @AppStorage("server_url") var serverURL: String = "http://100.64.0.1:8000"
    @AppStorage("api_token") var apiToken: String = ""

    @Published var isConnected: Bool = false
    @Published var studentName: String = ""
    @Published var lastError: String?

    private func makeRequest(path: String, method: String = "GET", body: Data? = nil) throws -> URLRequest {
        let base = serverURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: "\(base)\(path)") else {
            throw URLError(.badURL)
        }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue("Bearer \(apiToken)", forHTTPHeaderField: "Authorization")
        if let body {
            req.httpBody = body
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return req
    }

    func fetch<T: Decodable>(_ path: String) async throws -> T {
        let req = try makeRequest(path: path)
        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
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
            lastError = error.localizedDescription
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
        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let msg = String(data: data, encoding: .utf8) ?? "Erreur de connexion"
            throw NSError(domain: "PronotePlus", code: 2, userInfo: [NSLocalizedDescriptionKey: msg])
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
