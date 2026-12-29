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
            let pin = "4826"
            let qr = try await wire.post("JetonAppliMobile", tab: 7, data: ["code": pin])
            guard let login = qr["login"] as? String, let token = qr["jeton"] as? String else {
                throw PronoteFailure("QR de démonstration indisponible.")
            }
            let key = WireCrypto.md5(Data(pin.utf8))
            func decode(_ text: String) throws -> String {
                let bytes = try WireCrypto.aes(WireCrypto.unhex(text), key: key, iv: Data(repeating: 0, count: 16), encrypt: false)
                guard let value = String(data: bytes, encoding: .utf8) else { throw PronoteFailure("QR invalide.") }
                return value
            }
            let mobile = PronoteWire()
            let mobileURL = URL(string: "https://demo.index-education.net/pronote/mobile.eleve.html?fd=1&bydlg=A6ABB224-12DD-4E31-AD3E-8A39A1C2C335&login=true")!
            try await mobile.initialise(url: mobileURL, identifier: nil)
            try await mobile.authenticate(username: decode(login), password: decode(token),
                                          uuid: "C6D19E6A-922D-4D0A-9C42-68B5A8928E51", mobile: true, registering: true)
            guard mobile.mobilePassword != nil else { throw PronoteFailure("Jeton mobile de démonstration absent.") }
            print("Public Pronote demo protocol check passed.")
        } catch {
            print("Public Pronote demo protocol check failed: \(error.localizedDescription)")
            exit(1)
        }
    }
}
