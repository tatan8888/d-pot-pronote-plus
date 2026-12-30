import Foundation
import Security
import CryptoKit
import WebKit

private struct LocalCredential: Codable {
    var url: String
    var username: String
    var password: String
    var uuid: String
    var identifier: String?
    var mobile: Bool
    var ent: Bool = false
}

private enum CredentialVault {
    static let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "PronotePlus.Native",
        kSecAttrAccount as String: "account"
    ]
    static func read() -> LocalCredential? {
        var q = query
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var value: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &value) == errSecSuccess, let data = value as? Data else { return nil }
        return try? JSONDecoder().decode(LocalCredential.self, from: data)
    }
    static func save(_ credential: LocalCredential) throws {
        let data = try JSONEncoder().encode(credential)
        let update = [kSecValueData as String: data]
        var status = SecItemUpdate(query as CFDictionary, update as CFDictionary)
        if status == errSecItemNotFound {
            var item = query
            item.merge(update) { _, b in b }
            item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            status = SecItemAdd(item as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw PronoteFailure("Impossible d’enregistrer la session dans le trousseau.") }
    }
    static func delete() { SecItemDelete(query as CFDictionary) }
}

@MainActor
final class NativePronote {
    static let shared = NativePronote()
    private let authBlockedKey = "native.authenticationBlocked"
    private var networkRetryAfter = Date.distantPast
    private var authenticationBlocked: Bool { UserDefaults.standard.bool(forKey: authBlockedKey) }
    private func blockAutomaticAuthentication() {
        UserDefaults.standard.set(true, forKey: authBlockedKey)
        wire = nil
        invalidate()
    }
    private var wire: PronoteWire?
    private var locked = false
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private var gradeCache: [String: Any]?
    private var gradeCachePeriod = ""
    private var lessonCache: [[String: Any]]?
    private var lessonCacheStart = Date.distantPast
    private var lessonCacheEnd = Date.distantPast
    private var lessonCacheDate = Date.distantPast
    private var photoCache: String?
    private var cacheDate = Date.distantPast
    var hasAccount: Bool { CredentialVault.read() != nil }
    var cacheIdentifier: String? { CredentialVault.read().map { ClassicDiskCache.digest($0.uuid) } }

    private func acquire() async {
        if !locked { locked = true; return }
        await withCheckedContinuation { waiters.append($0) }
    }
    private func release() {
        if waiters.isEmpty { locked = false } else { waiters.removeFirst().resume() }
    }

