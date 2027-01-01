import Foundation
import Observation

/// Eigen beheer van Hectometerpaal (site) en Paalvinder (de app), naast de statistieken: toestellen, pushberichten en bronnen.
///
/// Praat met `hectometerpaal.lrvdlinden.app/beheer/api`, net als het web-beheer. Inloggen met de gedeelde beheer-inlog geeft een
/// token van 30 dagen, alleen in de sleutelhanger van dit apparaat.
@MainActor
@Observable
final class HectometerpaalStore {
    static let shared = HectometerpaalStore()
    static let api = "https://hectometerpaal.lrvdlinden.app/beheer/api"

    struct Session: Codable { let token: String; let expires: Date }
    enum Part: String { case stats, push, site }

    private(set) var session: Session?
    private(set) var data: LaadvrijJSON?
    private(set) var loading = false
    private(set) var busy = false
    var error: String?
    var requested: Part?
    var days = 30

    var isSignedIn: Bool { (session?.expires ?? .distantPast) > Date().addingTimeInterval(60) }
    private static let account = "hectometerpaal.session"
    private init() { session = Keychain.readCodable(Self.account, as: Session.self) }

    func signIn(user: String, password: String) async throws {
        let j = try await request("login", ["user": user, "password": password, "app": true], auth: false)
        guard let t = j["token"].string, !t.isEmpty else { throw LaadvrijStore.Failure.decode }
        let s = Session(token: t, expires: j["verloopt"].date ?? Date().addingTimeInterval(29 * 86_400))
        Keychain.writeCodable(Self.account, s)
        session = s
    }

    func signOut() {
        Keychain.delete(Self.account)
        session = nil
        data = nil
    }

    func load() async {
        guard isSignedIn, !loading else { return }
        loading = true
        defer { loading = false }
        do { data = try await request("stand?dagen=\(days)"); error = nil } catch { fail(error) }
    }

    /// Ververst de verkeersbronnen nu, in plaats van bij het volgende bezoek.
    func refreshSources() async { await change("ververs", [:]) }
    /// Noodrem: verkeersmeldingen voor alle toestellen aan of uit.
    func setPush(_ on: Bool) async { await change("push", ["aan": on]) }

    func recipients(_ platform: String) async -> Int? {
        do { return try await request("nieuws", ["pf": platform])["ontvangers"].int } catch { fail(error); return nil }
    }

    /// Stuurt een bericht; geeft het aantal ontvangers, of nil als het niet lukte.
    func send(title: String, text: String, link: String, platform: String) async -> Int? {
        busy = true
        defer { busy = false }
        do {
            let n = try await request("nieuws", ["titel": title, "tekst": text, "url": link, "pf": platform, "verstuur": true])["ontvangers"].int ?? 0
            error = nil
            await load()
            return n
        } catch { fail(error); return nil }
    }

    /// hectometerpaal.lrvdlinden.app/beheer/#push of lrbeheer://hectometerpaal/push
    func openLink(_ url: URL) {
        if url.host?.lowercased() == "stats.lrvdlinden.app" {
            requested = .stats
            StatsAuth.shared.openLink(url)
            return
        }
        let target = url.scheme?.lowercased() == "lrbeheer" ? url.path : (url.fragment ?? "")
        switch target.split(separator: "/").first?.lowercased() {
        case "push", "apps": requested = .push
        case "site", "bronnen": requested = .site
        case let s?:
            requested = .stats
            StatsAuth.shared.open(app: "hectometerpaal", section: s)
        case nil: break
        }
    }

    private func change(_ path: String, _ body: [String: Any]) async {
        guard isSignedIn, !busy else { return }
        busy = true
        defer { busy = false }
        do { data = try await request(path, body); error = nil } catch { fail(error) }
    }

    private func fail(_ e: Error) {
        if e is CancellationError { return }
        if case LaadvrijStore.Failure.unauthorized = e { return } // het inlogscherm staat er al
        error = e.localizedDescription
    }

    private func request(_ path: String, _ body: [String: Any]? = nil, auth: Bool = true) async throws -> LaadvrijJSON {
        guard let url = URL(string: "\(Self.api)/\(path)") else { throw LaadvrijStore.Failure.network }
        var req = URLRequest(url: url, timeoutInterval: 60)
        req.httpMethod = body == nil ? "GET" : "POST"
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.httpShouldHandleCookies = false
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let token = auth ? session?.token : nil
        if let token { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if let body { req.httpBody = try JSONSerialization.data(withJSONObject: body) }
        let d: Data, r: URLResponse
        do { (d, r) = try await URLSession.shared.data(for: req) } catch {
            if error is CancellationError || (error as? URLError)?.code == .cancelled { throw CancellationError() }
            throw LaadvrijStore.Failure.network
        }
        let status = (r as? HTTPURLResponse)?.statusCode ?? 0, json = LaadvrijJSON(data: d)
        switch status {
        case 200..<300:
            guard let json else { throw LaadvrijStore.Failure.decode }
            return json
        case 401:
            if auth, let token, token == session?.token { signOut() }
            throw LaadvrijStore.Failure.unauthorized
        case 429: throw LaadvrijStore.Failure.tooMany
        default: throw LaadvrijStore.Failure.server(status, json?["fout"].string)
        }
    }
}
