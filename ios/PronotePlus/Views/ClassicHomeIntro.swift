import SwiftUI

struct ClassicHomeIntro: View {
    @EnvironmentObject private var style: ClassicStyle
    @Environment(\.openURL) private var openURL
    @AppStorage("classic.home.memo") private var memo = ""
    @State private var draft = ""
    @State private var editing = false
    @State private var notice = true
    @State private var details = false
    @State private var search = ""
    let openENT: () -> Void

    private func searchCDI() {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        var url = URLComponents(string: "https://www.google.com/search")!
        url.queryItems = [URLQueryItem(name: "q", value: "site:e-sidoc.fr " + query)]
        if let destination = url.url { openURL(destination) }
    }

    var body: some View {
        VStack(spacing: 0) {
            if notice {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "info").font(.system(size: 18, weight: .bold))
                        Text("Certaines informations peuvent être masquées pendant les plages de déconnexion définies par ton établissement.")
                            .font(style.font(16, weight: .semibold))
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Button { notice = false } label: { Image(systemName: "xmark").font(.system(size: 18, weight: .bold)) }
                    }
                    HStack {
                        Spacer()
                        Button { details = true } label: {
                            Label("Voir plus", systemImage: "eye")
                                .font(style.font(13, weight: .medium))
                                .padding(.horizontal, 12).padding(.vertical, 5)
                                .overlay(Capsule().strokeBorder(.white.opacity(0.7), lineWidth: 1))
                        }
                    }
                }
                .padding(18).foregroundStyle(Color(hex: "#D4F1FF"))
                .frame(maxWidth: .infinity)
                .background(Color(hex: "#064C77"))
            }
            Button {
                draft = memo
                editing = true
            } label: {
                ZStack(alignment: .bottomTrailing) {
                    Color(hex: "#F4C744")
                    Image(systemName: "lightbulb")
                        .font(.system(size: 110, weight: .medium))
                        .foregroundStyle(Color(hex: "#BD9829").opacity(0.24))
                        .offset(x: 12, y: 30)
                    VStack(spacing: 10) {
                        Text("Pense-bête").font(style.font(16, weight: .semibold))
                        if !memo.isEmpty { Text(memo).font(style.font(14)).lineLimit(4) }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .padding(18)
                }
                .frame(minHeight: 132).clipped().foregroundStyle(Color(hex: "#685118"))
            }.buttonStyle(.plain)
            ClassicSection(title: "CDI Borde Basse") {
                HStack {
                    Spacer()
                    Button("Accéder au portail ↗", action: openENT)
                        .font(style.font(13, weight: .medium))
                        .padding(.horizontal, 9).padding(.vertical, 5)
                        .overlay(Capsule().strokeBorder(style.border, lineWidth: 1))
                }.padding(.horizontal, 9)
                VStack(alignment: .leading, spacing: 8) {
                    Text("Recherche sur e-sidoc").font(style.font(13))
                    HStack {
                        TextField("Tout pour lire ou travailler", text: $search)
                            .font(style.font(14)).submitLabel(.search).onSubmit(searchCDI)
                        Button(action: searchCDI) { Image(systemName: "magnifyingglass") }
                            .disabled(search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    .padding(8).overlay(RoundedRectangle(cornerRadius: style.radius).strokeBorder(style.border))
                    Text("Recherche Web sur e-sidoc").font(.caption).foregroundStyle(style.muted)
                }.padding(.horizontal, 12)
                Text("Aucun emprunt chargé").font(style.font(14)).padding(16)
            }
        }
        .alert("Droit à la déconnexion", isPresented: $details) {
            Button("Fermer", role: .cancel) {}
        } message: {
            Text("Ton établissement peut limiter l’affichage de certaines informations pendant des plages horaires définies dans Pronote.")
        }
        .sheet(isPresented: $editing) {
            NavigationStack {
                TextEditor(text: $draft).padding(16)
                    .navigationTitle("Pense-bête")
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("Annuler") { editing = false } }
                        ToolbarItem(placement: .confirmationAction) { Button("Enregistrer") { memo = draft; editing = false } }
                    }
            }
        }
    }
}
