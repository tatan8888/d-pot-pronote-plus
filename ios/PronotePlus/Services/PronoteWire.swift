import Foundation
import CryptoKit
import CommonCrypto
import zlib

struct PronoteFailure: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

enum WireCrypto {
    static func md5(_ data: Data) -> Data { Data(Insecure.MD5.hash(data: data)) }
    static func hex(_ data: Data) -> String { data.map { String(format: "%02x", $0) }.joined() }
    static func unhex(_ text: String) throws -> Data {
        guard text.count.isMultiple(of: 2), text.utf8.allSatisfy({
            (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0)
        }) else { throw PronoteFailure("Données de connexion invalides.") }
        var result = Data()
        var index = text.startIndex
        while index < text.endIndex {
            let end = text.index(index, offsetBy: 2)
            guard let byte = UInt8(text[index..<end], radix: 16) else { throw PronoteFailure("Données invalides.") }
            result.append(byte)
            index = end
        }
        return result
    }
    static func aes(_ data: Data, key: Data, iv: Data, encrypt: Bool) throws -> Data {
        guard key.count == 16, iv.count == 16 else { throw PronoteFailure("Clé de session invalide.") }
        var output = Data(count: data.count + kCCBlockSizeAES128)
        let capacity = output.count
        var moved = 0
        let status = output.withUnsafeMutableBytes { out in
            data.withUnsafeBytes { input in
                key.withUnsafeBytes { k in
                    iv.withUnsafeBytes { v in
                        CCCrypt(CCOperation(encrypt ? kCCEncrypt : kCCDecrypt),
                                CCAlgorithm(kCCAlgorithmAES), CCOptions(kCCOptionPKCS7Padding),
                                k.baseAddress, key.count, v.baseAddress, input.baseAddress, data.count,
                                out.baseAddress, capacity, &moved)
                    }
                }
            }
        }
        guard status == kCCSuccess else { throw PronoteFailure("QR ou code PIN incorrect, ou session expirée.") }
        output.count = moved
        return output
    }
    static func deflateRaw(_ data: Data) throws -> Data {
        var size = compressBound(uLong(data.count))
        var output = Data(count: Int(size))
        let status = output.withUnsafeMutableBytes { out in
            data.withUnsafeBytes { input in
                compress2(out.bindMemory(to: Bytef.self).baseAddress, &size,
                          input.bindMemory(to: Bytef.self).baseAddress, uLong(data.count), 6)
            }
        }
        guard status == Z_OK, size >= 6 else { throw PronoteFailure("Compression impossible.") }
        return output.subdata(in: 2..<(Int(size) - 4))
    }
    static func inflateRaw(_ data: Data) throws -> Data {
        var stream = z_stream()
        guard inflateInit2_(&stream, -MAX_WBITS, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else {
            throw PronoteFailure("Décompression impossible.")
        }
        defer { inflateEnd(&stream) }
        var input = [UInt8](data)
        var result = Data()
        let status = input.withUnsafeMutableBufferPointer { source -> Int32 in
            stream.next_in = source.baseAddress
            stream.avail_in = uInt(source.count)
            var code: Int32 = Z_OK
            repeat {
                var chunk = [UInt8](repeating: 0, count: 16384)
                code = chunk.withUnsafeMutableBufferPointer { buffer in
                    stream.next_out = buffer.baseAddress
                    stream.avail_out = uInt(buffer.count)
                    return inflate(&stream, Z_NO_FLUSH)
                }
                result.append(contentsOf: chunk.prefix(chunk.count - Int(stream.avail_out)))
            } while code == Z_OK && result.count < 32_000_000
            return code
        }
        guard status == Z_STREAM_END else { throw PronoteFailure("Réponse compressée invalide.") }
        return result
    }
}

@MainActor
final class PronoteWire {
    private let session: URLSession
    private var root: URL?
    private var attributes: [String: String] = [:]
    private var key = WireCrypto.md5(Data())
    private var iv = Data(repeating: 0, count: 16)
    private var number = 1
    private var encrypted = false
    private var compressed = false
    private(set) var general: [String: Any] = [:]
    private(set) var resource: [String: Any] = [:]
    private(set) var clientIdentifier: String?
    private(set) var mobilePassword: String?

    init(cookies: [HTTPCookie] = []) {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 25
        config.timeoutIntervalForResource = 45
        config.httpCookieStorage = HTTPCookieStorage.shared
        for cookie in cookies { config.httpCookieStorage?.setCookie(cookie) }
        session = URLSession(configuration: config)
    }

