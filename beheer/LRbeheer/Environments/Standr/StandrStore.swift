import Foundation
import Observation
import TunrKit

/// Beheer van Standr: bezoekers van standr.lrvdlinden.app, APK-downloads via de site, klikken op de App Store-knop en
/// downloads uit App Store Connect.
///
/// Standr heeft geen eigen server; het beheer praat met de centrale functie `lrbeheer` (Supabase-project van Tunr), net
/// als het web-beheer op standr.lrvdlinden.app/beheer/. De website telt zelf anoniem en zonder cookies (`standr_hit`).
/// Inloggen met de gedeelde beheer-inlog geeft een token van 12 uur (scope `standr`); dat staat alleen in de
/// sleutelhanger van dit apparaat.
@MainActor
@Observable
final class StandrStore {
    static let shared = StandrStore()
    static let web = URL(string: "https://standr.lrvdlinden.app/beheer/")!
    static let site = URL(string: "https://standr.lrvdlinden.app")!
    static let android = URL(string: "https://standr.lrvdlinden.app/android/")!
    static let actions = URL(string: "https://github.com/LRvdLinden/app.lrvdlinden.standr/actions")!

    struct Session: Codable { let token: String; let expires: TimeInterval }

    enum Failure: LocalizedError {
        case unauthorized, notConfigured, network, decode
        case server(Int)
        /// Foutcode van de server ({"error": "…"}) bij een account-actie.
        case serverError(Int, String)
        case message(String)

        var errorDescription: String? {
            switch self {
            case .unauthorized: String(localized: "Onjuiste gebruikersnaam of wachtwoord.")
            case .notConfigured: String(localized: "Het Standr-beheer is nog niet ingesteld op de server.")
            case .network: String(localized: "Geen verbinding met de server.")
            case .decode: String(localized: "Onverwacht antwoord van de server.")
            case let .server(s): String(format: String(localized: "De server gaf HTTP %lld."), s)
        case let .serverError(_, code): StandrStore.accountMessage(code)
            case let .message(m): m
            }
        }
    }

    private(set) var session: Session?
    private(set) var stats: StandrStats?
    /// Update-meldingen: apparaten, versies, automatische meldingen en geschiedenis (standr_push_overview).
    private(set) var push: StandrPush?
    private(set) var pushLoading = false
    /// Tarievencatalogus van het Standr-project (standr_catalog_list).
    private(set) var catalog: StandrCatalog?
    private(set) var catalogLoading = false
    var catalogError: String?
    /// Accounts van Standr (standr_accounts_list): e-mail, voornaam en status, met totalen.
    private(set) var accounts: StandrAccounts?
    private(set) var accountsLoading = false
    var accountsError: String?
    /// Gezet door een pushmelding (lrbeheer://standr/accounts): de tab Accounts openen.
    var openAccounts = false
    private(set) var sending = false
    private(set) var loading = false
    var error: String?

    var isSignedIn: Bool { (session?.expires ?? 0) > Date().timeIntervalSince1970 + 60 }

    private static let account = "standr.session"

    private init() {
        session = Keychain.readCodable(Self.account, as: Session.self)
    }

    func signIn(user: String, password: String) async throws {
        let data = try await raw(["action": "standr_login", "user": user, "password": password], token: nil)
        guard let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let token = o["token"] as? String, let exp = o["expires"] as? Double else { throw Failure.decode }
        let s = Session(token: token, expires: exp)
        Keychain.writeCodable(Self.account, s)
        session = s
    }

    func signOut() {
        Keychain.delete(Self.account)
        session = nil
        stats = nil
        push = nil
        catalog = nil
        catalogError = nil
        accounts = nil
        accountsError = nil
    }

    func load() async {
        guard let s = session, isSignedIn, !loading else {
            if session != nil && !isSignedIn { signOut() }
            return
        }
        loading = true
        defer { loading = false }
        do {
            let data = try await raw(["action": "standr_stats"], token: s.token)
            let d = JSONDecoder()
            d.keyDecodingStrategy = .convertFromSnakeCase
            stats = try d.decode(StandrStats.self, from: data)
            error = nil
        } catch Failure.unauthorized {
            signOut()
        } catch is DecodingError {
            error = Failure.decode.localizedDescription
        } catch is CancellationError {
        } catch {
            self.error = error.localizedDescription
        }
    }

