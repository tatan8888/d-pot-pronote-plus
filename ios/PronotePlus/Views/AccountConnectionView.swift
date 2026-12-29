import SwiftUI
import PhotosUI
import Vision
import WebKit

private enum LoginMethod: String, CaseIterable, Identifiable {
    case qr = "QR Pronote", password = "Compte Pronote", ent = "ENT", server = "Serveur facultatif"
    var id: String { rawValue }
}

struct AccountConnectionView: View {
    @EnvironmentObject private var api: APIClient
    @EnvironmentObject private var appearance: AppearanceStore
    @Environment(\.dismiss) private var dismiss
    @State private var method: LoginMethod = .qr
    @State private var qr = ""
    @State private var pin = ""
    @State private var secondFactor = ""
    @State private var url = ""
    @State private var username = ""
    @State private var password = ""
    @State private var entURL = ""
    @State private var browserURL: URL?
    @State private var currentURL: URL?
    @State private var showScanner = false
    @State private var photo: PhotosPickerItem?
    @State private var message: String?
    @State private var busy = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Méthode de connexion") {
                    Picker("Connexion", selection: $method) {
                        ForEach(LoginMethod.allCases) { Text($0.rawValue).tag($0) }
                    }
                    Text("La connexion directe fonctionne sur l’iPhone sans Redmi.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                switch method {
                case .qr:
                    Section("QR de l’espace Pronote") {
                        Button { showScanner = true } label: { Label("Scanner le QR", systemImage: "qrcode.viewfinder") }
                        PhotosPicker(selection: $photo, matching: .images) {
                            Label("Importer une capture", systemImage: "photo")
                        }
                        .onChange(of: photo) { item in Task { await readPhoto(item) } }
                        TextField("Ou coller le JSON du QR", text: $qr, axis: .vertical)
                            .lineLimit(3...5).textInputAutocapitalization(.never).autocorrectionDisabled()
                        SecureField("PIN du QR à 4 chiffres", text: $pin).keyboardType(.numberPad)
                        SecureField("Code de double authentification si demandé", text: $secondFactor)
                    }
                    Button("Connecter sur cet iPhone") {
                        Task { await submit { try await api.loginDirectQR(qr, pin: pin, accountPIN: secondFactor.isEmpty ? nil : secondFactor) } }
                    }.disabled(qr.isEmpty || pin.count != 4 || busy)
                case .password:
                    Section("Accès direct Pronote") {
                        TextField("https://…/pronote/eleve.html", text: $url)
                            .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                        TextField("Identifiant Pronote", text: $username)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                        SecureField("Mot de passe Pronote", text: $password)
                        SecureField("Code de double authentification si demandé", text: $secondFactor)
                        Text("Les identifiants sont enregistrés dans le trousseau de l’iPhone.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    Button("Connecter Pronote") {
                        Task {
                            await submit {
                                try await api.loginWithPassword(url: url, username: username, password: password,
                                                                accountPIN: secondFactor.isEmpty ? nil : secondFactor)
                            }
                        }
                    }.disabled(url.isEmpty || username.isEmpty || password.isEmpty || busy)
                case .ent:
                    Section("Portail de ton établissement") {
                        Text("Ouvre ton portail officiel, connecte-toi puis accède à Pronote depuis l’ENT.")
                            .font(.footnote).foregroundStyle(.secondary)
                        TextField("Adresse HTTPS de l’ENT", text: $entURL)
                            .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                        Button("Ouvrir l’ENT") {
                            guard let u = URL(string: entURL), u.scheme == "https", u.host != nil else {
                                message = "Saisis l’adresse HTTPS de ton ENT."
                                return
                            }
                            currentURL = nil
                            browserURL = u
                        }
                    }
                    if let browserURL {
                        Section("Connexion de l’établissement") {
                            ENTBrowser(url: browserURL, currentURL: $currentURL).frame(height: 440)
                            if let currentURL { Text(currentURL.host ?? "").font(.caption) }
                            Button("Utiliser la page Pronote") {
                                guard let currentURL else { return }
                                Task { await submit { try await api.loginENT(url: currentURL.absoluteString) } }
                            }.disabled(!(currentURL?.lastPathComponent.lowercased().contains("eleve.html") ?? false) || busy)
                        }
                    }
                    Text("La compatibilité dépend du portail et de la configuration de l’établissement.")
                        .font(.footnote).foregroundStyle(.secondary)
                case .server:
                    Section("Serveur personnel facultatif") {
                        TextField("URL HTTPS ou IP Tailscale", text: $api.serverURL)
                            .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                        SecureField("Clé API du serveur", text: $api.apiToken)
                        Button("Utiliser ce serveur") {
                            api.useServer = true
                            Task {
                                await api.checkStatus()
                                message = api.isConnected ? "Serveur connecté." : (api.lastError ?? "Serveur accessible. Connecte ton compte par QR.")
                            }
                        }
                    }
                    if api.useServer {
                        Button("Connecter le QR au serveur") {
                            Task { await submit { try await api.loginWithQR(qrJSON: qr, pin: pin) } }
                        }.disabled(qr.isEmpty || pin.count != 4 || busy)
                        TextField("JSON du QR", text: $qr, axis: .vertical).autocorrectionDisabled()
                        SecureField("PIN du QR", text: $pin).keyboardType(.numberPad)
                    }
                }
                if busy { ProgressView("Connexion en cours…") }
                if let message { Section { Text(message).font(.footnote) } }
                if api.hasAccount {
                    Section {
                        Button("Déconnecter ce compte", role: .destructive) {
                            Task {
                                await api.disconnect()
                                message = "Compte déconnecté de cet iPhone."
                            }
                        }
                    }
                }
            }
            .navigationTitle("Connexion")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Fermer") { dismiss() } } }
            .tint(appearance.accent)
            .sheet(isPresented: $showScanner) {
                QRScannerSheet { code in qr = code; showScanner = false }
            }
        }
    }

    private func submit(_ action: () async throws -> Void) async {
        busy = true
        message = nil
        defer { busy = false }
        do {
            try await action()
            guard api.isConnected else { message = api.lastError ?? "Connexion non confirmée."; return }
            qr = ""; pin = ""; password = ""; secondFactor = ""
            dismiss()
        } catch { message = error.localizedDescription }
    }

    private func readPhoto(_ item: PhotosPickerItem?) async {
        do {
            guard let data = try await item?.loadTransferable(type: Data.self) else { return }
            let request = VNDetectBarcodesRequest()
            request.symbologies = [.qr]
            try VNImageRequestHandler(data: data).perform([request])
            guard let value = request.results?.compactMap(\.payloadStringValue).first else {
                message = "Aucun QR détecté dans cette image."
                return
            }
            qr = value
            message = "QR lu. Saisis son PIN."
        } catch { message = "Impossible de lire cette image." }
    }
}

private struct ENTBrowser: UIViewRepresentable {
    let url: URL
    @Binding var currentURL: URL?
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIView(context: Context) -> WKWebView {
        let view = WKWebView(frame: .zero)
        view.navigationDelegate = context.coordinator
        view.load(URLRequest(url: url))
        return view
    }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
    final class Coordinator: NSObject, WKNavigationDelegate {
        let parent: ENTBrowser
        init(_ parent: ENTBrowser) { self.parent = parent }
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            parent.currentURL = webView.url
        }
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            decisionHandler(action.request.url?.scheme == "https" ? .allow : .cancel)
        }
    }
}
