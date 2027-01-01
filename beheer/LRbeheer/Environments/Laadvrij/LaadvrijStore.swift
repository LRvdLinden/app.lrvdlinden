import Foundation
import Observation
import UIKit

/// Eigen beheer van Laadvrij, naast de statistieken: bronnen en schakelaars, navigatie en een paal opzoeken.
///
/// Praat met `laadvrij.lrvdlinden.app/beheer/api`, net als het web-beheer op laadvrij.lrvdlinden.app/beheer. Inloggen met
/// de gedeelde beheer-inlog geeft een token van 30 dagen; dat staat alleen in de sleutelhanger van dit apparaat. Staat
/// los van stats.lrvdlinden.app: is een van beide niet bereikbaar, dan werkt de andere gewoon door.
@MainActor
@Observable
final class LaadvrijStore {
    static let shared = LaadvrijStore()
    static let api = "https://laadvrij.lrvdlinden.app/beheer/api"

    struct Session: Codable { let token: String; let expires: Date }

    enum Part: String, CaseIterable, Identifiable {
        case stats, sources, navigation, lookup
        var id: String { rawValue }
    }

    enum Failure: LocalizedError {
        case unauthorized, notConfigured, tooMany, network, decode, oldServer
        case server(Int, String?)

        var errorDescription: String? {
            switch self {
            case .unauthorized: String(localized: "Onjuiste gebruikersnaam of wachtwoord.")
            case .notConfigured: String(localized: "Het Laadvrij-beheer is nog niet ingesteld op de server.")
            case .tooMany: String(localized: "Te veel pogingen. Probeer het over een kwartier opnieuw.")
            case .network: String(localized: "Geen verbinding met de server.")
            case .decode: String(localized: "Onverwacht antwoord van de server.")
            case .oldServer: String(localized: "Upload eerst de nieuwe website van Laadvrij")
            case let .server(s, m): m ?? String(format: String(localized: "De server gaf HTTP %lld."), s)
            }
        }
    }

    /// Laden en fouten per onderdeel, zodat één storing de rest niet leeg maakt.
    struct PageState {
        var loading = false
        var error: String?
        /// De server kent deze route nog niet (oude website).
        var oldServer = false
        var loadedAt: Date?
        var isStale: Bool { loadedAt.map { Date().timeIntervalSince($0) > 60 } ?? true }
    }

    private(set) var session: Session?
    /// Onderdeel dat een melding of link wil openen, en in welke app (Routevrij deelt deze server en sessie).
    var requested: Part?
    private(set) var requestedApp: BeheerEnvironment = .laadvrij

    private(set) var sources: LaadvrijSources?
    private(set) var switches: [LaadvrijSwitch] = []
    private(set) var sourcesState = PageState()

    private(set) var navigation: LaadvrijNavigation?
    private(set) var navigationState = PageState()
    var days = 30

    private(set) var hits: [LaadvrijHit]?
    /// Uitleg van de server bij het zoekresultaat (bv. dat de plaatsnaam nog niet in de gids staat).
    private(set) var searchNote: String?
    private(set) var searchState = PageState()

    /// Wijziging die nu verstuurd wordt (id van schakelaar, melding of melder).
    private(set) var busy: String?

    /// Na elke wijziging hoger: een antwoord dat daarvoor is opgevraagd, telt niet meer en wordt opnieuw opgehaald.
    @ObservationIgnored private var revision = 0

    var isSignedIn: Bool { (session?.expires ?? .distantPast) > Date().addingTimeInterval(60) }

    private static let account = "laadvrij.session"

    private init() {
        session = Keychain.readCodable(Self.account, as: Session.self)
    }

    // MARK: inloggen

    func signIn(user: String, password: String) async throws {
        let j = try await request("/beheer/login", body: ["user": user, "password": password], auth: false)
        guard let token = j["token"].string, !token.isEmpty else { throw Failure.decode }
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let s = Session(token: token, expires: j["expires"].string.flatMap { f.date(from: $0) } ?? Date().addingTimeInterval(29 * 86_400))
        Keychain.writeCodable(Self.account, s)
        session = s
        Task { await registerPush() }
    }

