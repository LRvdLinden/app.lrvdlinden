import Foundation
import Observation

/// Beheer van Weekdot: downloads per platform (App Store Connect en Android), actieve Android-installaties per versie,
/// downloadkliks op weekdot.com, de huidige Android-versie en update-meldingen voor iPhone/iPad en Mac.
///
/// Praat met de eigen API van beheer.weekdot.com (PHP op Léons hosting, map `beheer/` in LRvdLinden/weekdot), net als
/// het web-beheer op beheer.weekdot.com. Inloggen met de gedeelde beheer-inlog geeft een token van 30 dagen; dat staat
/// alleen in de sleutelhanger van dit apparaat.
@MainActor
@Observable
final class WeekdotStore {
    static let shared = WeekdotStore()
    static let api = URL(string: "https://beheer.weekdot.com/api")!
    static let web = URL(string: "https://beheer.weekdot.com/")!
    static let site = URL(string: "https://weekdot.com")!

    struct Session: Codable { let token: String; let expires: Date }

    enum Failure: LocalizedError {
        case unauthorized, notConfigured, tooMany, network, decode
        case server(Int, String?)

        var errorDescription: String? {
            switch self {
            case .unauthorized: String(localized: "Onjuiste gebruikersnaam of wachtwoord.")
            case .notConfigured: String(localized: "Het Weekdot-beheer is nog niet ingesteld op de server.")
            case .tooMany: String(localized: "Te veel pogingen. Probeer het over een kwartier opnieuw.")
            case .network: String(localized: "Geen verbinding met de server.")
            case .decode: String(localized: "Onverwacht antwoord van de server.")
            case let .server(s, m): m ?? String(format: String(localized: "De server gaf HTTP %lld."), s)
            }
        }
    }

    private(set) var session: Session?
    private(set) var overview: WeekdotOverview?
    private(set) var apple: WeekdotApple?
    /// Uitbreidingen 1.1 (overstap, aflevering, website, tellers); leeg bij een oudere server.
    var extras: WeekdotExtras?
    /// Onderdeel dat een melding of link wil openen.
    var requestedSection: WeekdotMain.Section?
    private(set) var loading = false
    var days = 30
    var error: String?

    var isSignedIn: Bool { (session?.expires ?? .distantPast) > Date().addingTimeInterval(60) }

    private static let account = "weekdot.session"

    private init() {
        session = Keychain.readCodable(Self.account, as: Session.self)
    }

    // MARK: inloggen

    func signIn(user: String, password: String) async throws {
        struct Login: Decodable { let token: String; let expires: String }
        let data = try await request("/beheer/login", method: "POST", body: ["user": user, "password": password], auth: false)
        guard let l = try? JSONDecoder().decode(Login.self, from: data) else { throw Failure.decode }
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let s = Session(token: l.token, expires: f.date(from: l.expires) ?? Date().addingTimeInterval(29 * 86_400))
        Keychain.writeCodable(Self.account, s)
        session = s
    }

    func signOut() {
        Keychain.delete(Self.account)
        session = nil
        overview = nil
        apple = nil
        extras = nil
    }

    // MARK: laden

    func load() async {
        guard isSignedIn, !loading else {
            if session != nil && !isSignedIn { signOut() }
            return
        }
        loading = true
        defer { loading = false }
        do {
            async let o: WeekdotOverview = get("/beheer/overview?days=\(days)")
            async let a: WeekdotApple = get("/beheer/apple")
            let (ov, ap) = try await (o, a)
            overview = ov
            apple = ap
            error = nil
            extras = try? await get("/beheer/overview?days=\(days)")
        } catch Failure.unauthorized {
            signOut()
        } catch is CancellationError {
        } catch {
            self.error = error.localizedDescription
        }
    }

    // MARK: acties

    func setAutoPush(_ on: Bool) async {
        await perform { self.apple = try await self.post("/beheer/apple", ["autoPush": on]) }
    }

    func checkNow() async {
        await perform {
            _ = try await self.request("/beheer/apple/check", method: "POST", body: [:])
            await self.load()
        }
    }

