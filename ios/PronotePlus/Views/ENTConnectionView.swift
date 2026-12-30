import SwiftUI
import UIKit
import WebKit

struct ENTConnectionView: View {
    let destination: ENTDestination
    var onImportHomework: ((ENTHomeworkDraft) -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @ObservedObject private var sync = ENTHomeworkSync.shared
    @AppStorage(ENTService.portalPreference) private var portal = ENTService.defaultPortal
    @StateObject private var browser = ENTBrowserController()
    @State private var activePortal: URL?
    @State private var editingPortal = false
    @State private var portalInput = ""
    @State private var showImport = false
    @State private var subject = ""
    @State private var instructions = ""
    @State private var dueDate = Calendar.current.date(byAdding: .day, value: 1, to: .now) ?? .now
    @State private var notice: String?

    var body: some View {
        NavigationStack {
            Group {
                if let activePortal {
                    portalBrowser(activePortal)
                } else {
                    portalSelection
                }
            }
            .navigationTitle(destination.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer") { dismiss() }
                }
                if activePortal != nil {
                    ToolbarItem(placement: .primaryAction) { browserActions }
                }
            }
            .sheet(isPresented: $showImport) { homeworkImport }
        }
        .task {
            if let url = ENTService.portalURL(from: portal) {
                activePortal = url
            }
        }
    }

    private var portalSelection: some View {
        Form {
            Section("Établissement") {
                if editingPortal {
                    TextField("Adresse du portail de l’établissement", text: $portalInput)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                } else {
                    LabeledContent("Portail", value: portalLabel)
                }
                Button(editingPortal ? "Rechercher un établissement" : "Changer d’établissement") {
                    if editingPortal {
                        openURL(ENTService.directoryURL)
                    } else {
                        editPortal()
                    }
                }
            }

            Section {
                Button("Se connecter à l’ENT") {
                    guard let url = ENTService.portalURL(from: editingPortal ? portalInput : portal) else {
                        notice = "Saisis une adresse du portail Mon ENT Occitanie."
                        return
                    }
                    portal = url.absoluteString
                    notice = nil
                    activePortal = url
                }
                if let notice { Text(notice).foregroundStyle(.secondary) }
            } footer: {
                Text("Sur le portail officiel, choisis « Élève ou parent » puis connecte-toi avec ÉduConnect.")
            }
        }
    }

    private var portalLabel: String {
        if portal == ENTService.defaultPortal { return "Lycée La Borde Basse" }
        return ENTService.portalURL(from: portal)?.host ?? "À choisir"
    }

    private func portalBrowser(_ portalURL: URL) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Button {
                    browser.goBack()
                } label: {
                    Image(systemName: "chevron.backward")
                }
                .disabled(!browser.canGoBack)
                .accessibilityLabel("Page précédente")

                Label(browser.host ?? portalURL.host ?? "", systemImage: "lock")
                    .font(.caption)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity)
                    .foregroundStyle(.secondary)

                Button {
                    browser.reload()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .accessibilityLabel("Actualiser la page")
            }
            .padding(.horizontal)
            .padding(.vertical, 9)

            if browser.loading { ProgressView().progressViewStyle(.linear) }

            if let error = browser.error {
                Text(error).font(.footnote).foregroundStyle(.secondary).padding(8)
            }

            ENTWebContainer(browser: browser, portal: portalURL, directlySignIn: destination == .home)
                .id(portalURL)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            if let menuLabel = destination.menuLabel {
                VStack(spacing: 6) {
                    if let notice { Text(notice).font(.footnote).foregroundStyle(.secondary) }
                    HStack {
                        Button(menuLabel) {
                            Task { await openDestination() }
                        }
                        .buttonStyle(.bordered)

                        if destination == .homework, onImportHomework != nil {
                            Button("Ajouter à Pronote+") {
                                Task {
                                    instructions = await browser.selectedText()
                                    showImport = true
                                }
                            }
                            .buttonStyle(.borderedProminent)
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(8)
                .background(.bar)
            }
            if destination != .messages {
                VStack(spacing: 4) {
                    Text(sync.status).font(.footnote).foregroundStyle(.secondary)
                    if sync.hasPage { Button("Synchroniser maintenant") { sync.refresh() } }
                }.padding(8)
            }
        }
        .task(id: portalURL) {
            guard destination != .home else { return }
            // Look for the destination after the user finishes signing in.
            for delay in [1, 2, 4, 8] + Array(repeating: 8, count: 30) {
                try? await Task.sleep(nanoseconds: UInt64(delay) * 1_000_000_000)
                guard !Task.isCancelled else { return }
                if await browser.open(destination) { return }
            }
        }
        .onChange(of: browser.completedSignIn) { _, authenticated in
            if authenticated && destination == .home { dismiss() }
        }
    }

    private var browserActions: some View {
        Menu {
            if let activePortal {
                Button("Accueil du portail", systemImage: "house") {
                    notice = nil
                    browser.loadPortal(activePortal)
                }
                Button("Ouvrir dans Safari", systemImage: "safari") {
                    openURL(activePortal)
                }
            }
            Button("Changer d’établissement", systemImage: "building.2") {
                notice = nil
                activePortal = nil
                editPortal()
            }
        } label: {
            Label("Options du portail", systemImage: "ellipsis.circle")
        }
    }

    private func editPortal() {
        portalInput = portal
        editingPortal = true
    }

    private func openDestination() async {
        guard let label = destination.menuLabel else { return }
        notice = nil
        if !(await browser.open(destination)) {
            notice = "Une fois connecté, ouvre « \(label) » depuis le menu du portail."
        }
    }

    private var homeworkImport: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Matière", text: $subject)
                    DatePicker("À faire pour le", selection: $dueDate, displayedComponents: .date)
                    TextField("Consignes", text: $instructions, axis: .vertical)
                        .lineLimit(3...10)
                    PasteButton(payloadType: String.self) { values in
                        guard let copied = values.first else { return }
                        instructions = String(copied.prefix(10_000))
                    }
                } header: {
                    Text("Devoir ENT")
                } footer: {
                    Text("Vérifie la date et les consignes avant d’ajouter ce devoir. Tu peux sélectionner ou copier le texte du cahier de textes.")
                }
            }
            .navigationTitle("Ajouter un devoir")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler") { showImport = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Ajouter") {
                        let draft = ENTHomeworkDraft(
                            subject: subject.trimmingCharacters(in: .whitespacesAndNewlines),
                            instructions: instructions.trimmingCharacters(in: .whitespacesAndNewlines),
                            dueDate: dueDate
                        )
                        onImportHomework?(draft)
                        subject = ""
                        instructions = ""
                        showImport = false
                        notice = "Devoir ajouté à Pronote+."
                    }
                    .disabled(subject.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                              instructions.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}