    func signOut() {
        Keychain.delete(Self.account)
        session = nil
        sources = nil
        switches = []
        navigation = nil
        hits = nil
        searchNote = nil
        sourcesState = PageState()
        navigationState = PageState()
        searchState = PageState()
    }

    // MARK: bronnen en schakelaars

    func loadSources() async {
        guard ready(sourcesState) else { return }
        sourcesState.loading = true
        defer { sourcesState.loading = false }
        do {
            while true {
                let rev = revision
                async let b = request("/beheer/bronnen")
                async let s = request("/beheer/schakelaars")
                let (bj, sj) = try await (b, s)
                guard rev == revision else { continue }
                sources = LaadvrijSources(bj)
                switches = LaadvrijSwitch.list(sj)
                sourcesState.done()
                return
            }
        } catch { sourcesState.fail(error) }
    }

    /// Pushmelding naar LRbeheer bij storingen, aan of uit (geldt voor alle beheer-apparaten).
    func setWarnings(_ on: Bool) async {
        await change("waarschuwen", \.sourcesState) {
            self.sources = LaadvrijSources(try await self.request("/beheer/bronnen", body: ["waarschuwen": on]))
        }
    }

    func setSwitch(_ id: String, _ on: Bool) async {
        await change(id, \.sourcesState) {
            self.switches = LaadvrijSwitch.list(try await self.request("/beheer/schakelaars", body: ["id": id, "aan": on]))
        }
    }

    // MARK: navigatie

    func loadNavigation() async {
        guard ready(navigationState) else { return }
        navigationState.loading = true
        defer { navigationState.loading = false }
        do {
            while true {
                let rev = revision, asked = days
                let j = try await request("/beheer/navigatie", query: ["dagen": String(asked)])
                // Andere periode gekozen of iets gewijzigd tijdens het laden? Dan meteen nog een keer.
                guard rev == revision, asked == days else { continue }
                navigation = LaadvrijNavigation(j)
                navigationState.done()
                return
            }
        } catch { navigationState.fail(error) }
    }

    enum NavigationAction {
        case delete(String), deleteReporter(String), block(String), unblock(String)

        var body: [String: Any] {
            switch self {
            case let .delete(mid): ["wis": mid]
            case let .deleteReporter(code): ["wisMelder": code]
            case let .block(code): ["blokkeer": code]
            case let .unblock(id): ["deblokkeer": id]
            }
        }

        var id: String {
            switch self {
            case let .delete(s), let .deleteReporter(s), let .block(s), let .unblock(s): s
            }
        }
    }

    func perform(_ action: NavigationAction) async {
        await change(action.id, \.navigationState) {
            let j = try await self.request("/beheer/navigatie", query: ["dagen": String(self.days)], body: action.body)
            self.navigation = LaadvrijNavigation(j)
        }
    }

    // MARK: paal opzoeken

    func search(_ text: String) async {
        let q = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isSignedIn, !q.isEmpty, !searchState.loading else { return }
        searchState.loading = true
        defer { searchState.loading = false }
        do {
            let j = try await request("/beheer/paal", query: ["zoek": q])
            hits = LaadvrijHit.list(j)
            searchNote = LaadvrijText.note(j)
            searchState.done()
        } catch {
            hits = nil
            searchNote = nil
            searchState.fail(error)
        }
    }

    func clearSearch() {
        hits = nil
        searchNote = nil
        searchState = PageState()
    }

    func station(_ id: String) async throws -> LaadvrijStation {
        do {
            return LaadvrijStation(try await request("/beheer/paal", query: ["id": id]), id: id)
        } catch Failure.oldServer {
            // Zoeken lukte al, dus de route bestaat: dan is deze paal er niet (meer).
            throw Failure.server(404, String(localized: "Deze paal is niet gevonden."))
        }
    }