    struct SendResult: Decodable {
        struct Run: Decodable { let recipients: Int }
        struct Drain: Decodable { let sent: Int?; let ok: Int? }
        let run: Run
        let drain: Drain?
    }

    /// De live versie (alsnog) melden aan iPhone/iPad ("ios") of Mac ("macos").
    func send(platform: String) async throws -> SendResult {
        let r: SendResult = try await post("/beheer/apple/send", ["platform": platform])
        await load()
        return r
    }

    struct TestResult: Decodable { let ok: Bool; let status: Int; let reason: String? }

    func test(tokenEnd: String) async throws -> TestResult {
        let r: TestResult = try await post("/beheer/apple/test", ["tokenEnd": tokenEnd])
        await load()
        return r
    }

    func saveAndroid(_ v: WeekdotAndroidRelease) async throws {
        var body: [String: Any] = ["versionName": v.versionName, "versionCode": v.versionCode, "url": v.url,
                                   "notes": ["nl": v.notes?.nl ?? "", "en": v.notes?.en ?? ""]]
        if let s = v.size { body["size"] = s }
        if let h = v.sha256, !h.isEmpty { body["sha256"] = h }
        _ = try await request("/beheer/android", method: "POST", body: body)
        await load()
    }

    func followAndroidJSON() async {
        await perform {
            _ = try await self.request("/beheer/android", method: "POST", body: ["reset": true])
            await self.load()
        }
    }

    func syncNow() async {
        await perform {
            _ = try await self.request("/beheer/sync", method: "POST", body: [:])
            await self.load()
        }
    }

    private func perform(_ work: () async throws -> Void) async {
        do { try await work(); error = nil } catch Failure.unauthorized { signOut() } catch { self.error = error.localizedDescription }
    }

    // MARK: netwerk

    func get<T: Decodable>(_ path: String) async throws -> T {
        let data = try await request(path)
        do { return try JSONDecoder().decode(T.self, from: data) } catch { throw Failure.decode }
    }

    func post<T: Decodable>(_ path: String, _ body: [String: Any]) async throws -> T {
        let data = try await request(path, method: "POST", body: body)
        do { return try JSONDecoder().decode(T.self, from: data) } catch { throw Failure.decode }
    }

    func request(_ path: String, method: String = "GET", body: [String: Any]? = nil, auth: Bool = true) async throws -> Data {
        guard let url = URL(string: Self.api.absoluteString + path) else { throw Failure.network }
        var req = URLRequest(url: url, timeoutInterval: 60)
        req.httpMethod = method
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if auth, let s = session { req.setValue("Bearer \(s.token)", forHTTPHeaderField: "Authorization") }
        if let body { req.httpBody = try JSONSerialization.data(withJSONObject: body) }
        let data: Data, resp: URLResponse
        do { (data, resp) = try await URLSession.shared.data(for: req) } catch {
            if (error as? URLError)?.code == .cancelled { throw CancellationError() }
            throw Failure.network
        }
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        switch status {
        case 200..<300: return data
        case 401: throw Failure.unauthorized
        case 429: throw Failure.tooMany
        case 503 where path.hasSuffix("/login"): throw Failure.notConfigured
        default:
            let message = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["error"] as? String
            throw Failure.server(status, message)
        }
    }
}

// MARK: modellen (antwoorden van beheer.weekdot.com/api)

