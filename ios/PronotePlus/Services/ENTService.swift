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

    @MainActor
    static func serviceLink(in webView: WKWebView, destination: ENTDestination) async -> URL? {
        guard let label = destination.menuLabel?.lowercased(),
              let portal = webView.url, isPortal(portal) else { return nil }

        // Use the links the portal exposes in its own navigation.
        let script = #"""
        const links = Array.from(document.querySelectorAll('nav a[href], [role="navigation"] a[href], header a[href], aside a[href]'));
        const normalized = value => String(value || '').trim().toLowerCase().replace(/\s+/g, ' ');
        const matching = links.find(link => [link.textContent, link.getAttribute('aria-label'), link.title]
            .some(text => normalized(text) === label));
        return matching ? matching.href : null;
        """#
        guard let result = try? await webView.callAsyncJavaScript(
            script, arguments: ["label": label], in: nil, in: .defaultClient
        ), let href = result as? String, let url = URL(string: href), isPortal(url),
           url.host?.lowercased() == portal.host?.lowercased() else { return nil }
        return url
    }

    @MainActor
    static func selectedText(in webView: WKWebView) async -> String {
        guard let url = webView.url, isPortal(url),
              let result = try? await webView.callAsyncJavaScript(
                "return window.getSelection()?.toString().slice(0, 10000) || '';",
                arguments: [:], in: nil, in: .defaultClient
              ) else { return "" }
        return (result as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