    // MARK: meldingen en links

    /// Meldt dit apparaat aan voor de waarschuwingen van Laadvrij. Alles wat stats.lrvdlinden.app al stuurt staat hier
    /// uit, zodat nooit twee keer dezelfde melding komt.
    func registerPush() async {
        guard isSignedIn, let token = StatsAuth.shared.pushToken else { return }
        _ = try? await request("/beheer/push/register", body: [
            "token": token, "topic": Bundle.main.bundleIdentifier ?? "app.lrvdlinden.lrbeheer",
            "env": CentralPush.sandbox ? "sandbox" : "production", "name": UIDevice.current.name, "enabled": true,
            "kinds": ["feedback": false, "review": false, "live": false, "android": false, "report": false],
        ])
    }

    /// Testmelding naar de beheer-apparaten; soort `error`, net als de echte waarschuwingen.
    func testPush() async -> String {
        await registerPush()
        do {
            let j = try await request("/beheer/push/test", body: ["kind": "error"])
            if let sent = j["sent"].int, sent > 0 { return String(localized: "Testmelding verstuurd") }
            return j["skipped"].string ?? String(localized: "Er is geen apparaat bereikt.")
        } catch { return error.localizedDescription }
    }

    /// `laadvrij.lrvdlinden.app/beheer/#bronnen` (pushmelding), `lrbeheer://laadvrij/bronnen` of een statistiekenlink.
    func openLink(_ url: URL, app: BeheerEnvironment = .laadvrij) {
        requestedApp = app
        if url.host?.lowercased() == "stats.lrvdlinden.app" {
            requested = .stats
            StatsAuth.shared.openLink(url)
            return
        }
        let target = url.scheme?.lowercased() == "lrbeheer" ? url.path : (url.fragment ?? "")
        guard let first = target.split(separator: "/").first?.lowercased() else { return }
        switch first {
        case "bronnen", "schakelaars": requested = .sources
        case "navigatie", "weg": requested = .navigation
        case "paal", "palen": requested = app == .laadvrij ? .lookup : .stats
        default:
            requested = .stats
            StatsAuth.shared.open(app: app.rawValue, section: first)
        }
    }

    // MARK: hulp

    private func ready(_ state: PageState) -> Bool {
        if session != nil && !isSignedIn { signOut() }
        return isSignedIn && !state.loading
    }

    private func change(_ id: String, _ state: ReferenceWritableKeyPath<LaadvrijStore, PageState>, _ work: () async throws -> Void) async {
        guard isSignedIn, busy == nil else { return }
        busy = id
        revision += 1
        defer { busy = nil; revision += 1 }
        do {
            try await work()
            self[keyPath: state].done()
        } catch { self[keyPath: state].fail(error) }
    }

    // MARK: netwerk

    private func request(_ path: String, query: [String: String] = [:], body: [String: Any]? = nil, auth: Bool = true) async throws -> LaadvrijJSON {
        guard var c = URLComponents(string: Self.api + path) else { throw Failure.network }
        if !query.isEmpty {
            c.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
            // PHP leest een losse + als spatie (bv. in een EVSE-id)
            c.percentEncodedQuery = c.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        }
        guard let url = c.url else { throw Failure.network }
        var req = URLRequest(url: url, timeoutInterval: 30)
        req.httpMethod = body == nil ? "GET" : "POST"
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let token = auth ? session?.token : nil
        if let token { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if let body { req.httpBody = try JSONSerialization.data(withJSONObject: body) }
        let data: Data, resp: URLResponse
        do { (data, resp) = try await URLSession.shared.data(for: req) } catch {
            if error is CancellationError || (error as? URLError)?.code == .cancelled { throw CancellationError() }
            throw Failure.network
        }
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        let json = LaadvrijJSON(data: data)
        switch status {
        case 200..<300:
            guard let json else { throw Failure.decode }
            return json
        case 401:
            // alleen uitloggen als dit nog de huidige sessie is
            if auth, let token, token == session?.token { signOut() }
            throw Failure.unauthorized
        case 429: throw Failure.tooMany
        case 503 where path.hasSuffix("/login"): throw Failure.notConfigured
        case 404:
            // De oude server zegt "Niet gevonden" op elke onbekende route.
            let message = json?["error"].string
            throw message == nil || message == "Niet gevonden" ? Failure.oldServer : Failure.server(404, message)
        default: throw Failure.server(status, json?["error"].string)
        }
    }
}

extension LaadvrijStore.PageState {
    mutating func done() {
        error = nil
        oldServer = false
        loadedAt = Date()
    }

