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
        case message(String)

        var errorDescription: String? {
            switch self {
            case .unauthorized: String(localized: "Onjuiste gebruikersnaam of wachtwoord.")
            case .notConfigured: String(localized: "Het Standr-beheer is nog niet ingesteld op de server.")
            case .network: String(localized: "Geen verbinding met de server.")
            case .decode: String(localized: "Onverwacht antwoord van de server.")
            case let .server(s): String(format: String(localized: "De server gaf HTTP %lld."), s)
            case let .message(m): m
            }
        }
    }

    private(set) var session: Session?
    private(set) var stats: StandrStats?
    /// Update-meldingen: apparaten, versies, automatische meldingen en geschiedenis (standr_push_overview).
    private(set) var push: StandrPush?
    private(set) var pushLoading = false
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
        case let s: throw Failure.server(s)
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