private struct ENTWebContainer: UIViewRepresentable {
    let browser: ENTBrowserController
    let portal: URL
    let directlySignIn: Bool

    func makeUIView(context: Context) -> UIView {
        browser.makeContainer(portal: portal, directlySignIn: directlySignIn)
    }

    func updateUIView(_ uiView: UIView, context: Context) {}
}

@MainActor
private final class ENTBrowserController: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate {
    @Published private(set) var host: String?
    @Published private(set) var loading = false
    @Published private(set) var canGoBack = false
    @Published private(set) var error: String?
    @Published private(set) var completedSignIn = false

    private weak var container: UIView?
    private var webViews: [WKWebView] = []
    private var activeWebView: WKWebView? { webViews.last }
    private var loginPortal: URL?

    func makeContainer(portal: URL, directlySignIn: Bool) -> UIView {
        let container = UIView()
        self.container = container
        loginPortal = directlySignIn ? portal : nil
        webViews.removeAll()
        let webView = WKWebView(frame: .zero)
        attach(webView, to: container)
        webView.load(URLRequest(url: directlySignIn ? ENTService.loginURL(for: portal) : portal))
        return container
    }

    private func attach(_ webView: WKWebView, to container: UIView) {
        activeWebView?.isHidden = true
        webView.uiDelegate = self
        webView.navigationDelegate = self
        webView.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(webView)
        NSLayoutConstraint.activate([
            webView.topAnchor.constraint(equalTo: container.topAnchor),
            webView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            webView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
        ])
        webViews.append(webView)
    }

    func goBack() {
        if let activeWebView, activeWebView.canGoBack {
            activeWebView.goBack()
        } else if webViews.count > 1 {
            closeTopWindow()
        }
    }

    func reload() { activeWebView?.reload() }

    func loadPortal(_ portal: URL) {
        while webViews.count > 1 { closeTopWindow() }
        activeWebView?.load(URLRequest(url: portal))
    }

    func open(_ destination: ENTDestination) async -> Bool {
        guard let webView = activeWebView,
              let link = await ENTService.serviceLink(in: webView, destination: destination),
              webView === activeWebView else { return false }
        webView.load(URLRequest(url: link))
        return true
    }

    func selectedText() async -> String {
        guard let webView = activeWebView else { return "" }
        return await ENTService.selectedText(in: webView)
    }

    private func closeTopWindow() {
        guard webViews.count > 1 else { return }
        webViews.removeLast().removeFromSuperview()
        activeWebView?.isHidden = false
        if let activeWebView { updateControls(for: activeWebView) }
    }

    private func updateControls(for webView: WKWebView) {
        guard webView === activeWebView else { return }
        host = webView.url?.host
        canGoBack = webView.canGoBack || webViews.count > 1
        loading = webView.isLoading
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.cancel)
            return
        }
        decisionHandler(ENTService.isHTTPS(url) || url.absoluteString == "about:blank" ? .allow : .cancel)
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        guard webView === activeWebView, let container,
              let url = navigationAction.request.url,
              ENTService.isHTTPS(url) || url.absoluteString == "about:blank" else { return nil }
        let popup = WKWebView(frame: .zero, configuration: configuration)
        attach(popup, to: container)
        updateControls(for: popup)
        return popup
    }

    func webViewDidClose(_ webView: WKWebView) {
        if webView === activeWebView { closeTopWindow() }
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        guard webView === activeWebView else { return }
        error = nil
        updateControls(for: webView)
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        updateControls(for: webView)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        updateControls(for: webView)
        guard webView === activeWebView else { return }
        ENTHomeworkSync.shared.observe(webView)
        guard let portal = loginPortal, let finishedURL = webView.url else { return }
        Task { @MainActor [weak self, weak webView] in
            guard let self, let webView, await ENTService.confirmsSession(in: webView, portal: portal),
                  webView === self.activeWebView, webView.url == finishedURL else { return }
            let homework = await ENTService.serviceLink(in: webView, destination: .homework)
            guard webView === self.activeWebView, webView.url == finishedURL else { return }
            ENTHomeworkSync.shared.associate(portal: portal, homework: homework)
            self.completedSignIn = true
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        navigationFailed(in: webView, error: error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        navigationFailed(in: webView, error: error)
    }

    private func navigationFailed(in webView: WKWebView, error: Error) {
        guard webView === activeWebView else { return }
        updateControls(for: webView)
        let failure = error as NSError
        if failure.domain == NSURLErrorDomain, failure.code == NSURLErrorCancelled { return }
        self.error = "La page n’a pas pu être ouverte. Réessaie ou ouvre le portail dans Safari."
    }
}