    mutating func fail(_ e: Error) {
        if e is CancellationError { return }
        if case LaadvrijStore.Failure.unauthorized = e { return } // het inlogscherm staat er al
        if case LaadvrijStore.Failure.oldServer = e { oldServer = true } else { oldServer = false }
        error = e.localizedDescription
    }
}

// MARK: antwoorden van de server

/// JSON die nooit op een ontbrekend, leeg of nieuw veld struikelt: wat er niet is, is `nil` of een lege lijst.
struct LaadvrijJSON {
    private let raw: Any?

    init(_ raw: Any?) { self.raw = raw is NSNull ? nil : raw }

    init?(data: Data) {
        guard let o = try? JSONSerialization.jsonObject(with: data), o is [String: Any] else { return nil }
        raw = o
    }

    subscript(_ key: String) -> LaadvrijJSON { LaadvrijJSON((raw as? [String: Any])?[key]) }
    var exists: Bool { raw != nil }
    var array: [LaadvrijJSON] { (raw as? [Any])?.map { LaadvrijJSON($0) } ?? [] }
    var string: String? { (raw as? String) ?? (raw as? NSNumber)?.stringValue }
    var double: Double? {
        let d = (raw as? NSNumber)?.doubleValue ?? (raw as? String).flatMap { Double($0) }
        return d.flatMap { $0.isFinite ? $0 : nil }
    }
    var int: Int? { double.flatMap { abs($0) < 1e15 ? Int($0.rounded()) : nil } }
    var bool: Bool? { (raw as? NSNumber)?.boolValue }
    /// Seconden sinds 1970; 0 of leeg = nooit.
    var date: Date? { double.flatMap { $0 > 0 ? Date(timeIntervalSince1970: $0) : nil } }
}

struct LaadvrijSources {
    enum Status { case good, slow, failed, unknown }

    struct Source: Identifiable {
        let id: String
        let name: String
        let status: Status
        let ms: Int?
        let seen: Date?
        let goodAt: Date?
        let failedAt: Date?
        let error: String?
        let goodToday: Int?
        let failedToday: Int?
    }

    struct Limit: Identifiable {
        let id: String
        let name: String
        let now: Int
        let max: Int
        var share: Double { max > 0 ? min(1, Swift.max(0, Double(now) / Double(max))) : 0 }
    }

    let sources: [Source]
    let limits: [Limit]
    /// nil = de server kent deze schakelaar niet.
    let warnings: Bool?

    var failing: Int { sources.filter { $0.status == .failed }.count }

    /// Wat Routevrij gebruikt; de rest van de server is voor laadpalen.
    private static let routevrij: Set<String> = ["routes", "ndw-verkeer", "vlaanderen", "autobahn", "photon", "overpass", "parkeren"]

    func shown(in app: BeheerEnvironment) -> LaadvrijSources {
        guard app == .routevrij else { return self }
        return LaadvrijSources(sources: sources.filter { Self.routevrij.contains($0.id) }, limits: limits.filter { $0.id != "planner" }, warnings: warnings)
    }

    private init(sources: [Source], limits: [Limit], warnings: Bool?) {
        self.sources = sources
        self.limits = limits
        self.warnings = warnings
    }

