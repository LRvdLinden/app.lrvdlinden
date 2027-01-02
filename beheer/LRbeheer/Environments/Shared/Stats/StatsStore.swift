import Foundation
import UIKit
import UserNotifications
import Observation
import SwiftUI

/// Statistieken van één app via stats.lrvdlinden.app: downloads per platform (App Store Connect en Android), actieve
/// Android-installaties per versie, live versie en update-meldingen, TestFlight-feedback en -builds, reviews en het
/// weekoverzicht. Zelfde API als het web-beheer op stats.lrvdlinden.app (afgeleid van het Weekdot-beheer), met `app=<id>`.
///
/// Eén inlog (gedeelde beheer-inlog, token 30 dagen in de sleutelhanger) geldt voor alle apps: zie `StatsAuth`.
@MainActor
@Observable
final class StatsStore {
    static let api = URL(string: "https://stats.lrvdlinden.app/api")!
    static let web = URL(string: "https://stats.lrvdlinden.app/")!

    /// Eén store per app (id uit `StatsApp.all`).
    private static var stores: [String: StatsStore] = [:]
    static func store(_ id: String) -> StatsStore {
        if let s = stores[id] { return s }
        let s = StatsStore(app: StatsApp.find(id) ?? StatsApp(id: id, env: id, name: id, android: false, site: "", color: 0x888888))
        stores[id] = s
        return s
    }

    enum Failure: LocalizedError {
        case unauthorized, notConfigured, tooMany, network, decode
        case server(Int, String?)

        var errorDescription: String? {
            switch self {
            case .unauthorized: String(localized: "Onjuiste gebruikersnaam of wachtwoord.")
            case .notConfigured: String(localized: "stats.lrvdlinden.app is nog niet ingesteld op de server.")
            case .tooMany: String(localized: "Te veel pogingen. Probeer het over een kwartier opnieuw.")
            case .network: String(localized: "Geen verbinding met de server.")
            case .decode: String(localized: "Onverwacht antwoord van de server.")
            case let .server(s, m): m ?? String(format: String(localized: "De server gaf HTTP %lld."), s)
            }
        }
    }

    let app: StatsApp
    private(set) var overview: StatsOverview?
    private(set) var apple: StatsApple?
    /// Uitbreidingen (overstap, aflevering, website, tellers) uit hetzelfde overzicht.
    var extras: StatsExtras?
    /// Onderdeel dat een melding of link wil openen.
    var requestedSection: StatsMain.Section?
    private(set) var loading = false
    var days = 30
    var error: String?

    var isSignedIn: Bool { StatsAuth.shared.isSignedIn }

    private init(app: StatsApp) { self.app = app }

    // MARK: laden

    func load() async {
        guard isSignedIn, !loading else {
            StatsAuth.shared.dropExpired()
            return
        }
        loading = true
        defer { loading = false }
        do {
            async let o: StatsOverview = get("/beheer/overview?days=\(days)")
            async let a: StatsApple = get("/beheer/apple")
            let (ov, ap) = try await (o, a)
            overview = ov
            apple = ap
            error = nil
            extras = try? await get("/beheer/overview?days=\(days)")
        } catch Failure.unauthorized {
            StatsAuth.shared.signOut()
        } catch is CancellationError {
        } catch {
            self.error = error.localizedDescription
        }
    }

    func reset() {
        overview = nil
        apple = nil
        extras = nil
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

    func saveAndroid(_ v: StatsAndroidRelease) async throws {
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
        do { try await work(); error = nil } catch Failure.unauthorized { StatsAuth.shared.signOut() } catch { self.error = error.localizedDescription }
    }

    // MARK: netwerk (elk verzoek met app=<id>)

    func get<T: Decodable>(_ path: String) async throws -> T {
        let data = try await request(path)
        do { return try JSONDecoder().decode(T.self, from: data) } catch { throw Failure.decode }
    }

    func post<T: Decodable>(_ path: String, _ body: [String: Any]) async throws -> T {
        let data = try await request(path, method: "POST", body: body)
        do { return try JSONDecoder().decode(T.self, from: data) } catch { throw Failure.decode }
    }

    func request(_ path: String, method: String = "GET", body: [String: Any]? = nil) async throws -> Data {
        let sep = path.contains("?") ? "&" : "?"
        return try await StatsAuth.shared.request(path + sep + "app=" + app.id, method: method, body: body)
    }
}

// MARK: apps (zelfde lijst als web/api/_lib/apps.php in LRvdLinden/app.lrvdlinden.stats)

struct StatsApp: Identifiable, Hashable {
    let id: String
    /// Omgeving in LRbeheer (BeheerEnvironment.rawValue).
    let env: String
    let name: String
    let android: Bool
    let site: String
    let color: UInt32

    var tint: Color { Color(rgb: color) }
    var siteHost: String { URL(string: site)?.host ?? site }