struct WeekdotOverview: Decodable {
    struct Status: Decodable {
        let db: String
        let apns: Bool
        let appStoreConnect: Bool
        let vendor: Bool
        let lastTick: Double?
        let lastSalesSync: Double?
        let salesLastDay: String?
        let salesErrors: [String]
        let lastAppleCheck: Double?
        let autoPush: Bool
    }
    struct Totals: Decodable {
        let appleDownloads, appleRedownloads, appleUpdates, androidClicks, androidInstalls: Int
        let androidActive7, androidActive30, websiteClicks, appleDevices: Int
    }
    struct Platform: Decodable, Identifiable {
        let platform: String
        let downloads: Int
        let source: String
        var id: String { platform }
    }
    struct Day: Decodable, Identifiable {
        let day: String
        let ios, ipados, macos, watchos, other, updates, androidClicks, androidActive, androidNew: Int
        var id: String { day }
        var date: Date { BekendrStats.dayFormatter.date(from: day) ?? .distantPast }
    }
    struct AppleVersion: Decodable, Identifiable {
        let version: String
        let downloads: Int
        let updates: Int
        var id: String { version }
    }
    struct Country: Decodable, Identifiable {
        let country: String
        let downloads: Int
        var id: String { country }
    }
    struct AndroidVersion: Decodable, Identifiable {
        let versionName: String
        let versionCode: Int?
        let active7, active30, installs: Int
        var id: String { "\(versionName)|\(versionCode ?? 0)" }
    }
    struct VersionDay: Decodable, Identifiable {
        let day: String
        let versionName: String
        let n: Int
        var id: String { "\(day)|\(versionName)" }
        var date: Date { BekendrStats.dayFormatter.date(from: day) ?? .distantPast }
    }
    struct Clicks: Decodable {
        struct Page: Decodable, Identifiable {
            let page: String
            let lang: String
            let platform: String
            let n: Int
            var id: String { "\(page)|\(lang)|\(platform)" }
        }
        let total: Int
        let perPlatform: [String: Int]
        let perPage: [Page]
    }

    let days: Int
    let status: Status
    let totals: Totals
    let platforms: [Platform]
    let perDay: [Day]
    let appleVersions: [AppleVersion]
    let countries: [Country]
    let androidVersions: [AndroidVersion]
    let androidVersionDays: [VersionDay]
    let clicks: Clicks
    let live: [String: WeekdotLive]
    let android: WeekdotAndroidRelease

    static func platformName(_ p: String) -> String {
        switch p {
        case "ios": "iPhone"
        case "ipados": "iPad"
        case "macos": "Mac"
        case "watchos": "Apple Watch"
        case "android": "Android"
        default: String(localized: "Overig")
        }
    }
}

struct WeekdotLive: Decodable {
    struct Live: Decodable {
        struct State: Decodable, Identifiable { let version: String; let state: String; var id: String { version } }
        let version: String?
        let build: Int?
        let states: [State]?
        let since: Double?
    }
    let live: Live?
    let pushed: String?
    let pending: String?

    var liveText: String? { live?.version.map { "\($0) (\(live?.build.map(String.init) ?? "?"))" } }
}

struct WeekdotAndroidRelease: Decodable, Equatable {
    struct Notes: Decodable, Equatable { var nl: String; var en: String }
    var versionName: String
    var versionCode: Int
    var url: String
    var size: Int?
    var sha256: String?
    var notes: Notes?
    var source: String?
}

struct WeekdotApple: Decodable {
    struct Device: Decodable, Identifiable {
        let tokenEnd: String
        let platform: String
        let env: String
        let version: String?
        let build: Int?
        let locale: String?
        let lastSeen: Double
        let enabled: Bool
        var id: String { tokenEnd }
        var lastSeenDate: Date { Date(timeIntervalSince1970: lastSeen) }
    }
    struct Count: Decodable, Identifiable {
        let platform: String
        let env: String
        let n: Int
        var id: String { "\(platform)|\(env)" }
    }
    struct Run: Decodable, Identifiable {
        let id: Int
        let at: Double
        let platform: String
        let version: String
        let build: Int?
        let kind: String
        let recipients, ok, failed: Int
        var date: Date { Date(timeIntervalSince1970: at) }
    }
    struct Log: Decodable, Identifiable {
        let runId: Int
        let at: Double
        let platform: String?
        let tokenEnd: String?
        let env: String?
        let status: Int?
        let reason: String?
        let ok: Bool
        var id: String { "\(runId)|\(at)|\(tokenEnd ?? "")" }
        var date: Date { Date(timeIntervalSince1970: at) }
    }

    let live: [String: WeekdotLive]
    let autoPush: Bool
    let apns: Bool
    let appStoreConnect: Bool
    let queued: Int
    let devices: [Device]
    let counts: [Count]
    let runs: [Run]
    let log: [Log]
}