    init(_ j: LaadvrijJSON) {
        sources = j["bronnen"].array.compactMap { b in
            guard let id = b["id"].string ?? b["naam"].string else { return nil }
            let status: Status = switch b["status"].string {
            case "goed": .good
            case "traag": .slow
            case "fout": .failed
            default: .unknown
            }
            return Source(id: id, name: LaadvrijText.server(b["naam"].string ?? id), status: status, ms: b["ms"].int, seen: b["gezien"].date,
                          goodAt: b["goedAt"].date, failedAt: b["foutAt"].date, error: b["fout"].string.flatMap { $0.isEmpty ? nil : LaadvrijText.server($0) },
                          goodToday: b["vandaag"]["goed"].int, failedToday: b["vandaag"]["fout"].int)
        }
        limits = j["grenzen"].array.compactMap { g in
            guard let id = g["id"].string ?? g["naam"].string else { return nil }
            return Limit(id: id, name: LaadvrijText.server(g["naam"].string ?? id), now: g["nu"].int ?? 0, max: g["max"].int ?? 0)
        }
        warnings = j["waarschuwen"].bool
    }
}

struct LaadvrijSwitch: Identifiable {
    let id: String
    let name: String
    let on: Bool
    let note: String?
    let at: Date?

    static func list(_ j: LaadvrijJSON) -> [LaadvrijSwitch] {
        j["schakelaars"].array.compactMap { s in
            guard let id = s["id"].string, let on = s["aan"].bool else { return nil }
            return LaadvrijSwitch(id: id, name: LaadvrijText.server(s["naam"].string ?? id), on: on,
                                  note: s["uitleg"].string.flatMap { $0.isEmpty ? nil : LaadvrijText.server($0) }, at: s["at"].date)
        }
    }
}

struct LaadvrijNavigation {
    /// Dagtotalen; een veld dat de server niet meet, staat er niet in.
    struct Day: Identifiable {
        let id: String
        let date: Date
        let values: [String: Int]
        func value(_ key: String) -> Int { values[key] ?? 0 }
    }

    struct ErrorKind: Identifiable { let id: String; let today: Int; let week: Int }

    struct Report: Identifiable {
        let id: String
        let kind: String
        let lat: Double
        let lon: Double
        let at: Date?
        let confirmed: Int
        let denied: Int
        let active: Bool
        let reporter: String?
        let blocked: Bool
        var hasPlace: Bool { (-90...90).contains(lat) && (-180...180).contains(lon) && !(lat == 0 && lon == 0) }
    }

    struct Reporter: Identifiable { let id: String; let count: Int; let denied: Int; let deleted: Int; let blocked: Bool }
    struct Block: Identifiable { let id: String; let reporter: String?; let since: Date?; let until: Date? }

    static let keys = ["routes", "auto", "fiets", "lopen", "fouten", "ms", "meldingen", "stemmen", "parkeren", "langs", "rond"]

    let days: [Day]
    /// Routes per dag van alleen Routevrij; nil = de server telt ze nog niet apart.
    let routevrijDays: [Day]?
    let errors: [ErrorKind]
    let reports: [Report]
    let reporters: [Reporter]
    let blocks: [Block]

