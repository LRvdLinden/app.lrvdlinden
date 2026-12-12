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

        var errorDescription: String? {
            switch self {
            case .unauthorized: String(localized: "Onjuiste gebruikersnaam of wachtwoord.")
            case .notConfigured: String(localized: "Het Standr-beheer is nog niet ingesteld op de server.")
            case .network: String(localized: "Geen verbinding met de server.")
            case .decode: String(localized: "Onverwacht antwoord van de server.")
            case let .server(s): String(format: String(localized: "De server gaf HTTP %lld."), s)
            }
        }
    }

    private(set) var session: Session?
    private(set) var stats: StandrStats?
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