    /// App-icoon (zelfde als de omgeving in LRbeheer; Pasr Zakelijk gebruikt dat van Pasr).
    func icon(size: CGFloat) -> some View {
        Image("Env/\(env)").resizable().scaledToFill()
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: size * 0.225, style: .continuous))
            .accessibilityHidden(true)
    }

    static let all: [StatsApp] = [
        StatsApp(id: "bingr", env: "bingr", name: "Bingr", android: false, site: "https://bingr.online", color: 0xE50914),
        StatsApp(id: "tunr", env: "tunr", name: "Tunr", android: false, site: "https://tunr.online", color: 0xFF5A1F),
        StatsApp(id: "pasr", env: "pasr", name: "Pasr", android: false, site: "https://pasr.nl", color: 0x6A5CFF),
        StatsApp(id: "pasrzakelijk", env: "pasr", name: "Pasr Zakelijk", android: false, site: "https://pasr.nl", color: 0x6A5CFF),
        StatsApp(id: "p2000", env: "p2000", name: "A-Alerts", android: false, site: "https://a-alerts.nl", color: 0xDC2626),
        StatsApp(id: "bekendr", env: "bekendr", name: "Bekendr", android: true, site: "https://bekendr.lrvdlinden.app", color: 0x2747E8),
        StatsApp(id: "noodpakket", env: "noodpakket", name: "Noodpakket", android: true, site: "https://noodpakket.lrvdlinden.app", color: 0xE11D48),
        StatsApp(id: "pairr", env: "pairr", name: "Pairr", android: false, site: "https://pairr.lrvdlinden.app", color: 0x0EA5E9),
        StatsApp(id: "heli112", env: "heli112", name: "112Heli", android: false, site: "https://112heli.lrvdlinden.app", color: 0xF59E0B),
        StatsApp(id: "weekdot", env: "weekdot", name: "Weekdot", android: true, site: "https://weekdot.com", color: 0xE8352F),
        StatsApp(id: "standr", env: "standr", name: "Standr", android: true, site: "https://standr.lrvdlinden.app", color: 0x10B981),
        StatsApp(id: "backuptools", env: "backuptools", name: "BackupTools", android: true, site: "https://backuptools.lrvdlinden.app", color: 0x2747E8),
        StatsApp(id: "laadvrij", env: "laadvrij", name: "Laadvrij", android: true, site: "https://laadvrij.lrvdlinden.app", color: 0x5B2CC9),
        StatsApp(id: "routevrij", env: "routevrij", name: "Routevrij", android: true, site: "https://routevrij.lrvdlinden.app", color: 0x5B2CC9),
        StatsApp(id: "hectometerpaal", env: "hectometerpaal", name: "Paalvinder", android: true, site: "https://hectometerpaal.lrvdlinden.app", color: 0x00703C),
        StatsApp(id: "weerzo", env: "weerzo", name: "WeerZo", android: true, site: "https://weerzo.lrvdlinden.app", color: 0x2E7CF6),
    ]

    static func find(_ id: String) -> StatsApp? { all.first { $0.id == id } }

    /// Apps van een omgeving. LRvdLinden toont alle apps (totaaloverzicht).
    static func apps(for env: BeheerEnvironment) -> [StatsApp] {
        env == .lrvdlinden ? all : all.filter { $0.env == env.rawValue }
    }
}

extension BeheerEnvironment {
    /// Heeft deze omgeving statistieken op stats.lrvdlinden.app?
    var hasStats: Bool { !StatsApp.apps(for: self).isEmpty }
    /// Statistieken zijn een vast onderdeel van de omgeving zelf; dan geen aparte knop in de balk.
    var statsAreInside: Bool { [.weekdot, .backuptools, .laadvrij, .routevrij, .hectometerpaal, .weerzo].contains(self) }
}

/// Inlog bij stats.lrvdlinden.app (één token voor alle apps), meldingen voor de beheerder en welk statistiekenscherm
/// een melding of link wil openen.
@MainActor
@Observable
final class StatsAuth {
    static let shared = StatsAuth()

    struct Session: Codable { let token: String; let expires: Date }

    private(set) var session: Session?
    /// Te openen app (en onderdeel via `StatsStore.requestedSection`) na een melding of link.
    var requestedApp: String?

    var isSignedIn: Bool { (session?.expires ?? .distantPast) > Date().addingTimeInterval(60) }

    private static let account = "stats.session"

    private init() {
        session = Keychain.readCodable(Self.account, as: Session.self)
    }

    func signIn(user: String, password: String) async throws {
        struct Login: Decodable { let token: String; let expires: String }
        let data = try await request("/beheer/login", method: "POST", body: ["user": user, "password": password], auth: false)
        guard let l = try? JSONDecoder().decode(Login.self, from: data) else { throw StatsStore.Failure.decode }
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let s = Session(token: l.token, expires: f.date(from: l.expires) ?? Date().addingTimeInterval(29 * 86_400))
        Keychain.writeCodable(Self.account, s)
        session = s
        Task { _ = try? await registerPush() }
        // Zelfde inlog: het eigen beheer van Laadvrij meteen ook (los, zodat de statistieken er nooit op wachten).
        if !LaadvrijStore.shared.isSignedIn { Task { try? await LaadvrijStore.shared.signIn(user: user, password: password) } }
    }