    init(_ j: LaadvrijJSON) {
        days = j["dagen"].array.compactMap { d in
            guard let day = d["dag"].string, let date = BekendrStats.dayFormatter.date(from: day) else { return nil }
            var v: [String: Int] = [:]
            for k in Self.keys { if let n = d[k].int { v[k] = n } }
            return Day(id: day, date: date, values: v)
        }.sorted { $0.id < $1.id }
        routevrijDays = j["routevrij"].exists ? j["routevrij"].array.compactMap { d in
            guard let day = d["dag"].string, let date = BekendrStats.dayFormatter.date(from: day) else { return nil }
            return Day(id: day, date: date, values: ["routes": d["routes"].int ?? 0])
        }.sorted { $0.id < $1.id } : nil
        errors = j["fouten"].array.compactMap { f in
            f["soort"].string.map { ErrorKind(id: $0, today: f["vandaag"].int ?? 0, week: f["week"].int ?? 0) }
        }
        reports = j["meldingen"].array.compactMap { m in
            guard let mid = m["mid"].string, !mid.isEmpty else { return nil }
            return Report(id: mid, kind: m["soort"].string ?? "", lat: m["lat"].double ?? 0, lon: m["lon"].double ?? 0, at: m["at"].date,
                          confirmed: m["bij"].int ?? 0, denied: m["af"].int ?? 0, active: m["actief"].bool ?? false,
                          reporter: m["melder"].string.flatMap { $0.isEmpty ? nil : $0 }, blocked: m["geblokkeerd"].bool ?? false)
        }
        reporters = j["melders"].array.compactMap { m in
            guard let code = m["melder"].string, !code.isEmpty else { return nil }
            return Reporter(id: code, count: m["aantal"].int ?? 0, denied: m["nee"].int ?? 0, deleted: m["gewist"].int ?? 0,
                            blocked: m["geblokkeerd"].bool ?? false)
        }
        blocks = j["geblokkeerd"].array.compactMap { b in
            guard let id = b["id"].string, !id.isEmpty else { return nil }
            return Block(id: id, reporter: b["melder"].string.flatMap { $0.isEmpty ? nil : $0 }, since: b["sinds"].date, until: b["tot"].date)
        }
    }

    /// Dagen voor de grafiek Routes: bij Routevrij alleen de eigen routes, als de server die apart telt.
    func routeDays(in app: BeheerEnvironment) -> [Day] { app == .routevrij ? routevrijDays ?? days : days }

    /// Naam van een melder. Routevrij toont geen codes, alleen een volgnummer.
    func label(_ code: String, in app: BeheerEnvironment) -> String {
        guard app == .routevrij else { return code }
        var seen: [String] = []
        for c in reporters.map(\.id) + reports.compactMap(\.reporter) + blocks.compactMap(\.reporter) where !seen.contains(c) { seen.append(c) }
        return String((seen.firstIndex(of: code) ?? seen.count) + 1)
    }

    func has(_ key: String) -> Bool { days.contains { $0.values[key] != nil } }
    /// Vandaag = de laatste dag, als die er is.
    func today(_ key: String) -> Int { days.last?.value(key) ?? 0 }
}

struct LaadvrijHit: Identifiable, Hashable {
    let id: String
    let name: String
    let address: String?
    let provider: String?

    static func list(_ j: LaadvrijJSON) -> [LaadvrijHit] {
        j["treffers"].array.compactMap { t in
            guard let id = t["id"].string, !id.isEmpty else { return nil }
            let address = t["adres"].string.flatMap { $0.isEmpty ? nil : $0 }
            let name = t["naam"].string.flatMap { $0.isEmpty ? nil : $0 }
            return LaadvrijHit(id: id, name: name ?? address ?? id, address: address, provider: t["aanbieder"].string.flatMap { $0.isEmpty ? nil : $0 })
        }
    }
}

struct LaadvrijStation {
    struct Connector: Identifiable {
        let id: Int
        let plug: String
        let kw: Double?
        let free: Int?
        let total: Int?
        let price: Double?
        let start: Double?
        let perMinute: Double?
    }

    struct Fault: Identifiable { let id: Int; let kind: String; let at: Date? }

    let id: String
    let name: String
    let address: String?
    let provider: String?
    let lat: Double?
    let lon: Double?
    let free: Int?
    let total: Int?
    let changed: Date?
    let fetched: Date?
    let connectors: [Connector]
    let followers: Int?
    let waiting: Int?
    let faults: [Fault]
    /// Aantal punten dat de aanbieder als defect meldt.
    let defects: Int
    let note: String?
    /// Per uur (0–23) hoe druk het vandaag naar verwachting is, 0–100; nil = nog niet gemeten.
    let busy: [Double?]
    let active: Bool?