    private func validatedURL(_ text: String, mobile: Bool) throws -> URL {
        guard var c = URLComponents(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
              c.scheme?.lowercased() == "https", c.host != nil, c.user == nil, c.password == nil else {
            throw PronoteFailure("Saisis une adresse Pronote HTTPS valide.")
        }
        var path = c.path
        if path.isEmpty || path.hasSuffix("/") { path += "eleve.html" }
        var parts = path.split(separator: "/").map(String.init)
        guard let last = parts.last, last.lowercased().hasSuffix(".html") else {
            throw PronoteFailure("Utilise le lien direct de l’espace élève Pronote.")
        }
        if mobile && !last.hasPrefix("mobile.") { parts[parts.count - 1] = "mobile." + last }
        if !mobile && last.hasPrefix("mobile.") { parts[parts.count - 1] = String(last.dropFirst(7)) }
        c.path = "/" + parts.joined(separator: "/")
        c.fragment = nil
        c.queryItems = mobile ? [
            URLQueryItem(name: "fd", value: "1"),
            URLQueryItem(name: "bydlg", value: "A6ABB224-12DD-4E31-AD3E-8A39A1C2C335"),
            URLQueryItem(name: "login", value: "true")
        ] : nil
        guard let url = c.url else { throw PronoteFailure("Adresse Pronote invalide.") }
        return url
    }

    func connectQR(_ json: String, pin: String, accountPIN: String? = nil) async throws {
        await acquire()
        defer { release() }
        guard pin.count == 4, let data = json.data(using: .utf8),
              let qr = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rawURL = qr["url"] as? String, let login = qr["login"] as? String,
              let token = qr["jeton"] as? String else {
            throw PronoteFailure("QR incomplet. Utilise un nouveau QR Pronote et son PIN à quatre chiffres.")
        }
        let key = WireCrypto.md5(Data(pin.utf8))
        func decrypt(_ value: String) throws -> String {
            let bytes = try WireCrypto.aes(WireCrypto.unhex(value), key: key, iv: Data(repeating: 0, count: 16), encrypt: false)
            guard let text = String(data: bytes, encoding: .utf8) else { throw PronoteFailure("PIN incorrect.") }
            return text
        }
        let credential = LocalCredential(url: rawURL, username: try decrypt(login), password: try decrypt(token),
                                         uuid: UUID().uuidString, identifier: nil, mobile: true)
        try await establish(credential, registering: true, accountPIN: accountPIN)
    }

    func connectPassword(url: String, username: String, password: String, accountPIN: String? = nil) async throws {
        await acquire()
        defer { release() }
        guard !username.isEmpty, !password.isEmpty else { throw PronoteFailure("Identifiant et mot de passe requis.") }
        let credential = LocalCredential(url: url, username: username, password: password,
                                         uuid: UUID().uuidString, identifier: nil, mobile: false)
        try await establish(credential, registering: false, accountPIN: accountPIN)
    }

    private func webCookies() async -> [HTTPCookie] {
        await withCheckedContinuation { continuation in
            WKWebsiteDataStore.default().httpCookieStore.getAllCookies { continuation.resume(returning: $0) }
        }
    }

    private func entURL(_ raw: String) throws -> URL {
        let base = try validatedURL(raw, mobile: false)
        var c = URLComponents(url: base, resolvingAgainstBaseURL: false)!
        c.queryItems = [URLQueryItem(name: "login", value: "true")]
        guard let url = c.url else { throw PronoteFailure("Lien ENT invalide.") }
        return url
    }

    func connectENT(url: String) async throws {
        await acquire()
        defer { release() }
        let credential = LocalCredential(url: url, username: "", password: "", uuid: UUID().uuidString,
                                         identifier: nil, mobile: false, ent: true)
        try await establish(credential, registering: false)
    }

    private func establish(_ input: LocalCredential, registering: Bool, accountPIN: String? = nil) async throws {
        do {
            try await establishAttempt(input, registering: registering, accountPIN: accountPIN)
            UserDefaults.standard.removeObject(forKey: authBlockedKey)
        } catch {
            blockAutomaticAuthentication()
            throw error
        }
    }

    private func establishAttempt(_ input: LocalCredential, registering: Bool, accountPIN: String? = nil) async throws {
        let url = try input.ent ? entURL(input.url) : validatedURL(input.url, mobile: input.mobile)
        let cookies = input.ent ? await webCookies() : []
        let candidate = PronoteWire(cookies: cookies)
        try await candidate.initialise(url: url, identifier: input.identifier)
        try await candidate.authenticate(username: input.username, password: input.password, uuid: input.uuid,
                                         mobile: input.mobile, registering: registering, ent: input.ent, accountPIN: accountPIN)
        var saved = input
        saved.identifier = candidate.clientIdentifier
        if registering {
            guard let token = candidate.mobilePassword else { throw PronoteFailure("Pronote n’a pas fourni de jeton mobile.") }
            saved.password = token
        }
        try CredentialVault.save(saved)
        wire = candidate
        invalidate()
    }

    private func ensureSession() async throws -> PronoteWire {
        if let wire { return wire }
        guard !authenticationBlocked else {
            throw PronoteFailure("Reconnexion automatique suspendue. Vérifie ton accès sur Pronote, puis reconnecte le compte dans les réglages.")
        }
        guard let saved = CredentialVault.read() else { throw PronoteFailure("Connecte ton compte Pronote.") }
        guard Date.now >= networkRetryAfter else { throw URLError(.notConnectedToInternet) }
        do {
            return try await resumeSession(saved)
        } catch let error as URLError {
            networkRetryAfter = Date(timeIntervalSinceNow: 60)
            throw error
        } catch {
            blockAutomaticAuthentication()
            throw error
        }
    }

    private func resumeSession(_ saved: LocalCredential) async throws -> PronoteWire {
        let cookies = saved.ent ? await webCookies() : []
        let candidate = PronoteWire(cookies: cookies)
        let url = try saved.ent ? entURL(saved.url) : validatedURL(saved.url, mobile: saved.mobile)
        try await candidate.initialise(url: url, identifier: saved.identifier)
        try await candidate.authenticate(username: saved.username, password: saved.password, uuid: saved.uuid,
                                         mobile: saved.mobile, registering: false, ent: saved.ent)
        var updated = saved
        updated.identifier = candidate.clientIdentifier
        if saved.mobile, let token = candidate.mobilePassword { updated.password = token }
        try CredentialVault.save(updated)
        wire = candidate
        return candidate
    }

    func disconnect() {
        CredentialVault.delete()
        wire = nil
        invalidate()
        for key in ["native.snapshots", "native.alerts", "native.alertSequence", "native.lessonDetails", "native.seenInformation",
                    "native.horizon", "native.notificationCursor"] {
            UserDefaults.standard.removeObject(forKey: key)
        }
        SharedSchedule.clear()
    }
    private func invalidate() {
        gradeCache = nil
        lessonCache = nil
        lessonCacheDate = .distantPast
        photoCache = nil
        cacheDate = .distantPast
    }

    private func object(_ value: Any?) -> [String: Any] { value as? [String: Any] ?? [:] }
    private func value(_ input: Any?) -> Any? { (input as? [String: Any])?["V"] ?? input }
    private func text(_ input: Any?) -> String {
        if let s = value(input) as? String { return s }
        if let n = value(input) as? NSNumber { return n.stringValue }
        return ""
    }
    private func list(_ input: Any?) -> [[String: Any]] { value(input) as? [[String: Any]] ?? [] }
    private func date(_ string: String) -> Date? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        for format in ["dd/MM/yyyy HH:mm:ss", "dd/MM/yyyy", "dd/MM/yy HH'h'mm", "dd/MM/yy"] {
            f.dateFormat = format
            if let d = f.date(from: string) { return d }
        }
        return nil
    }
    private func iso(_ d: Date?, dayOnly: Bool = false) -> String {
        guard let d else { return "" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = dayOnly ? "yyyy-MM-dd" : "yyyy-MM-dd'T'HH:mm:ss"
        return f.string(from: d)
    }
    private func number(_ string: String) -> Double? { Double(string.replacingOccurrences(of: ",", with: ".")) }
    private func gradeText(_ input: Any?) -> String {
        let s = text(input)
        guard s.hasPrefix("|") else { return s }
        let labels = ["Absent", "Dispensé", "Non noté", "Inapte", "Non rendu", "Absent zéro", "Non rendu zéro", "Félicitations"]
        if let n = s.dropFirst().first?.wholeNumberValue, (1...labels.count).contains(n) { return labels[n - 1] }
        return s
    }
    private func preferredPeriod(_ periods: [[String: Any]]) -> String {
        let now = Date()
        let dated = periods.compactMap { p -> (String, Date, Date)? in
            guard let start = date(text(p["dateDebut"])), let end = date(text(p["dateFin"])) else { return nil }
            return (text(p["N"]), start, end.addingTimeInterval(86400))
        }
        let active = dated.filter { $0.1 <= now && now < $0.2 }
            .sorted { $0.2.timeIntervalSince($0.1) < $1.2.timeIntervalSince($1.1) }
        if let first = active.first { return first.0 }
        return dated.filter { $0.1 <= now }.sorted { $0.1 > $1.1 }.first?.0
            ?? periods.first.map { text($0["N"]) } ?? ""
    }

    private func grades(_ w: PronoteWire, requested: String? = nil) async throws -> [String: Any] {
        let periods = list(w.general["ListePeriodes"])
        let preferred = preferredPeriod(periods)
        let selected = requested.flatMap { id in periods.contains { text($0["N"]) == id } ? id : nil } ?? preferred
        if let gradeCache, gradeCachePeriod == selected, Date().timeIntervalSince(cacheDate) < 300 { return gradeCache }
        var output: [[String: Any]] = []
        for p in periods {
            let id = text(p["N"]), name = text(p["L"])
            guard id == selected else {
                output.append(["id": id, "name": name, "grades": [], "averages": [],
                               "overall_average": "", "class_overall_average": ""])
                continue
            }
            let result = try await w.post("DernieresNotes", tab: 198, data: ["Periode": ["N": id, "L": name]])
            let rawGrades = list(result["listeDevoirs"]).map { g -> [String: Any] in
                let grade = gradeText(g["note"])
                let out = gradeText(g["bareme"])
                var row: [String: Any] = [
                    "id": text(g["N"]), "subject": text(object(value(g["service"]))["L"]),
                    "title": text(g["Devoir"]),
                    "grade": grade, "out_of": out, "out_of_num": number(out) ?? 20,
                    "coefficient": number(text(g["coefficient"])) ?? 1,
                    "average": gradeText(g["moyenne"]), "comment": text(g["commentaire"]),
                    "date": iso(date(text(g["date"])), dayOnly: true)
                ]
                if let n = number(grade) { row["grade_num"] = n }
                let maximum = gradeText(g["noteMax"]), minimum = gradeText(g["noteMin"])
                if !maximum.isEmpty { row["classMax"] = maximum }
                if !minimum.isEmpty { row["classMin"] = minimum }
                return row
            }
            let averages = list(result["listeServices"]).map { a -> [String: Any] in
                var row: [String: Any] = ["subject": text(a["L"]), "student": gradeText(a["moyEleve"]),
                                          "class_average": gradeText(a["moyClasse"])]
                let appreciation = text(a["appreciation"])
                if !appreciation.isEmpty { row["appreciation"] = appreciation }
                if let n = number(gradeText(a["moyEleve"])) { row["student_num"] = n }
                return row
            }
            output.append(["id": id, "name": name, "grades": rawGrades, "averages": averages,
                           "overall_average": gradeText(result["moyGenerale"]),
                           "class_overall_average": gradeText(result["moyGeneraleClasse"])])
        }
        let result: [String: Any] = ["current_period": periods.first { text($0["N"]) == preferred }.map { text($0["L"]) } ?? "",
                                     "periods": output]
        gradeCache = result
        gradeCachePeriod = selected
        cacheDate = .now
        return result
    }
    private func week(_ d: Date, _ w: PronoteWire) throws -> Int {
        guard let first = date(text(w.general["PremierLundi"])) else { throw PronoteFailure("Calendrier scolaire indisponible.") }
        let cal = Calendar.current
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: first), to: cal.startOfDay(for: d)).day ?? 0
        return 1 + Int(floor(Double(days) / 7))
    }
    private func selectedPeriod(_ w: PronoteWire, path: String) throws -> [String: Any] {
        let periods = list(w.general["ListePeriodes"])
        let requested = URLComponents(string: "https://local" + path)?.queryItems?.first { $0.name == "period" }?.value
        let id = requested ?? preferredPeriod(periods)
        guard let period = periods.first(where: { text($0["N"]) == id }) else {
            throw PronoteFailure("Période indisponible.")
        }
        return period
    }

    private func report(_ w: PronoteWire, path: String) async throws -> [String: Any] {
        let p = try selectedPeriod(w, path: path)
        let result = try await w.post("PageBulletins", tab: 13, data: [
            "periode": ["G": 2, "N": text(p["N"]), "L": text(p["L"])]
        ])
        let subjects = list(result["ListeServices"]).map { s -> [String: Any] in
            ["id": text(s["N"]), "name": text(s["L"]),
             "teachers": list(s["ListeProfesseurs"]).map { text($0["L"]) },
             "comments": list(s["ListeAppreciations"]).map { text($0["L"]) },
             "average": gradeText(s["MoyenneEleve"]), "classAverage": gradeText(s["MoyenneClasse"])]
        }
        let overall = list(object(value(result["ObjetListeAppreciations"]))["ListeAppreciations"])
            .map { text($0["L"]) }
        return ["available": result["Message"] == nil && result["ListeServices"] != nil,
                "subjects": subjects, "comments": overall]
    }

    private func carnet(_ w: PronoteWire, path: String) async throws -> [String: Any] {
        let p = try selectedPeriod(w, path: path)
        guard let start = date(text(p["dateDebut"])), let end = date(text(p["dateFin"])) else {
            throw PronoteFailure("Dates de période indisponibles.")
        }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "dd/MM/yyyy HH:mm:ss"
        let result = try await w.post("PagePresence", tab: 19, data: [
            "periode": ["G": 2, "N": text(p["N"]), "L": text(p["L"])],
            "DateDebut": ["_T": 7, "V": f.string(from: start)],
            "DateFin": ["_T": 7, "V": f.string(from: end.addingTimeInterval(86399))]
        ])
        let events = list(result["listeAbsences"]).compactMap { e -> [String: Any]? in
            let g = e["G"] as? Int ?? 0
            guard [13, 14].contains(g) else { return nil }
            let start = date(text(e[g == 13 ? "dateDebut" : "date"]))
            let end = date(text(e["dateFin"]))
            return ["id": text(e["N"]), "kind": g == 13 ? "Absences aux cours" : "Retards",
                    "start": iso(start), "end": iso(end),
                    "reasons": list(e["listeMotifs"]).map { text($0["L"]) },
                    "justified": e["justifie"] as? Bool ?? false,
                    "hours": g == 13 ? text(e["NbrHeures"]) : "\(text(e["duree"])) min"]
        }
        return ["events": events]
    }
    private func lessons(_ w: PronoteWire, days: Int, from: Date = .now) async throws -> [[String: Any]] {
        let today = Calendar.current.startOfDay(for: from)
        let end = Calendar.current.date(byAdding: .day, value: max(1, min(days, 21)), to: today) ?? today
        if let lessonCache, Date().timeIntervalSince(lessonCacheDate) < 180,
           today >= lessonCacheStart, end <= lessonCacheEnd {
            let lower = iso(today), upper = iso(end)
            return lessonCache.filter {
                let start = text($0["start"])
                return start >= lower && start <= upper
            }
        }
        let first = try week(today, w), last = try week(end, w)
        var rows: [[String: Any]] = []
        for n in first...max(first, last) {
            let result = try await w.post("PageEmploiDuTemps", tab: 16, data: [
                "ressource": w.resource, "Ressource": w.resource, "avecAbsencesEleve": false,
                "avecConseilDeClasse": true, "estEDTPermanence": false, "avecAbsencesRessource": true,
                "avecDisponibilites": true, "avecInfosPrefsGrille": true, "NumeroSemaine": n, "numeroSemaine": n
            ])
            for l in list(result["ListeCours"]) {
                guard let start = date(text(l["DateDuCours"])), start >= today && start <= end else { continue }
                let finish = date(text(l["DateDuCoursFin"])) ?? start.addingTimeInterval(3600)
                let details = list(l["ListeContenus"])
                let subject = details.first { ($0["G"] as? Int) == 16 }
                let teachers = details.filter { ($0["G"] as? Int) == 3 }.map { text($0["L"]) }
                let rooms = details.filter { ($0["G"] as? Int) == 17 }.map { text($0["L"]) }
                let groups = details.filter { ($0["G"] as? Int) == 2 }.map { text($0["L"]) }
                var row: [String: Any] = ["id": text(l["N"]), "subject": subject.map { text($0["L"]) } ?? "Cours",
                             "teacher": teachers.joined(separator: ", "), "room": rooms.joined(separator: ", "),
                             "start": iso(start), "end": iso(finish), "cancelled": l["estAnnule"] as? Bool ?? false,
                             "status": text(l["Statut"])]
                if !groups.isEmpty { row["group"] = groups.joined(separator: ", ") }
                let color = text(l["CouleurFond"])
                if !color.isEmpty { row["color"] = color }
                rows.append(row)
            }
        }
        rows.sort { ($0["start"] as? String ?? "") < ($1["start"] as? String ?? "") }
        lessonCache = rows
        lessonCacheStart = today
        lessonCacheEnd = end
        lessonCacheDate = .now
        return rows
    }
    private func homework(_ w: PronoteWire) async throws -> [[String: Any]] {
        let today = Date()
        let end = Calendar.current.date(byAdding: .day, value: 14, to: today) ?? today
        let result = try await w.post("PageCahierDeTexte", tab: 88, data: [
            "domaine": ["_T": 8, "V": "[\(try week(today, w))..\(try week(end, w))]"]
        ])
        return list(result["ListeTravauxAFaire"]).compactMap { h -> [String: Any]? in
            guard let d = date(text(h["PourLe"])), d >= Calendar.current.startOfDay(for: today) else { return nil }
            let description = Self.homeworkText(text(h["descriptif"]))
            return ["id": text(h["N"]), "subject": text(object(value(h["Matiere"]))["L"]),
                    "description": description, "date": iso(d, dayOnly: true), "done": h["TAFFait"] as? Bool ?? false]
        }
    }

    // Keep paragraph and list boundaries in the text displayed in the homework view.
    private static func homeworkText(_ html: String) -> String {
        var result = html
            .replacingOccurrences(of: "(?i)<br\\s*/?>|</(?:p|div|li|tr|h[1-6])\\s*>", with: "\n", options: .regularExpression)
            .replacingOccurrences(of: "(?i)<li(?:\\s[^>]*)?>", with: "• ", options: .regularExpression)
            .replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        let entities = ["&nbsp;": " ", "&amp;": "&", "&lt;": "<", "&gt;": ">", "&quot;": "\"", "&#39;": "'", "&apos;": "'"]
        for (entity, value) in entities { result = result.replacingOccurrences(of: entity, with: value) }
        if let regex = try? NSRegularExpression(pattern: "&#(x[0-9a-fA-F]+|[0-9]+);") {
            let source = result as NSString
            let mutable = NSMutableString(string: result)
            for match in regex.matches(in: result, range: NSRange(location: 0, length: source.length)).reversed() {
                let code = source.substring(with: match.range(at: 1))
                let number = code.hasPrefix("x") ? UInt32(code.dropFirst(), radix: 16) : UInt32(code)
                if let number, let scalar = UnicodeScalar(number) {
                    mutable.replaceCharacters(in: match.range, with: String(scalar))
                }
            }
            result = mutable as String
        }
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func information(_ w: PronoteWire) async throws -> [String: Any] {
        let result = try await w.post("PageActualites", tab: 8, data: [
            "modesAffActus": ["_T": 26, "V": "[0..3]"]
        ])
        let items = list(result["listeModesAff"]).flatMap { list($0["listeActualites"]) }.map { item -> [String: Any] in
            ["id": text(item["N"]), "title": text(item["L"]), "author": text(item["auteur"]),
             "date": iso(date(text(item["dateCreation"]))),
             "category": text(object(value(item["nature"]))["L"]), "read": item["lue"] as? Bool ?? false]
        }
        return ["items": items]
    }

    private func informationDetail(_ w: PronoteWire, path: String) async throws -> [String: Any] {
        let id = URLComponents(string: "https://local" + path)?.queryItems?.first { $0.name == "id" }?.value ?? ""
        guard !id.isEmpty else { throw PronoteFailure("Information introuvable.") }
        let result = try await w.post("PageActualites", tab: 8, data: [
            "actualite": ["N": id, "genrePublic": 4, "public": ["N": text(w.resource["N"]), "G": 4]],
            "genreRequeteActualite": 1, "modeAffActu": 0
        ])
        let detail = object(value(result["detailsActualite"]))
        return ["paragraphs": list(detail["listeQuestions"]).map {
            text($0["texte"]).replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        }.filter { !$0.isEmpty }]
    }

    private func meals(_ w: PronoteWire) async throws -> [String: Any] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: .now)
        let weekday = cal.component(.weekday, from: today)
        let monday = cal.date(byAdding: .day, value: -((weekday + 5) % 7), to: today) ?? today
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "dd/MM/yyyy"
        let result = try await w.post("PageMenus", tab: 10, data: [
            "date": ["_T": 7, "V": f.string(from: monday) + " 0:0:0"]
        ])
        var meals: [[String: Any]] = []
        for day in list(result["ListeJours"]) {
            let dateString = iso(date(text(day["Date"])), dayOnly: true)
            for meal in list(day["ListeRepas"]) {
                let dishes = list(meal["ListePlats"]).flatMap { list($0["ListeAliments"]) }.map { text($0["L"]) }
                meals.append(["id": dateString + ":" + text(meal["N"]), "date": dateString,
                              "name": text(meal["L"]).isEmpty ? "Repas" : text(meal["L"]), "dishes": dishes])
            }
        }
        return ["meals": meals]
    }

    private func syncAlerts(grades: [String: Any], lessons: [[String: Any]],
                            homework: [[String: Any]]?, information: [[String: Any]]?) {
        let defaults = UserDefaults.standard
        var snapshot: [String: String] = [:]
        var descriptions: [String: (String, String, String)] = [:]
        var occurrences: [String: Int] = [:]
        var lessonDetails: [String: [String: String]] = [:]
        func stable(_ fields: [String]) -> String {
            let digest = SHA256.hash(data: Data(fields.joined(separator: "\u{1f}").utf8))
            return digest.map { String(format: "%02x", $0) }.joined()
        }
        for period in list(grades["periods"]) {
            for g in list(period["grades"]) {
                let base = stable([text(period["name"]), text(g["subject"]), text(g["date"]),
                                   text(g["out_of"]), text(g["coefficient"])])
                let count = occurrences[base, default: 0]
                occurrences[base] = count + 1
                let id = "grade:" + base + ":\(count)"
                snapshot[id] = text(g["grade"]) + "/" + text(g["out_of"])
                descriptions[id] = ("grades", "Note en " + text(g["subject"]), snapshot[id] ?? "")
            }
            for a in list(period["averages"]) {
                let id = "average:" + stable([text(period["name"]), text(a["subject"])])
                snapshot[id] = text(a["student"])
                descriptions[id] = ("averages", "Moyenne en " + text(a["subject"]), snapshot[id] ?? "")
            }
        }
        for l in lessons {
            let id = "lesson:" + stable([text(l["subject"]), text(l["start"])])
            lessonDetails[id] = ["subject": text(l["subject"]), "start": text(l["start"]),
                                 "end": text(l["end"]), "room": text(l["room"]), "teacher": text(l["teacher"]),
                                 "cancelled": text(l["cancelled"]), "status": text(l["status"])]
            snapshot[id] = [text(l["start"]), text(l["room"]), text(l["teacher"]), text(l["cancelled"])].joined(separator: "|")
            descriptions[id] = ("timetable", "Cours modifié · " + text(l["subject"]),
                                text(l["cancelled"]) == "1" ? "Cours annulé" : text(l["room"]) + " · " + text(l["start"]))
        }
        for h in homework ?? [] {
            let id = "homework:" + stable([text(h["id"])])
            snapshot[id] = text(h["description"]) + "|" + text(h["date"])
            descriptions[id] = ("homework", "Travail à faire · " + text(h["subject"]), text(h["date"]))
        }
        for item in information ?? [] {
            let id = "information:" + stable([text(item["id"])])
            snapshot[id] = text(item["title"])
            descriptions[id] = ("announcements", "Information · " + text(item["title"]), text(item["author"]))
        }
        let old = defaults.dictionary(forKey: "native.snapshots") as? [String: String]
        if let old {
            for (id, value) in old where (homework == nil && id.hasPrefix("homework:")) ||
                (information == nil && id.hasPrefix("information:")) {
                snapshot[id] = value
            }
        }
        let previousHorizon = defaults.string(forKey: "native.horizon") ?? ""
        let previousLessons = defaults.dictionary(forKey: "native.lessonDetails") as? [String: [String: String]] ?? [:]
        var alerts = defaults.array(forKey: "native.alerts") as? [[String: Any]] ?? []
        var sequence = defaults.integer(forKey: "native.alertSequence")
        // Information IDs can change between Pronote sessions. Remember the
        // content independently so old announcements are not sent again.
        if let information {
            let saved = defaults.stringArray(forKey: "native.seenInformation")
            var seen = Set(saved ?? [])
            var ordered = saved ?? []
            for item in information {
                let title = text(item["title"]).trimmingCharacters(in: .whitespacesAndNewlines)
                guard !title.isEmpty else { continue }
                let fingerprint = stable([title.lowercased(), text(item["author"]).lowercased(), text(item["date"])])
                guard seen.insert(fingerprint).inserted else { continue }
                ordered.append(fingerprint)
                if saved != nil {
                    sequence += 1
                    alerts.insert(["id": sequence, "category": "announcements", "title": "Information · " + title,
                                   "body": text(item["author"]), "created_at": ISO8601DateFormatter().string(from: .now),
                                   "is_read": false], at: 0)
                }
            }
            if !ordered.isEmpty {
                defaults.set(Array(ordered.suffix(2000)), forKey: "native.seenInformation")
            }
        }
        if let old {
            let now = iso(.now)
            let movedFrom = Self.matchMovedLessons(current: lessonDetails, previous: previousLessons,
                                                  now: now, horizon: previousHorizon)
            let replaced = Set(movedFrom.values)
            for (id, value) in snapshot.sorted(by: { $0.key < $1.key }) {
                if id.hasPrefix("information:") { continue }
                if let lesson = lessonDetails[id] {
                    guard (lesson["start"] ?? "") > now else { continue }
                    let earlier = previousLessons[id] ?? movedFrom[id].flatMap { previousLessons[$0] }
                    let fieldsChanged = old[id].map { $0 != value } ?? false
                    let newLesson = earlier == nil && (lesson["start"] ?? "") < previousHorizon
                    guard let change = Self.lessonAlert(lesson, previous: earlier,
                                                       changed: fieldsChanged, newLesson: newLesson) else { continue }
                    sequence += 1
                    alerts.insert(["id": sequence, "category": "timetable", "schedule_alert_kind": change.kind,
                                   "title": change.title, "body": change.body,
                                   "created_at": ISO8601DateFormatter().string(from: .now), "is_read": false], at: 0)
                    continue
                }
                let changed = old[id].map { $0 != value } ??
                    (id.hasPrefix("grade:") || id.hasPrefix("homework:"))
                guard changed, let detail = descriptions[id] else { continue }
                sequence += 1
                alerts.insert(["id": sequence, "category": detail.0, "title": detail.1, "body": detail.2,
                               "created_at": ISO8601DateFormatter().string(from: .now), "is_read": false], at: 0)
            }
            for (id, lesson) in previousLessons where lessonDetails[id] == nil && !replaced.contains(id) {
                let start = lesson["start"] ?? ""
                guard start > iso(.now), start < previousHorizon else { continue }
                sequence += 1
                alerts.insert(["id": sequence, "category": "timetable", "schedule_alert_kind": "cancellations",
                               "title": "Cours retiré · " + (lesson["subject"] ?? "Cours"),
                               "body": start, "created_at": ISO8601DateFormatter().string(from: .now), "is_read": false], at: 0)
            }
        }
        defaults.set(snapshot, forKey: "native.snapshots")
        defaults.set(Array(alerts.prefix(100)), forKey: "native.alerts")
        defaults.set(sequence, forKey: "native.alertSequence")
        defaults.set(lessonDetails, forKey: "native.lessonDetails")
        defaults.set(iso(Calendar.current.date(byAdding: .day, value: 6, to: .now)), forKey: "native.horizon")
    }

    private static func matchMovedLessons(current: [String: [String: String]], previous: [String: [String: String]],
                                          now: String, horizon: String) -> [String: String] {
        func key(_ lesson: [String: String]) -> String {
            [lesson["subject"] ?? "", String((lesson["start"] ?? "").prefix(10))].joined(separator: "|")
        }
        let gone = previous.filter {
            let start = $0.value["start"] ?? ""
            return current[$0.key] == nil && start > now && start < horizon
        }
        let added = current.filter { previous[$0.key] == nil && ($0.value["start"] ?? "") > now }
        let byKey = Dictionary(grouping: gone, by: { key($0.value) })
        let addedByKey = Dictionary(grouping: added, by: { key($0.value) })
        var matches: [String: String] = [:]
        for (daySubject, rows) in addedByKey where rows.count == 1 {
            if let oldRows = byKey[daySubject], oldRows.count == 1 {
                matches[rows[0].key] = oldRows[0].key
            }
        }
        return matches
    }

    private static func lessonAlert(_ lesson: [String: String], previous: [String: String]?,
                                    changed: Bool, newLesson: Bool) -> (kind: String, title: String, body: String)? {
        let subject = lesson["subject"] ?? "Cours"
        let start = lesson["start"] ?? ""
        let room = lesson["room"] ?? ""
        let status = lesson["status"] ?? ""
        let normalized = status.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
        let statusChanged = previous?["status"].map { $0 != status } ?? newLesson
        let timeInfo = [start, room.isEmpty ? "" : "Salle " + room].filter { !$0.isEmpty }.joined(separator: " · ")
        if normalized.contains("absent") || normalized.contains("absence") {
            if statusChanged || changed { return ("absences", "Absence signalée · " + subject, status + " · " + timeInfo) }
        }
        if lesson["cancelled"] == "1", newLesson || (previous?["cancelled"] ?? "") != "1" && changed {
            return ("cancellations", "Cours annulé · " + subject, timeInfo)
        }
        if let previous, let oldStart = previous["start"], oldStart != start {
            return ("times", "Horaire modifié · " + subject, oldStart + " → " + timeInfo)
        }
        if let previous, let oldEnd = previous["end"], let end = lesson["end"], end != oldEnd {
            return ("times", "Fin de cours modifiée · " + subject, oldEnd + " → " + end)
        }
        if let oldRoom = previous?["room"], !room.isEmpty, room != oldRoom {
            let body = oldRoom.isEmpty ? timeInfo : "Salle " + oldRoom + " → " + room + " · " + start
            return ("rooms", "Salle modifiée · " + subject, body)
        }
        if newLesson { return ("times", "Cours ajouté · " + subject, timeInfo) }
        if changed || statusChanged { return ("other", "Cours modifié · " + subject, timeInfo) }
        return nil
    }

    func response(_ path: String) async throws -> Data {
        await acquire()
        defer { release() }
        try Task.checkCancellation()
        let endpoint = path.split(separator: "?").first.map(String.init) ?? path
        if endpoint == "/auth/status", CredentialVault.read() == nil {
            return try JSONSerialization.data(withJSONObject: ["connected": false])
        }
        if endpoint == "/auth/status", authenticationBlocked {
            return try JSONSerialization.data(withJSONObject: [
                "connected": false,
                "error": "Reconnexion automatique suspendue. Reconnecte le compte dans les réglages après avoir vérifié ton accès Pronote."
            ])
        }
        if endpoint == "/notifications/preferences" {
            return try JSONSerialization.data(withJSONObject: UserDefaults.standard.dictionary(forKey: "native.preferences") ?? [
                "grades": true, "averages": true, "timetable": true, "homework": true, "announcements": true, "school_life": true
            ])
        }
        let w: PronoteWire
        do { w = try await ensureSession() } catch { wire = nil; throw error }
        do {
            let result: [String: Any]
            switch endpoint {
            case "/profile/photo":
                if photoCache == nil {
                    photoCache = (try? await w.profilePhoto())?.base64EncodedString() ?? ""
                }
                result = ["photo": photoCache ?? ""]
            case "/auth/status":
                result = ["connected": true, "student_name": text(w.resource["L"]),
                          "school_name": text(object(value(w.resource["Etablissement"]))["L"]),
                          "class_name": text(object(w.resource["classeDEleve"])["L"])]
            case "/grades":
                let query = URLComponents(string: "https://local" + path)?.queryItems
                result = try await grades(w, requested: query?.first { $0.name == "period" }?.value)
            case "/timetable":
                let query = URLComponents(string: "https://local" + path)?.queryItems
                let days = Int(query?.first { $0.name == "days" }?.value ?? "") ?? 7
                let day = date(query?.first { $0.name == "date" }?.value ?? "") ?? {
                    let f = DateFormatter()
                    f.locale = Locale(identifier: "en_US_POSIX")
                    f.dateFormat = "yyyy-MM-dd"
                    return f.date(from: query?.first { $0.name == "date" }?.value ?? "") ?? Date()
                }()
                result = ["lessons": try await lessons(w, days: days, from: day)]
            case "/homework":
                result = ["homework": try await homework(w)]
            case "/report": result = try await report(w, path: path)
            case "/carnet": result = try await carnet(w, path: path)
            case "/information": result = try await information(w)
            case "/information/detail": result = try await informationDetail(w, path: path)
            case "/meals": result = try await meals(w)
            case "/dashboard":
                let g = try await grades(w)
                let periods = list(g["periods"])
                let period = periods.first { text($0["name"]) == text(g["current_period"]) } ?? periods.last
                let l = try await lessons(w, days: 7)
                let h = (try? await homework(w)) ?? []
                result = ["student_name": text(w.resource["L"]), "overall_average": text(period?["overall_average"]),
                          "next_lessons": Array(l.filter { text($0["end"]) > iso(.now) }.prefix(5)),
                          "upcoming_homework": Array(h.prefix(5)), "unread_notifications": 0]
            case "/notifications":
                let g = try await grades(w)
                let firstDay = Calendar.current.startOfDay(for: .now)
                let l = try await lessons(w, days: 7, from: firstDay)
                if let data = try? JSONSerialization.data(withJSONObject: l),
                   let schedule = try? JSONDecoder().decode([LessonItem].self, from: data) {
                    SharedSchedule.save(schedule)
                    await ScheduleLiveController.shared.update(schedule)
                    if let account = cacheIdentifier {
                        let refresh = WatchScheduleRefresh(account: account, firstDay: firstDay, lessons: schedule)
                        NotificationCenter.default.post(name: WatchScheduleRefresh.event, object: refresh)
                    }
                }
                let h = try? await homework(w)
                let info = try? await information(w)
                syncAlerts(grades: g, lessons: l, homework: h, information: info.flatMap { list($0["items"]) })
                let prefs = UserDefaults.standard.dictionary(forKey: "native.preferences") as? [String: Bool] ?? [:]
                let alerts = (UserDefaults.standard.array(forKey: "native.alerts") as? [[String: Any]] ?? [])
                    .filter { prefs[text($0["category"])] ?? true }
                result = ["notifications": alerts]
            default: throw PronoteFailure("Fonction indisponible.")
            }
            return try JSONSerialization.data(withJSONObject: result)
        } catch { throw error }
    }

    func updatePreferences(_ prefs: [String: Bool]) {
        UserDefaults.standard.set(prefs, forKey: "native.preferences")
    }
}
