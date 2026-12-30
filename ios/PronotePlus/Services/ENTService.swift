import Foundation
import WebKit

enum ENTDestination: String, Identifiable {
    case home, homework, messages

    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: return "Mon ENT Occitanie"
        case .homework: return "Cahier de textes ENT"
        case .messages: return "Messagerie ENT"
        }
    }

    var menuLabel: String? {
        switch self {
        case .home: return nil
        case .homework: return "Cahier de textes"
        case .messages: return "Messagerie"
        }
    }
}

struct ENTHomeworkDraft {
    let subject: String
    let instructions: String
    let dueDate: Date
}

enum ENTService {
    static let portalPreference = "ent.occitanie.portal"
    static let defaultPortal = "https://borde-basse.mon-ent-occitanie.fr/"
    static let directoryURL = URL(string: "https://www.mon-ent-occitanie.fr/")!

    static func portalURL(from text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let rawURL = trimmed.contains("://") ? trimmed : "https://\(trimmed)"
        guard let input = URL(string: rawURL), isPortal(input), input.port == nil,
              let host = input.host?.lowercased() else { return nil }
        return URL(string: "https://\(host)/")
    }

    static func isHTTPS(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "https" && url.host != nil && url.user == nil && url.password == nil
    }

    static func isPortal(_ url: URL) -> Bool {
        guard isHTTPS(url), let host = url.host?.lowercased() else { return false }
        return host.hasSuffix(".mon-ent-occitanie.fr") && host != "cas.mon-ent-occitanie.fr"
    }

    static func loginURL(for portal: URL) -> URL {
        guard portal.host == "borde-basse.mon-ent-occitanie.fr",
              let service = URL(string: "/sg.do?PROC=IDENTIFICATION_FRONT", relativeTo: portal)?.absoluteURL else {
            return portal
        }
        var cas = URLComponents()
        cas.scheme = "https"
        cas.host = "cas.mon-ent-occitanie.fr"
        cas.path = "/login"
        cas.queryItems = [
            URLQueryItem(name: "service", value: service.absoluteString),
            URLQueryItem(name: "selection", value: "TOULO-EDU_parent_eleve"),
        ]
        return cas.url ?? portal
    }

    @MainActor
    static func confirmsSession(in webView: WKWebView, portal: URL) async -> Bool {
        guard let current = webView.url, isPortal(current), current.host == portal.host else { return false }
        let script = #"""
        const label = value => String(value || '').normalize('NFD').replace(/[\u0300-\u036f]/g, '')
          .trim().toLowerCase().replace(/\s+/g, ' ');
        const controls = Array.from(document.querySelectorAll('a[href],button,[role="button"]'));
        const visible = control => control.getClientRects().length > 0;
        const labels = control => [control.getAttribute('aria-label'), control.title, control.textContent].map(label);
        const signOut = controls.some(control =>
          /[?&](?:proc=deconnexion_front|proc=logout)(?:&|$)/i.test(control.getAttribute('href') || '') ||
          (visible(control) && labels(control).some(text => /^(se deconnecter|deconnexion)$/.test(text)))
        );
        if (signOut) return true;
        const nav = controls.filter(control => visible(control) && control.closest('nav,[role="navigation"]'));
        return nav.some(control => labels(control).includes('messagerie')) &&
          nav.some(control => labels(control).includes('cahier de textes'));
        """#
        return await evaluate(script, arguments: [:], in: webView) as? Bool == true
    }

    @MainActor
    private static func evaluate(_ script: String, arguments: [String: Any], in webView: WKWebView) async -> Any? {
        await withCheckedContinuation { continuation in
            webView.callAsyncJavaScript(script, arguments: arguments, in: nil, in: .defaultClient) { result in
                switch result {
                case .success(let value): continuation.resume(returning: value)
                case .failure: continuation.resume(returning: nil)
                }
            }
        }
    }

    @MainActor
    static func serviceLink(in webView: WKWebView, destination: ENTDestination) async -> URL? {
        guard let label = destination.menuLabel?.lowercased(),
              let portal = webView.url, isPortal(portal) else { return nil }

        // Use the links the portal exposes in its own navigation.
        let script = #"""
        const links = Array.from(document.querySelectorAll('a[href]'));
        const normalized = value => String(value || '').trim().toLowerCase().replace(/\s+/g, ' ');
        const matching = links.find(link =>
            !/^(?:#(?!\/)|javascript:|$)/i.test(link.getAttribute('href') || '') &&
            [link.textContent, link.getAttribute('aria-label'), link.title].some(text => normalized(text) === label));
        return matching ? matching.href : null;
        """#
        guard let result = await evaluate(script, arguments: ["label": label], in: webView),
              let href = result as? String, let url = URL(string: href), isPortal(url),
           url.host?.lowercased() == portal.host?.lowercased() else { return nil }
        return url
    }

    @MainActor
    static func selectedText(in webView: WKWebView) async -> String {
        guard let url = webView.url, isPortal(url),
              let result = await evaluate(
                "return window.getSelection()?.toString().slice(0, 10000) || '';",
                arguments: [:], in: webView
              ) else { return "" }
        return (result as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