    init(_ j: LaadvrijJSON, id: String) {
        self.id = j["id"].string ?? id
        address = j["adres"].string.flatMap { $0.isEmpty ? nil : $0 }
        name = j["naam"].string.flatMap { $0.isEmpty ? nil : $0 } ?? address ?? id
        provider = j["aanbieder"].string.flatMap { $0.isEmpty ? nil : $0 }
        lat = j["lat"].double
        lon = j["lon"].double
        free = j["vrij"].int
        total = j["totaal"].int
        changed = j["gewijzigd"].date
        fetched = j["opgehaald"].date
        connectors = j["aansluitingen"].array.enumerated().map { i, a in
            Connector(id: i, plug: a["stekker"].string ?? "", kw: a["kw"].double, free: a["vrij"].int, total: a["totaal"].int,
                      price: a["prijs"].double, start: a["start"].double, perMinute: a["perMinuut"].double)
        }
        followers = j["volgers"].int
        waiting = j["wachters"].int
        faults = j["storingen"].array.enumerated().map { i, s in Fault(id: i, kind: s["soort"].string ?? "", at: s["at"].date) }
        defects = j["defect"].int ?? 0
        note = LaadvrijText.note(j)
        busy = j["drukte"].array.prefix(24).map { $0.double.map { min(100, max(0, $0)) } }
        active = j["actief"].bool
    }
}

/// Namen die de server als code of in het Nederlands stuurt, in de taal van de app.
enum LaadvrijText {
    /// Nederlandse tekst van de server: vertaald als hij in de teksten staat, anders zoals hij is.
    static func server(_ s: String) -> String { Bundle.main.localizedString(forKey: s, value: s, table: nil) }

    static func note(_ j: LaadvrijJSON) -> String? { j["melding"].string.flatMap { $0.isEmpty ? nil : server($0) } }

    static func report(_ kind: String) -> (name: String, symbol: String) {
        switch kind {
        case "flitser": (String(localized: "Snelheidscontrole"), "camera.fill")
        case "file": (String(localized: "File"), "car.2.fill")
        case "ongeval": (String(localized: "Ongeval"), "exclamationmark.triangle.fill")
        case "pech": (String(localized: "Stilstaand voertuig"), "car.side.fill")
        case "obstakel": (String(localized: "Voorwerp op de weg"), "shippingbox.fill")
        case "zicht": (String(localized: "Slecht zicht"), "cloud.fog.fill")
        case "glad": (String(localized: "Gladde weg"), "snowflake")
        default: (kind.isEmpty ? String(localized: "Melding") : server(kind), "mappin")
        }
    }

    static func fault(_ kind: String) -> (name: String, symbol: String) {
        switch kind {
        case "laadt_niet": (String(localized: "Laadt niet"), "bolt.slash")
        case "scherm": (String(localized: "Scherm of lampje doet het niet"), "lightbulb.slash")
        case "kabel": (String(localized: "Kabel of stekker is stuk"), "powerplug")
        case "pas": (String(localized: "Laadpas werkt niet"), "creditcard.trianglebadge.exclamationmark")
        case "geblokkeerd": (String(localized: "De plek is geblokkeerd"), "nosign")
        case "werkt": (String(localized: "De paal werkt weer"), "checkmark.circle")
        default: (kind.isEmpty ? String(localized: "Storing") : server(kind), "exclamationmark.triangle")
        }
    }

    static func plug(_ s: String) -> String {
        let t = s.uppercased()
        if t.hasPrefix("IEC_62196_T2_COMBO") || t == "CCS" { return "CCS" }
        if t.hasPrefix("IEC_62196_T2") || t == "TYPE2" { return String(localized: "Type 2") }
        if t.hasPrefix("CHADEMO") { return "CHAdeMO" }
        return s.isEmpty ? String(localized: "Aansluiting") : server(s)
    }
}