    // MARK: update-meldingen

    private var decoder: JSONDecoder {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        return d
    }

    /// Een 401 op een meldingen-actie hoeft niet te betekenen dat de sessie verlopen is: staat die actie nog niet op de
    /// server (functie nog niet gedeployd), dan antwoordt lrbeheer ook "unauthorized". Controleer daarom eerst of de
    /// sessie nog werkt met standr_stats; alleen als dat ook 401 geeft, uitloggen.
    private func handlePushUnauthorized() async {
        guard let s = session, isSignedIn else { signOut(); return }
        do {
            _ = try await raw(["action": "standr_stats"], token: s.token)
            error = String(localized: "De meldingen staan nog niet live op de server. Start de workflow ‘LRbeheer push’ en probeer het opnieuw.")
        } catch Failure.unauthorized {
            signOut()
        } catch {
            self.error = error.localizedDescription
        }
    }

    func loadPush() async {
        guard let s = session, isSignedIn, !pushLoading else { return }
        pushLoading = true
        defer { pushLoading = false }
        do {
            push = try decoder.decode(StandrPush.self, from: try await raw(["action": "standr_push_overview"], token: s.token))
            error = nil
        } catch Failure.unauthorized {
            await handlePushUnauthorized()
        } catch is DecodingError {
            error = Failure.decode.localizedDescription
        } catch is CancellationError {
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// Automatische update-meldingen aan of uit per platform.
    func setAuto(apple: Bool? = nil, android: Bool? = nil) async {
        guard let s = session, isSignedIn else { return }
        var body: [String: Any] = ["action": "standr_push_settings"]
        if let apple { body["auto_apple"] = apple }
        if let android { body["auto_android"] = android }
        do {
            _ = try await raw(body, token: s.token)
            await loadPush()
        } catch Failure.unauthorized {
            await handlePushUnauthorized()
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// De update-melding als test naar de apparaten met LRbeheer.
    func sendTest() async throws -> String {
        guard let s = session, isSignedIn else { throw Failure.unauthorized }
        sending = true
        defer { sending = false }
        let data: Data
        do { data = try await raw(["action": "standr_push_test"], token: s.token) } catch Failure.unauthorized {
            await handlePushUnauthorized()
            throw Failure.message(error ?? String(localized: "De meldingen staan nog niet live op de server."))
        }
        let o = try object(data)
        let line = String(format: String(localized: "Testmelding verstuurd naar %lld apparaten met LRbeheer."), (o["sent"] as? Int) ?? 0)
        return Self.explain(o["errors"] as? [String: Int]).map { line + "\n" + $0 } ?? line
    }

    /// Handmatig bericht aan gebruikers (iPhone/iPad direct, Android haalt het op).
    func send(title: String, body text: String, link: String, platform: String) async throws -> String {
        guard let s = session, isSignedIn else { throw Failure.unauthorized }
        sending = true
        defer { sending = false }
        let body: [String: Any] = [
            "action": "standr_send", "title": title.trimmingCharacters(in: .whitespacesAndNewlines),
            "body": text.trimmingCharacters(in: .whitespacesAndNewlines),
            "url": link.trimmingCharacters(in: .whitespaces), "platform": platform,
        ]
        let data: Data
        do { data = try await raw(body, token: s.token) } catch Failure.unauthorized {
            await handlePushUnauthorized()
            throw Failure.message(error ?? String(localized: "De meldingen staan nog niet live op de server."))
        } catch Failure.server(409) {
            throw Failure.message(String(localized: "Dit bericht is net al verstuurd."))
        } catch Failure.server(400) {
            throw Failure.message(String(localized: "Het bericht klopt niet: titel 3 tot 80 tekens, tekst hoogstens 400, link met https://."))
        }
        let o = try object(data)
        await loadPush()
        if ((o["failed_ios"] as? Int) ?? 0) > 0, let why = Self.explain(o["errors"] as? [String: Int]) { return why }
        let ios = (o["sent_ios"] as? Int) ?? 0
        return platform == "android"
            ? String(localized: "Verstuurd. Android-toestellen halen het bericht meestal binnen een kwartier op.")
            : String(format: String(localized: "Verstuurd naar %lld iPhones en iPads. Android haalt het zelf op."), ios)
    }

    func cancel(_ m: StandrPush.Message) async {
        guard let s = session, isSignedIn else { return }
        do {
            _ = try await raw(["action": "standr_message_cancel", "id": m.id], token: s.token)
            await loadPush()
        } catch Failure.unauthorized {
            await handlePushUnauthorized()
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func object(_ data: Data) throws -> [String: Any] {
        guard let o = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw Failure.decode }
        return o
    }

    /// Uitleg bij de reden waarom APNs een melding weigerde (nil als er geen fout was).
    static func explain(_ errors: [String: Int]?) -> String? {
        guard let errors, let code = errors.max(by: { $0.value < $1.value })?.key else { return nil }
        return switch code {
        case "apns_BadDeviceToken": String(localized: "Het pushtoken past niet bij deze omgeving (Xcode-build of TestFlight).")
        case "apns_TopicDisallowed", "apns_BadTopic", "apns_DeviceTokenNotForTopic":
            String(localized: "De APNs-sleutel of het token hoort niet bij app.lrvdlinden.standr.")
        case "apns_InvalidProviderToken", "apns_bad_key": String(localized: "De APNs-sleutel of het Team ID klopt niet. Controleer de secrets en start LRbeheer push.")
        case "apns_Unregistered", "apns_410": String(localized: "Dit apparaat is niet meer aangemeld; de app is verwijderd of meldingen staan uit.")
        case "apns_unreachable": String(localized: "APNs was niet bereikbaar. Probeer het zo opnieuw.")
        case "no_device": String(localized: "Dat apparaat is niet aangemeld voor meldingen.")
        default: String(format: String(localized: "APNs weigerde de melding (%@)."), code)
        }
    }

    // MARK: tarieven

    private static let catalogNotLinked = String(localized: "De tarieven zijn nog niet gekoppeld aan het Standr-project. Start de workflow ‘LRbeheer push’ en probeer het opnieuw.")

    func loadCatalog() async {
        guard let s = session, isSignedIn, !catalogLoading else { return }
        catalogLoading = true
        defer { catalogLoading = false }
        do {
            catalog = try decoder.decode(StandrCatalog.self, from: try await raw(["action": "standr_catalog_list"], token: s.token))
            catalogError = nil
        } catch Failure.unauthorized {
            await handlePushUnauthorized()
            catalogError = error
        } catch Failure.notConfigured {
            catalogError = Self.catalogNotLinked
        } catch is DecodingError {
            catalogError = Failure.decode.localizedDescription
        } catch is CancellationError {
        } catch {
            catalogError = error.localizedDescription
        }
    }

    /// Tarief opslaan (nieuw of gewijzigd). Gooit een leesbare fout.
    func saveCatalog(_ row: StandrCatalog.Row) async throws {
        try await catalogCall(["action": "standr_catalog_save", "row": row.payload])
        await loadCatalog()
    }

    /// Alle tarieven van een jaar naar een nieuw jaar kopiëren; geeft het aantal gekopieerde terug.
    func copyCatalogYear(from: Int, to: Int, utility: String?) async throws -> Int {
        var body: [String: Any] = ["action": "standr_catalog_copy_year", "from_year": from, "to_year": to]
        if let utility { body["utility"] = utility }
        let data = try await catalogCall(body)
        await loadCatalog()
        return ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any])?["copied"] as? Int ?? 0
    }

    func setCatalogActive(_ row: StandrCatalog.Row, _ active: Bool) async throws {
        try await catalogCall(["action": "standr_catalog_toggle", "id": row.id, "active": active])
        await loadCatalog()
    }

    @discardableResult
    private func catalogCall(_ body: [String: Any]) async throws -> Data {
        guard let s = session, isSignedIn else { throw Failure.unauthorized }
        do {
            return try await raw(body, token: s.token)
        } catch Failure.unauthorized {
            await handlePushUnauthorized()
            throw Failure.message(error ?? Failure.unauthorized.localizedDescription)
        } catch Failure.notConfigured {
            throw Failure.message(Self.catalogNotLinked)
        } catch Failure.server(400) {
            throw Failure.message(String(localized: "Het tarief klopt niet: naam 1 tot 60 tekens, jaar 2020 tot 2100 en bedragen 0 of hoger."))
        }
    }

    // MARK: accounts

    private static let accountsNotLinked = String(localized: "De accounts zijn nog niet gekoppeld aan het Standr-project. Start de workflow ‘LRbeheer push’ en probeer het opnieuw.")

    /// Accounts ophalen met zoekterm, filter (all, unconfirmed, blocked, active30) en pagina.
    func loadAccounts(search: String = "", filter: String = "all", page: Int = 1) async {
        guard let s = session, isSignedIn, !accountsLoading else { return }
        accountsLoading = true
        defer { accountsLoading = false }
        let body: [String: Any] = ["action": "standr_accounts_list", "search": search.trimmingCharacters(in: .whitespaces),
                                   "filter": filter, "page": page]
        do {
            accounts = try decoder.decode(StandrAccounts.self, from: try await raw(body, token: s.token))
            accountsError = nil
        } catch Failure.unauthorized {
            await handlePushUnauthorized()
            accountsError = error
        } catch Failure.notConfigured {
            accountsError = Self.accountsNotLinked
        } catch is DecodingError {
            accountsError = Failure.decode.localizedDescription
        } catch is CancellationError {
        } catch {
            accountsError = error.localizedDescription
        }
    }

    /// Account blokkeren of deblokkeren. Blokkeren: inloggen lukt niet meer; een al open sessie stopt binnen een uur.
    func setBlocked(_ a: StandrAccounts.Account, _ blocked: Bool) async throws {
        try await accountCall(["action": "standr_account_block", "id": a.id, "blocked": blocked])
    }

    /// Mail met een link om zelf een nieuw wachtwoord te kiezen. Het beheer stelt nooit zelf een wachtwoord in.
    func sendReset(_ a: StandrAccounts.Account) async throws {
        try await accountCall(["action": "standr_account_reset", "id": a.id])
    }

    /// Account en alle gegevens verwijderen; `confirm` moet het e-mailadres zijn (de server controleert dat ook).
    func deleteAccount(_ a: StandrAccounts.Account, confirm: String) async throws {
        try await accountCall(["action": "standr_account_delete", "id": a.id, "confirm": confirm.trimmingCharacters(in: .whitespaces)])
    }

    @discardableResult
    private func accountCall(_ body: [String: Any]) async throws -> Data {
        guard let s = session, isSignedIn else { throw Failure.unauthorized }
        do {
            return try await raw(body, token: s.token)
        } catch Failure.unauthorized {
            await handlePushUnauthorized()
            throw Failure.message(error ?? Failure.unauthorized.localizedDescription)
        } catch Failure.notConfigured {
            throw Failure.message(Self.accountsNotLinked)
        } catch let Failure.serverError(_, code) {
            throw Failure.message(Self.accountMessage(code))
        }
    }

    nonisolated static func accountMessage(_ code: String) -> String {
        switch code {
        case "smtp_missing": String(localized: "Er kan nog geen mail worden verstuurd: stel eerst SMTP in bij het Standr-project.")
        case "rate_limited": String(localized: "Er is net al een mail verstuurd. Probeer het over een minuut opnieuw.")
        case "confirm_mismatch": String(localized: "Het e-mailadres klopt niet; het account is niet verwijderd.")
        case "not_found": String(localized: "Dit account bestaat niet meer.")
        case "no_email": String(localized: "Dit account heeft geen e-mailadres.")
        default: String(format: String(localized: "Dat lukte niet (%@)."), code)
        }
    }

    // MARK: netwerk

    private func raw(_ body: [String: Any], token: String?) async throws -> Data {
        guard let url = URL(string: TunrEnvironment.supabaseURL + "/functions/v1/lrbeheer") else { throw Failure.network }
        var req = URLRequest(url: url, timeoutInterval: 45)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(TunrEnvironment.publishableKey, forHTTPHeaderField: "apikey")
        if let token { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let data: Data, resp: URLResponse
        do { (data, resp) = try await URLSession.shared.data(for: req) } catch {
            if (error as? URLError)?.code == .cancelled { throw CancellationError() }
            throw Failure.network
        }
        switch (resp as? HTTPURLResponse)?.statusCode ?? 0 {
        case 200..<300: return data
        case 401: throw Failure.unauthorized
        case 503: throw Failure.notConfigured
        case let s:
            if (body["action"] as? String)?.hasPrefix("standr_account") == true,
               let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let code = o["error"] as? String {
                throw Failure.serverError(s, code)
            }
            throw Failure.server(s)
        }
    }
}

/// Antwoord van standr_stats.
struct StandrStats: Decodable {
    let today: String
    let syncedAt: String?
    let site: Site
    let apple: Apple
    let apk: Apk?

    struct Site: Decodable {
        let totals: Totals
        let days: [Day]
        let pages: [Count]
        let referrers: [Count]
        let devices: [Count]
        let apkPages: [Count]
    }

    struct Totals: Decodable {
        let visitors: Period
        let views: Period
        let apk: Period
        let appstore: Period
    }

    struct Period: Decodable {
        let today: Int
        let d7: Int
        let d30: Int
        let d365: Int
    }

    struct Day: Decodable, Identifiable {
        let day: String
        let visitors: Int
        let views: Int
        let apk: Int
        let appstore: Int
        var id: String { day }
        var date: Date { BekendrStats.dayFormatter.date(from: day) ?? .distantPast }
    }

    struct Count: Decodable, Identifiable {
        let key: String
        let count: Int
        var id: String { key }
    }

    struct Apple: Decodable {
        let configured: Bool
        let totals: [String: Int]
        let byDevice: [String: Int]
        let lastDay: String?
        let days: [AppleDay]

        var downloads: Int { totals["download"] ?? 0 }
        var redownloads: Int { totals["redownload"] ?? 0 }
        var updates: Int { totals["update"] ?? 0 }
        func device(_ name: String) -> Int { byDevice[name] ?? 0 }
    }

    struct AppleDay: Decodable, Identifiable {
        let day: String
        let iPhone: Int
        let iPad: Int
        let Mac: Int
        let other: Int
        var id: String { day }
        var date: Date { BekendrStats.dayFormatter.date(from: day) ?? .distantPast }
        var total: Int { iPhone + iPad + Mac + other }

        private enum CodingKeys: String, CodingKey { case day, iPhone, iPad, Mac, other }
    }

    /// standr.json van de site: versie van de APK die nu te downloaden is.
    struct Apk: Decodable {
        let version: String
        let code: Int
        let size: Int
        let sha256: String
        let date: String
    }

    var syncedDate: Date? {
        guard let s = syncedAt else { return nil }
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: s) ?? ISO8601DateFormatter().date(from: s)
    }
}

/// Antwoord van standr_push_overview.
struct StandrPush: Decodable {
    let devices: Devices
    let versions: [Version]
    let auto: Auto
    let apple: Apple
    let android: Android
    let messages: [Message]

    struct Devices: Decodable {
        let ios: Int
        let ipados: Int
        let android30d: Int
        var apple: Int { ios + ipados }

        // convertFromSnakeCase maakt van "android_30d" "android30D" (cijfer start een woord): sleutels los zoeken.
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: StandrLooseKey.self)
            ios = c.int("ios"); ipados = c.int("ipados"); android30d = c.int("android30d")
        }
    }

    struct Version: Decodable, Identifiable {
        let key: String
        let ios: Int
        let android: Int
        var id: String { key }
    }

    struct Auto: Decodable {
        let apple: Bool
        let android: Bool
    }

    struct Apple: Decodable {
        let keyConfigured: Bool
        let salesConfigured: Bool
        let seen: Seen?
        let notified: String?

        struct Seen: Decodable {
            let version: String?
            let build: Int?
            let appleId: String?
        }
    }

    struct Android: Decodable {
        let seen: Seen?
        let notified: Int?

        struct Seen: Decodable {
            let version: String
            let code: Int
        }
    }

    struct Message: Decodable, Identifiable {
        let id: Int
        let at: String
        let kind: String
        let platform: String
        let title: String
        let body: String
        let url: String
        let version: String
        let build: Int
        let sentIos: Int
        let failedIos: Int
        let fetchedAndroid: Int
        let errors: [String: Int]?
        let cancelled: Bool

        var date: Date? {
            let f = ISO8601DateFormatter()
            f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            return f.date(from: at) ?? ISO8601DateFormatter().date(from: at)
        }
        var audience: String {
            switch platform {
            case "ios": String(localized: "iPhone en iPad")
            case "android": String(localized: "Android")
            default: String(localized: "Alle apparaten")
            }
        }
    }
}


/// Antwoord van standr_catalog_list: de tarieven in het Standr-project.
struct StandrCatalog: Decodable {
    let rows: [Row]
    let meta: [Meta]?