    func signOut() {
        Keychain.delete(Self.account)
        session = nil
        for a in StatsApp.all { StatsStore.store(a.id).reset() }
    }

    func dropExpired() { if session != nil && !isSignedIn { signOut() } }

    /// Link of melding: https://stats.lrvdlinden.app/#<app>/<onderdeel>.
    func open(app: String, section: String?) {
        guard StatsApp.find(app) != nil else { return }
        if let section { StatsStore.store(app).requestedSection = StatsMain.Section(rawValue: StatsStore.sectionFor(section)) }
        requestedApp = app
    }

    func openLink(_ url: URL) {
        guard let f = url.fragment, !f.isEmpty else { return }
        let parts = f.split(separator: "/").map(String.init)
        if let first = parts.first, StatsApp.find(first) != nil {
            open(app: first, section: parts.count > 1 ? parts[1] : nil)
        } else if ["beheer.weekdot.com", "weekdot.com"].contains(url.host?.lowercased() ?? "") {
            open(app: "weekdot", section: f) // oude links van het Weekdot-beheer (#feedback, #reviews …)
        }
    }

    // MARK: meldingen voor de beheerder (eigen APNs van stats.lrvdlinden.app, één registratie voor alle apps)

    private static let tokenKey = "stats.push.token"
    var pushToken: String? { UserDefaults.standard.string(forKey: Self.tokenKey) }

    /// APNs-token van dit apparaat (vanuit de app-delegate). Meldt het aan als je ingelogd bent.
    func didRegister(deviceToken: Data) {
        UserDefaults.standard.set(deviceToken.map { String(format: "%02x", $0) }.joined(), forKey: Self.tokenKey)
        Task { _ = try? await registerPush() }
    }

    struct PushState: Decodable { let enabled: Bool; let kinds: [String: Bool]; let apps: [String: Bool]?; let notices: [StatsNotice] }

    @discardableResult
    func registerPush(kinds: [String: Bool]? = nil, apps: [String: Bool]? = nil, enabled: Bool = true) async throws -> PushState? {
        guard isSignedIn, let token = pushToken else { return nil }
        var body: [String: Any] = ["token": token, "topic": Bundle.main.bundleIdentifier ?? "app.lrvdlinden.lrbeheer",
                                   "env": Self.pushSandbox ? "sandbox" : "production", "name": UIDevice.current.name, "enabled": enabled]
        if let kinds { body["kinds"] = kinds }
        if let apps { body["apps"] = apps }
        let data = try await request("/beheer/push/register", method: "POST", body: body)
        do { return try JSONDecoder().decode(PushState.self, from: data) } catch { throw StatsStore.Failure.decode }
    }
    func testPush() async throws { _ = try await request("/beheer/push/test", method: "POST", body: ["kind": "report"]) }
    func sendReport() async throws { _ = try await request("/beheer/report/send", method: "POST", body: [:]) }

    static var pushSandbox: Bool {
        #if DEBUG
        true
        #else
        false
        #endif
    }

    /// Toestemming vragen en bij Apple aanmelden; het token komt via `didRegister`.
    func enablePush() async -> Bool {
        let ok = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        if ok { UIApplication.shared.registerForRemoteNotifications() }
        return ok
    }

    // MARK: netwerk

    func request(_ path: String, method: String = "GET", body: [String: Any]? = nil, auth: Bool = true) async throws -> Data {
        guard let url = URL(string: StatsStore.api.absoluteString + path) else { throw StatsStore.Failure.network }
        var req = URLRequest(url: url, timeoutInterval: 90)
        req.httpMethod = method
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if auth, let s = session { req.setValue("Bearer \(s.token)", forHTTPHeaderField: "Authorization") }
        if let body { req.httpBody = try JSONSerialization.data(withJSONObject: body) }
        let data: Data, resp: URLResponse
        do { (data, resp) = try await URLSession.shared.data(for: req) } catch {
            if (error as? URLError)?.code == .cancelled { throw CancellationError() }
            throw StatsStore.Failure.network
        }
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        switch status {
        case 200..<300: return data
        case 401: throw StatsStore.Failure.unauthorized
        case 429: throw StatsStore.Failure.tooMany
        case 503 where path.hasSuffix("/login"): throw StatsStore.Failure.notConfigured
        default:
            let message = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["error"] as? String
            throw StatsStore.Failure.server(status, message)
        }
    }
}

// MARK: modellen (antwoorden van stats.lrvdlinden.app/api)

struct StatsOverview: Decodable {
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
    let live: [String: StatsLive]
    let android: StatsAndroidRelease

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

struct StatsLive: Decodable {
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

struct StatsAndroidRelease: Decodable, Equatable {
    struct Notes: Decodable, Equatable { var nl: String; var en: String }
    var versionName: String
    var versionCode: Int
    var url: String
    var size: Int?
    var sha256: String?
    var notes: Notes?
    var source: String?
}

struct StatsApple: Decodable {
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

    let live: [String: StatsLive]
    let autoPush: Bool
    let apns: Bool
    let appStoreConnect: Bool
    let queued: Int
    let devices: [Device]
    let counts: [Count]
    let runs: [Run]
    let log: [Log]
}
