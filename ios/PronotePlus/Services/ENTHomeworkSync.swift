import Foundation
import WebKit
import CryptoKit

struct ENTSyncedHomework: Decodable {
    let subject: String
    let instructions: String
    let date: String

    var dueDate: Date? { ClassicDates.parse(date) }
    var id: String {
        let value = [subject, instructions, date].joined(separator: "\u{1f}")
        return "ent-sync:" + SHA256.hash(data: Data(value.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

@MainActor
final class ENTHomeworkSync: NSObject, ObservableObject, WKNavigationDelegate {
    static let shared = ENTHomeworkSync()
    private let urlKey = "ent.homework.page"
    @Published private(set) var status = "Connecte ton ENT pour synchroniser les devoirs."
    @Published private(set) var hasPage = false
    private var browser: WKWebView?
    private var timeout: Task<Void, Never>?
    private var inspection: Task<Void, Never>?
    private var visited: Set<String> = []
    private var pageURL: URL? {
        guard let value = UserDefaults.standard.string(forKey: urlKey),
              let url = URL(string: value), Self.allowed(url) else { return nil }
        return url
    }

    private override init() {
        super.init()
        hasPage = pageURL != nil
        if hasPage { status = "Session ENT enregistrée sur cet iPhone." }
    }

    private static func allowed(_ url: URL) -> Bool {
        guard ENTService.isHTTPS(url), let host = url.host?.lowercased() else { return false }
        return ENTService.isPortal(url) || host == "skolengo.com" || host.hasSuffix(".skolengo.com")
    }

    private static func safePage(_ url: URL) -> Bool {
        guard allowed(url), let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              (parts.path != "/" || !(parts.fragment ?? "").isEmpty),
              !parts.path.lowercased().contains("login") else { return false }
        let sensitive = ["ticket", "code", "token", "session", "auth", "password", "saml", "assertion"]
        let parametersSafe = !(parts.queryItems ?? []).contains { item in
            sensitive.contains { item.name.lowercased().contains($0) }
        }
        return parametersSafe && !(sensitive.contains { (parts.fragment ?? "").lowercased().contains($0) })
    }

    // Called after navigation in the user-visible, authenticated browser.
    func observe(_ webView: WKWebView) {
        inspection?.cancel()
        inspection = Task { @MainActor [weak self, weak webView] in
            for delay in [1, 3, 7] + Array(repeating: 8, count: 60) {
                try? await Task.sleep(nanoseconds: UInt64(delay) * 1_000_000_000)
                guard !Task.isCancelled, let self, let webView,
                      let url = webView.url, Self.allowed(url) else { return }
                let result = await self.inspect(webView)
                guard !Task.isCancelled, webView.url == url else { continue }
                if self.accept(result, at: url) { return }
                if let link = result?["link"] as? String, let target = URL(string: link),
                   Self.safePage(target) {
                    if self.pageURL != target {
                        UserDefaults.standard.set(target.absoluteString, forKey: self.urlKey)
                        self.hasPage = true
                        self.status = "Cahier de textes associé. Synchronisation…"
                        self.refresh()
                    }
                }
            }
        }
    }

    func refresh() {
        guard browser == nil, let url = pageURL else { return }
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        let view = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 844), configuration: config)
        view.navigationDelegate = self
        browser = view
        visited = [url.absoluteString]
        status = "Synchronisation des devoirs ENT…"
        view.load(URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30))
        timeout = Task { @MainActor [weak self, weak view] in
            try? await Task.sleep(nanoseconds: 45_000_000_000)
            guard !Task.isCancelled, let self, self.browser === view else { return }
            self.finish("Synchronisation indisponible. Ouvre l’ENT pour vérifier la session.")
        }
    }

    func forget() {
        inspection?.cancel()
        UserDefaults.standard.removeObject(forKey: urlKey)
        hasPage = false
        finish("Connexion ENT dissociée.")
        HomeworkLibrary().removeSyncedENT()
        NotificationCenter.default.post(name: .entHomeworkUpdated, object: nil)
    }

    private func finish(_ message: String) {
        timeout?.cancel()
        timeout = nil
        let previous = browser
        browser = nil
        previous?.navigationDelegate = nil
        previous?.stopLoading()
        status = message
    }

    private func accept(_ result: [String: Any]?, at url: URL) -> Bool {
        guard let result, result["page"] as? Bool == true, Self.safePage(url) else { return false }
        let raw = result["items"] as? [[String: String]] ?? []
        guard let data = try? JSONSerialization.data(withJSONObject: raw),
              let items = try? JSONDecoder().decode([ENTSyncedHomework].self, from: data) else { return false }
        let valid = items.filter { $0.dueDate != nil && !$0.instructions.isEmpty }
        let empty = result["empty"] as? Bool == true
        guard !valid.isEmpty || empty else { return false }
        UserDefaults.standard.set(url.absoluteString, forKey: urlKey)
        hasPage = true
        HomeworkLibrary().mergeENT(valid)
        NotificationCenter.default.post(name: .entHomeworkUpdated, object: nil)
        if browser != nil { finish("Devoirs ENT synchronisés.") }
        else { status = "Devoirs ENT synchronisés." }
        return true
    }

    private func inspect(_ webView: WKWebView) async -> [String: Any]? {
        await withCheckedContinuation { continuation in
            webView.callAsyncJavaScript(ENTHomeworkReader.script, arguments: [:], in: nil, in: .defaultClient) { result in
                if case .success(let value) = result { continuation.resume(returning: value as? [String: Any]) }
                else { continuation.resume(returning: nil) }
            }
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url, Self.allowed(url) ||
            (ENTService.isHTTPS(url) && url.host?.lowercased() == "cas.mon-ent-occitanie.fr") else {
            decisionHandler(.cancel)
            finish("Session ENT à renouveler. Reconnecte-toi depuis les réglages.")
            return
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        Task { @MainActor [weak self, weak webView] in
            guard let self, let webView else { return }
            for delay in [1, 3, 7] {
                try? await Task.sleep(nanoseconds: UInt64(delay) * 1_000_000_000)
                guard self.browser === webView, let url = webView.url else { return }
                let result = await self.inspect(webView)
                guard self.browser === webView else { return }
                if self.accept(result, at: url) { return }
                if let link = result?["link"] as? String, let target = URL(string: link),
                   Self.safePage(target), self.visited.count < 4,
                   !self.visited.contains(target.absoluteString) {
                    self.visited.insert(target.absoluteString)
                    webView.load(URLRequest(url: target))
                    return
                }
            }
            if self.browser === webView {
                self.finish("Cahier non reconnu ou session expirée. Ouvre l’ENT pour vérifier.")
            }
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        if webView === browser { finish("Connexion ENT indisponible.") }
    }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        if webView === browser { finish("Connexion ENT indisponible.") }
    }
}

extension Notification.Name {
    static let entHomeworkUpdated = Notification.Name("entHomeworkUpdated")
}