    struct Meta: Decodable {
        let key: String
        let value: AnyJSON?
    }

    /// Catalogusversie uit standr_catalog_meta (sleutel "version", of value.version).
    var version: Int? {
        guard let m = meta else { return nil }
        for e in m {
            if e.key == "version", case let .number(n) = e.value { return Int(n) }
            if case let .object(o) = e.value, case let .number(n)? = o["version"] { return Int(n) }
        }
        return nil
    }

    var lastChange: Date? {
        rows.compactMap { $0.updatedAt.flatMap(StandrCatalog.parseDate) }.max()
    }

    static func parseDate(_ s: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: s)
    }

    struct Row: Decodable, Identifiable, Hashable {
        var id: String
        var utility: String
        var name: String
        var year: Int
        var isDynamic: Bool
        var supportsTibber: Bool
        var unitPrice: Double
        var dynamicMarkup: Double
        var energyTaxPerUnit: Double
        var extraTaxPerUnit: Double
        var fixedPerYear: Double
        var gridPerYear: Double
        var meterPerYear: Double
        var rentPerYear: Double
        var reductionPerYear: Double
        var note: String
        var sort: Int
        var active: Bool
        var updatedAt: String?

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            func num(_ k: CodingKeys) -> Double {
                if let d = try? c.decode(Double.self, forKey: k) { return d }
                if let s = try? c.decode(String.self, forKey: k), let d = Double(s) { return d }
                return 0
            }
            id = try c.decode(String.self, forKey: .id)
            utility = try c.decode(String.self, forKey: .utility)
            name = try c.decode(String.self, forKey: .name)
            year = (try? c.decode(Int.self, forKey: .year)) ?? 0
            isDynamic = (try? c.decode(Bool.self, forKey: .isDynamic)) ?? false
            supportsTibber = (try? c.decode(Bool.self, forKey: .supportsTibber)) ?? false
            unitPrice = num(.unitPrice); dynamicMarkup = num(.dynamicMarkup)
            energyTaxPerUnit = num(.energyTaxPerUnit); extraTaxPerUnit = num(.extraTaxPerUnit)
            fixedPerYear = num(.fixedPerYear); gridPerYear = num(.gridPerYear); meterPerYear = num(.meterPerYear)
            rentPerYear = num(.rentPerYear); reductionPerYear = num(.reductionPerYear)
            note = (try? c.decode(String.self, forKey: .note)) ?? ""
            sort = (try? c.decode(Int.self, forKey: .sort)) ?? 0
            active = (try? c.decode(Bool.self, forKey: .active)) ?? true
            updatedAt = try? c.decode(String.self, forKey: .updatedAt)
        }