    private func request(_ url: URL, body: [String: Any]? = nil) async throws -> Data {
        guard url.scheme?.lowercased() == "https" else { throw PronoteFailure("Pronote doit utiliser HTTPS.") }
        var request = URLRequest(url: url)
        request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 26_1 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.1 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")
        if let body {
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
              http.url?.scheme == "https" else {
            throw PronoteFailure("Le serveur Pronote ne répond pas correctement.")
        }
        return data
    }

    func initialise(url: URL, identifier: String?) async throws {
        let html = String(decoding: try await request(url), as: UTF8.self)
        let pattern = #"Start\s*\(\s*\{([^}]*)\}\s*\)"#
        let regex = try NSRegularExpression(pattern: pattern)
        let ns = html as NSString
        guard let match = regex.firstMatch(in: html, range: NSRange(location: 0, length: ns.length)) else {
            throw PronoteFailure("Adresse Pronote invalide. Utilise le lien direct de l’espace élève.")
        }
        let fields = ns.substring(with: match.range(at: 1))
        for field in fields.split(separator: ",") {
            let pair = field.split(separator: ":", maxSplits: 1).map {
                $0.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "'\"")))
            }
            if pair.count == 2 { attributes[pair[0]] = pair[1] }
        }
        guard attributes["a"] != nil, attributes["h"] != nil else {
            throw PronoteFailure("La page reçue n’est pas une page Pronote compatible.")
        }
        guard attributes["http"] != "true" else {
            throw PronoteFailure("Cette installation Pronote exige un transport non pris en charge.")
        }
        var rootComponents = URLComponents(url: url.deletingLastPathComponent(), resolvingAgainstBaseURL: false)
        rootComponents?.query = nil
        rootComponents?.fragment = nil
        root = rootComponents?.url
        encrypted = ["true", "1"].contains(attributes["CrA"]?.lowercased() ?? "")
        compressed = ["true", "1"].contains(attributes["CoA"]?.lowercased() ?? "")
        let random = Data((0..<16).map { _ in UInt8.random(in: .min ... .max) })
        let result = try await post("FonctionParametres", data: [
            "Uuid": random.base64EncodedString(), "identifiantNav": identifier as Any? ?? NSNull()
        ], nextIV: WireCrypto.md5(random))
        general = result["General"] as? [String: Any] ?? [:]
        clientIdentifier = result["identifiantNav"] as? String ?? identifier
    }

    func post(_ name: String, tab: Int? = nil, data: [String: Any]? = nil, nextIV: Data? = nil) async throws -> [String: Any] {
        guard let root, let a = attributes["a"], let h = attributes["h"], let sessionNumber = Int(h) else {
            throw PronoteFailure("Session Pronote indisponible.")
        }
        var payload: [String: Any] = [:]
        if let tab { payload["Signature"] = ["onglet": tab] }
        if let data { payload["data"] = data }
        let json = try JSONSerialization.data(withJSONObject: payload)
        var encoded: Any = payload
        if compressed {
            let ascii = Data(WireCrypto.hex(json).utf8)
            let raw = try WireCrypto.deflateRaw(ascii)
            encoded = WireCrypto.hex(encrypted ? try WireCrypto.aes(raw, key: key, iv: iv, encrypt: true) : raw).uppercased()
        } else if encrypted {
            encoded = WireCrypto.hex(try WireCrypto.aes(json, key: key, iv: iv, encrypt: true)).uppercased()
        }
        let order = WireCrypto.hex(try WireCrypto.aes(Data(String(number).utf8), key: key, iv: iv, encrypt: true))
        let url = root.appendingPathComponent("appelfonction").appendingPathComponent(a)
            .appendingPathComponent(h).appendingPathComponent(order)
        let responseData = try await request(url, body: ["session": sessionNumber, "no": order, "id": name, "dataSec": encoded])
        guard let response = try JSONSerialization.jsonObject(with: responseData) as? [String: Any] else {
            throw PronoteFailure("Réponse Pronote invalide.")
        }
        number += 2
        if response["Erreur"] != nil { throw PronoteFailure("Pronote a refusé la requête. Reconnecte ton compte si nécessaire.") }
        if let nextIV { iv = nextIV }
        var decoded = response["dataSec"]
        if encrypted || compressed {
            guard let text = decoded as? String else { throw PronoteFailure("Réponse Pronote inattendue.") }
            var bytes = try WireCrypto.unhex(text)
            if encrypted { bytes = try WireCrypto.aes(bytes, key: key, iv: iv, encrypt: false) }
            if compressed { bytes = try WireCrypto.inflateRaw(bytes) }
            decoded = try JSONSerialization.jsonObject(with: bytes)
        }
        guard let result = decoded as? [String: Any], let content = result["data"] as? [String: Any] else {
            throw PronoteFailure("Réponse Pronote incomplète.")
        }
        return content
    }

    func profilePhoto() async throws -> Data? {
        guard resource["avecPhoto"] as? Bool == true, let root, let sessionID = attributes["h"],
              let id = resource["N"] as? String else { return nil }
        let payload = try JSONSerialization.data(withJSONObject: ["N": id, "Actif": true])
        let padding = 16 - payload.count % 16
        let padded = payload + Data(repeating: UInt8(padding), count: padding)
        let encrypted = try WireCrypto.aes(padded, key: key, iv: iv, encrypt: true)
        var url = URLComponents(url: root.appendingPathComponent("FichiersExternes")
            .appendingPathComponent(WireCrypto.hex(encrypted)).appendingPathComponent("photo.jpg"), resolvingAgainstBaseURL: false)!
        url.queryItems = [URLQueryItem(name: "Session", value: sessionID)]
        guard let address = url.url else { return nil }
        return try await request(address)
    }

    func authenticate(username inputUser: String, password inputPassword: String, uuid: String,
                      mobile: Bool, registering: Bool, ent: Bool = false, accountPIN: String? = nil) async throws {
        guard let space = attributes["a"].flatMap(Int.init) else { throw PronoteFailure("Espace Pronote inconnu.") }
        let username = ent ? (attributes["e"] ?? "") : inputUser
        let password = ent ? (attributes["f"] ?? "") : inputPassword
        guard !username.isEmpty, !password.isEmpty else { throw PronoteFailure("Session ENT expirée. Reconnecte-toi sur ton ENT.") }
        let id = try await post("Identification", data: [
            "genreConnexion": 0, "genreEspace": space, "identifiant": username,
            "pourENT": ent, "enConnexionAuto": false, "demandeConnexionAuto": false,
            "demandeConnexionAppliMobile": registering, "demandeConnexionAppliMobileJeton": registering,
            "enConnexionAppliMobile": mobile && !registering, "uuidAppliMobile": mobile ? uuid : "",
            "loginTokenSAV": ""
        ])
        guard let challenge = id["challenge"] as? String else { throw PronoteFailure("Identification refusée.") }
        let user = id["modeCompLog"] as? Bool == true ? username.lowercased() : username
        let pass = id["modeCompMdp"] as? Bool == true ? password.lowercased() : password
        let hashInput = ent ? password : ((id["alea"] as? String ?? "") + pass)
        let hash = SHA256.hash(data: Data(hashInput.utf8))
            .map { String(format: "%02X", $0) }.joined()
        let authKey = WireCrypto.md5(Data((ent ? hash : user + hash).utf8))
        let encryptedChallenge = WireCrypto.hex(try WireCrypto.aes(Data(challenge.utf8), key: authKey, iv: iv, encrypt: true))
        let auth = try await post("Authentification", data: ["connexion": 0, "challenge": encryptedChallenge, "espace": space])
        guard let cipher = auth["cle"] as? String else { throw PronoteFailure("Identifiants ou QR refusés.") }
        let decrypted = try WireCrypto.aes(WireCrypto.unhex(cipher), key: authKey, iv: iv, encrypt: false)
        let numbers = String(decoding: decrypted, as: UTF8.self).split(separator: ",").compactMap { UInt8($0) }
        guard !numbers.isEmpty else { throw PronoteFailure("Clé de session invalide.") }
        key = WireCrypto.md5(Data(numbers))
        mobilePassword = auth["jetonConnexionAppliMobile"] as? String
        if let actionsJSON = (auth["actionsDoubleAuth"] as? [String: Any])?["V"] as? String,
           let actions = try? JSONSerialization.jsonObject(with: Data(actionsJSON.utf8)) as? [Int] {
            var encryptedPIN: String?
            if actions.contains(3) {
                guard let accountPIN, !accountPIN.isEmpty else {
                    throw PronoteFailure("Ce compte exige son code de double authentification.")
                }
                encryptedPIN = WireCrypto.hex(try WireCrypto.aes(Data(accountPIN.utf8), key: key, iv: iv, encrypt: true))
                let check = try await post("SecurisationCompteDoubleAuth", data: ["action": 0, "codePin": encryptedPIN!])
                guard check["result"] as? Bool == true else { throw PronoteFailure("Code de double authentification incorrect.") }
            }
            if actions.contains(3) || actions.contains(5) {
                var registration: [String: Any] = ["action": 3, "avecIdentification": true, "strIdentification": "Pronote+"]
                if let encryptedPIN { registration["codePin"] = encryptedPIN }
                _ = try await post("SecurisationCompteDoubleAuth", data: registration)
            }
        }
        let params = try await post("ParametresUtilisateur")
        resource = params["ressource"] as? [String: Any] ?? [:]
        guard !resource.isEmpty else { throw PronoteFailure("Profil Pronote indisponible.") }
    }
}
