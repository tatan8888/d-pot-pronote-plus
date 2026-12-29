import Foundation

// Uses only the publicly documented Pronote demonstration account.
@main
struct ProtocolProbe {
    @MainActor
    static func main() async {
        do {
            let wire = PronoteWire()
            let url = URL(string: "https://demo.index-education.net/pronote/eleve.html")!
            try await wire.initialise(url: url, identifier: nil)
            try await wire.authenticate(username: "demonstration", password: "pronotevs",
                                        uuid: UUID().uuidString, mobile: false, registering: false)
            guard let periods = wire.general["ListePeriodes"] as? [[String: Any]],
                  let period = periods.first else { throw PronoteFailure("Périodes de démonstration absentes.") }
            let result = try await wire.post("DernieresNotes", tab: 198, data: [
                "Periode": ["N": period["N"] ?? "", "L": period["L"] ?? ""]
            ])
            guard result["listeDevoirs"] != nil else { throw PronoteFailure("Notes de démonstration absentes.") }
            // Independent AES-CBC test vector. The public demo does not issue QR tokens.
            let key = WireCrypto.md5(Data("4826".utf8))
            let ciphertext = try WireCrypto.unhex("30879bbc0297b92d4194297440207d47")
            let plaintext = try WireCrypto.aes(ciphertext, key: key, iv: Data(repeating: 0, count: 16), encrypt: false)
            guard String(data: plaintext, encoding: .utf8) == "test-login" else {
                throw PronoteFailure("Déchiffrement QR invalide.")
            }
            print("Public Pronote demo protocol check passed.")
        } catch {
            print("Public Pronote demo protocol check failed: \(error.localizedDescription)")
            exit(1)
        }
    }
}