        /// Nieuw, leeg tarief (id leeg: de server maakt het id uit voorziening, naam en jaar).
        init(utility: String, year: Int) {
            id = ""; self.utility = utility; name = ""; self.year = year
            isDynamic = false; supportsTibber = false
            unitPrice = 0; dynamicMarkup = 0; energyTaxPerUnit = 0; extraTaxPerUnit = 0
            fixedPerYear = 0; gridPerYear = 0; meterPerYear = 0; rentPerYear = 0; reductionPerYear = 0
            note = ""; sort = 0; active = true; updatedAt = nil
        }

        enum CodingKeys: String, CodingKey {
            case id, utility, name, year, isDynamic, supportsTibber, unitPrice, dynamicMarkup, energyTaxPerUnit
            case extraTaxPerUnit, fixedPerYear, gridPerYear, meterPerYear, rentPerYear, reductionPerYear
            case note, sort, active, updatedAt
        }

        /// Zoals de server hem verwacht (snake_case).
        var payload: [String: Any] {
            var p: [String: Any] = [
                "utility": utility, "name": name, "year": year, "is_dynamic": isDynamic, "supports_tibber": supportsTibber,
                "unit_price": unitPrice, "dynamic_markup": dynamicMarkup, "energy_tax_per_unit": energyTaxPerUnit,
                "extra_tax_per_unit": extraTaxPerUnit, "fixed_per_year": fixedPerYear, "grid_per_year": gridPerYear,
                "meter_per_year": meterPerYear, "rent_per_year": rentPerYear, "reduction_per_year": reductionPerYear,
                "note": note, "sort": sort, "active": active,
            ]
            if !id.isEmpty { p["id"] = id }
            return p
        }
    }
}

/// Willekeurige JSON-waarde (voor standr_catalog_meta.value).
enum AnyJSON: Decodable, Hashable {
    case number(Double), string(String), bool(Bool), object([String: AnyJSON]), array([AnyJSON]), null

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let b = try? c.decode(Bool.self) { self = .bool(b) }
        else if let n = try? c.decode(Double.self) { self = .number(n) }
        else if let s = try? c.decode(String.self) { self = .string(s) }
        else if let a = try? c.decode([AnyJSON].self) { self = .array(a) }
        else { self = .object((try? c.decode([String: AnyJSON].self)) ?? [:]) }
    }
}


/// Antwoord van standr_accounts_list.
struct StandrAccounts: Decodable {
    let totals: Totals
    let filter: String
    let page: Int
    let pages: Int
    let count: Int
    let accounts: [Account]

    struct Totals: Decodable {
        let all: Int
        let confirmed: Int
        let new7d: Int
        let blocked: Int

        // "new_7d" wordt met convertFromSnakeCase "new7D": sleutels los zoeken.
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: StandrLooseKey.self)
            all = c.int("all"); confirmed = c.int("confirmed"); new7d = c.int("new7d"); blocked = c.int("blocked")
        }
    }

    struct Account: Decodable, Identifiable, Hashable {
        let id: String
        let email: String
        let firstName: String
        let app: String
        let createdAt: String?
        let confirmed: Bool
        let confirmedAt: String?
        let lastSignInAt: String?
        let blocked: Bool
        let readings: Int?

        var created: Date? { createdAt.flatMap(StandrCatalog.parseDate) }
        var lastSignIn: Date? { lastSignInAt.flatMap(StandrCatalog.parseDate) }
        var platform: String {
            switch app {
            case "ios": String("iOS")
            case "android": String("Android")
            case "web": String(localized: "Website")
            default: "–"
            }
        }
    }
}


/// Sleutel voor JSON waarvan de naam na convertFromSnakeCase niet voorspelbaar is (cijfers in de naam).
struct StandrLooseKey: CodingKey {
    let stringValue: String
    var intValue: Int? { nil }
    init?(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { nil }
}

extension KeyedDecodingContainer where K == StandrLooseKey {
    /// Getal bij een sleutel, hoofdletters en underscores genegeerd; 0 als hij ontbreekt.
    func int(_ name: String) -> Int {
        let want = name.lowercased().replacingOccurrences(of: "_", with: "")
        guard let key = allKeys.first(where: { $0.stringValue.lowercased().replacingOccurrences(of: "_", with: "") == want }) else { return 0 }
        if let i = try? decode(Int.self, forKey: key) { return i }
        if let d = try? decode(Double.self, forKey: key) { return Int(d) }
        return 0
    }
}
