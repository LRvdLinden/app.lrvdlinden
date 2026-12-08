import Charts
import SwiftUI
import UIKit
import UserNotifications

// Uitbreidingen 1.1 van het Weekdot-beheer (zelfde als beheer.weekdot.com):
// overstap naar de nieuwste versie, aflevering van update-meldingen, TestFlight-feedback en crashes, reviews met
// antwoord, TestFlight-overzicht, meldingen voor de beheerder, Android-minimumversie, paginaweergaven, weekoverzicht en
// CSV-export. Deze map is dezelfde code als `beheer/apple/WeekBeheer/Weekdot/` in LRvdLinden/weekdot.

// MARK: modellen

struct WeekdotAdoption: Decodable {
    struct Version: Decodable, Identifiable {
        let version: String?
        let build: Int?
        let active30: Int
        let active7: Int
        var id: String { "\(version ?? "?")|\(build ?? 0)" }
    }
    let latest: String?
    let build: Int?
    let active: Int
    let onLatest: Int
    let share: Double?
    let versions: [Version]?
}

struct WeekdotDelivery: Decodable {
    struct Reason: Decodable, Identifiable { let reason: String; let n: Int; var id: String { reason } }
    let ok: Int
    let failed: Int
    let reasons: [Reason]
    let disabled: Int
    let cleaned: Int
    /// Stille push (elk uur) naar Apple-apparaten die aan Homey gekoppeld zijn (beheer 1.1.1).
    struct Homey: Decodable { let devices: Int; let lastRun: Double?; let lastOk: Int; let lastFailed: Int }
    let homey: Homey?
}

struct WeekdotWebsite: Decodable {
    struct Day: Decodable, Identifiable {
        let day: String
        let views: Int
        var id: String { day }
        var date: Date { WeekdotDates.day.date(from: day) ?? .distantPast }
    }
    struct Page: Decodable, Identifiable { let page: String; let views: Int; let clicks: Int; let rate: Double; var id: String { page } }
    struct Ref: Decodable, Identifiable { let ref: String?; let views: Int; var id: String { ref ?? "-" } }
    struct Lang: Decodable, Identifiable { let lang: String; let views: Int; var id: String { lang } }
    let views: Int
    let perDay: [Day]
    let pages: [Page]
    let referrers: [Ref]
    let languages: [Lang]
}

struct WeekdotRating: Decodable, Identifiable {
    let country: String
    let average: Double
    let count: Int
    var id: String { country }
}

struct WeekdotCounts: Decodable {
    let openFeedback: Int
    let unansweredReviews: Int
    let ratings: [WeekdotRating]
}

struct WeekdotExtras: Decodable {
    let adoption: [String: WeekdotAdoption]?
    let delivery: WeekdotDelivery?
    let website: WeekdotWebsite?
    let counts: WeekdotCounts?
}

struct WeekdotFeedbackList: Decodable {
    struct Shot: Decodable, Identifiable { let url: String; let w: Int?; let h: Int?; var id: String { url } }
    struct Item: Decodable, Identifiable {
        let id: String
        let kind: String
        let created: Double
        let comment: String?
        let email: String?
        let device: String?
        let os: String?
        let platform: String?
        let build: String?
        let shots: [Shot]
        let handled: Bool
        var date: Date { Date(timeIntervalSince1970: created) }
    }
    let items: [Item]
    let open: Int
    let lastSync: Double?
    let error: String?
}

struct WeekdotReviewList: Decodable {
    struct Response: Decodable { let id: String; let body: String?; let state: String? }
    struct Item: Decodable, Identifiable {
        let id: String
        let created: Double
        let rating: Int
        let title: String?
        let body: String?
        let nickname: String?
        let territory: String?
        let response: Response?
        var date: Date { Date(timeIntervalSince1970: created) }
    }
    let items: [Item]
    let distribution: [String: Int]
    let ratings: [WeekdotRating]
    let unanswered: Int
    let lastSync: Double?
}

struct WeekdotTestflight: Decodable {
    struct Build: Decodable, Identifiable {
        let version: String?
        let platform: String?
        let build: String?
        let uploaded: Double?
        let expired: Bool
        let daysLeft: Int?
        let processing: String?
        let external: String?
        var id: String { "\(platform ?? "")|\(build ?? "")" }
    }
    struct Group: Decodable, Identifiable {
        let name: String
        let isInternal: Bool
        let publicLink: String?
        var id: String { name }
        enum CodingKeys: String, CodingKey { case name, isInternal = "internal", publicLink }
    }
    let builds: [Build]?
    let testers: Int?
    let groups: [Group]?
    let error: String?
}

struct WeekdotReport: Decodable {
    struct Numbers: Decodable {
        let from: String, to: String
        let appleDownloads, appleUpdates, androidClicks, androidNew, pageviews, reviews, feedback: Int
    }
    struct Week: Decodable, Identifiable {
        let week: String
        let current: Numbers
        let previous: Numbers
        let openFeedback: Int
        let unanswered: Int
        var id: String { week }
    }
    let current: Week
    let history: [Week]
    let email: Bool
}

struct WeekdotNotice: Decodable, Identifiable {
    let at: Double
    let kind: String
    let title: String?
    let body: String?
    let sent: Int
    let failed: Int
    var id: String { "\(at)|\(kind)|\(title ?? "")" }
}

struct WeekdotAndroidExtra: Decodable {
    struct Texts: Decodable { var nl: String; var en: String }
    struct Notes: Decodable { var versionCode: Int; var nl: String; var en: String }
    var minVersionCode: Int
    var urgent: Texts?
    var notes: Notes?
}

enum WeekdotDates {
    static let day: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "Europe/Amsterdam")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()
}

/// Soorten meldingen voor de beheerder (zelfde namen als de server).
enum WeekdotNoticeKind: String, CaseIterable, Identifiable {
    case feedback, review, live, android, error, report
    var id: String { rawValue }
    var title: LocalizedStringKey {
        switch self {
        case .feedback: "TestFlight-feedback en crashes"
        case .review: "Nieuwe reviews"
        case .live: "Versie live in de App Store"
        case .android: "Nieuwe Android-versie online"
        case .error: "Fouten en verlopende builds"
        case .report: "Weekoverzicht (maandag)"
        }
    }
    var symbol: String {
        switch self {
        case .feedback: "exclamationmark.bubble"
        case .review: "star"
        case .live: "checkmark.seal"
        case .android: "arrow.down.app"
        case .error: "exclamationmark.triangle"
        case .report: "calendar.badge.clock"
        }
    }
}

// MARK: acties (zelfde API als het web-beheer)

extension WeekdotStore {
    func loadExtras() async {
        guard isSignedIn else { return }
        do { extras = try await get("/beheer/overview?days=\(days)") } catch { /* oudere server: zonder uitbreidingen */ }
    }

    func loadFeedback(sync: Bool = false) async throws -> WeekdotFeedbackList {
        if sync { return try await post("/beheer/feedback/sync", [:]) }
        return try await get("/beheer/feedback")
    }
    func setHandled(_ id: String, _ handled: Bool) async throws -> WeekdotFeedbackList {
        try await post("/beheer/feedback", ["id": id, "handled": handled])
    }
    func crashLog(_ id: String) async throws -> String {
        struct Log: Decodable { let log: String }
        let l: Log = try await get("/beheer/feedback/crashlog?id=\(id.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? id)")
        return l.log
    }

    func loadReviews(sync: Bool = false) async throws -> WeekdotReviewList {
        if sync { return try await post("/beheer/reviews/sync", [:]) }
        return try await get("/beheer/reviews")
    }
    func reply(_ id: String, _ text: String) async throws -> WeekdotReviewList {
        try await post("/beheer/reviews/reply", ["id": id, "body": text])
    }
    func deleteReply(_ id: String) async throws -> WeekdotReviewList {
        try await post("/beheer/reviews/delete", ["id": id])
    }

    func loadTestflight(force: Bool = false) async throws -> WeekdotTestflight {
        try await get("/beheer/testflight" + (force ? "?force=1" : ""))
    }

    func loadReport() async throws -> WeekdotReport { try await get("/beheer/report") }
    func sendReport() async throws { _ = try await request("/beheer/report/send", method: "POST", body: [:]) }

    /// CSV-bestand in de tijdelijke map (om te delen of te bewaren).
    func export(_ type: String) async throws -> URL {
        let data = try await request("/beheer/export?type=\(type)&days=\(days)")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("weekdot-\(type)-\(WeekdotDates.day.string(from: Date())).csv")
        try data.write(to: url, options: .atomic)
        return url
    }

    func loadAndroidExtra() async -> WeekdotAndroidExtra? {
        struct Admin: Decodable { let extra: WeekdotAndroidExtra? }
        return (try? await get("/beheer/android") as Admin)?.extra
    }
    func saveAndroidExtra(min: Int, urgentNL: String, urgentEN: String, notesFor code: Int, notesNL: String, notesEN: String) async throws {
        _ = try await request("/beheer/android", method: "POST", body: [
            "minVersionCode": min, "urgent": ["nl": urgentNL, "en": urgentEN],
            "notesFor": ["versionCode": code, "nl": notesNL, "en": notesEN],
        ])
        await load()
    }

    // MARK: meldingen voor de beheerder (eigen APNs van beheer.weekdot.com)

    private static let tokenKey = "weekdot.push.token"
    var pushToken: String? { UserDefaults.standard.string(forKey: Self.tokenKey) }

    /// APNs-token van dit apparaat (vanuit de app-delegate). Meldt het aan bij beheer.weekdot.com als je ingelogd bent.
    func didRegister(deviceToken: Data) {
        UserDefaults.standard.set(deviceToken.map { String(format: "%02x", $0) }.joined(), forKey: Self.tokenKey)
        Task { _ = try? await registerPush() }
    }

    struct PushState: Decodable { let enabled: Bool; let kinds: [String: Bool]; let notices: [WeekdotNotice] }

    @discardableResult
    func registerPush(kinds: [String: Bool]? = nil, enabled: Bool = true) async throws -> PushState? {
        guard isSignedIn, let token = pushToken else { return nil }
        var body: [String: Any] = ["token": token, "topic": Bundle.main.bundleIdentifier ?? "app.lrvdlinden.lrbeheer",
                                   "env": Self.pushSandbox ? "sandbox" : "production", "name": UIDevice.current.name, "enabled": enabled]
        if let kinds { body["kinds"] = kinds }
        return try await post("/beheer/push/register", body)
    }
    func testPush() async throws { _ = try await request("/beheer/push/test", method: "POST", body: ["kind": "report"]) }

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

    /// Link uit een melding (https://beheer.weekdot.com/#feedback): het juiste onderdeel openen.
    func openLink(_ url: URL) {
        if let f = url.fragment, let s = WeekdotMain.Section(rawValue: Self.sectionFor(f)) { requestedSection = s }
    }
    static func sectionFor(_ fragment: String) -> String {
        switch fragment {
        case "feedback": "feedback"
        case "reviews": "reviews"
        case "testflight": "testflight"
        case "report": "report"
        case "android": "android"
        case "updates": "updates"
        case "website": "website"
        default: "overview"
        }
    }
}

// MARK: overzicht-uitbreidingen

struct WeekdotAdoptionCard: View {
    let extras: WeekdotExtras

    var body: some View {
        if let a = extras.adoption {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Overstap naar de nieuwste versie").font(Theme.display(.headline))
                    Spacer()
                    Text("Actief in 30 dagen").font(.caption).foregroundStyle(.secondary)
                }
                row("iPhone en iPad", a["ios"], WeekdotPalette.iPhone)
                row("Mac", a["macos"], WeekdotPalette.mac)
                row("Android", a["android"], WeekdotPalette.android)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .lrCard()
        }
    }

    private func row(_ title: LocalizedStringKey, _ x: WeekdotAdoption?, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).bold()
                Text(verbatim: x?.latest.map { v in v + (x?.build.map { b in " (\(b))" } ?? "") } ?? "–").foregroundStyle(.secondary)
                Spacer()
                Text(verbatim: x?.share.map { "\($0.formatted(.number.precision(.fractionLength(0...1))))%" } ?? "–").bold().monospacedDigit()
                Text(verbatim: "\(x?.onLatest ?? 0)/\(x?.active ?? 0)").font(.caption).foregroundStyle(.secondary).monospacedDigit()
            }
            ProgressView(value: min(1, (x?.share ?? 0) / 100)).tint(color)
        }
    }
}

struct WeekdotCountsTiles: View {
    let extras: WeekdotExtras

    var body: some View {
        if let c = extras.counts {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                BekendrTile(title: "Open feedback", value: c.openFeedback, symbol: "exclamationmark.bubble.fill", color: WeekdotPalette.iPad, note: "TestFlight")
                BekendrTile(title: "Reviews zonder antwoord", value: c.unansweredReviews, symbol: "star.bubble.fill", color: WeekdotPalette.brand,
                            note: LocalizedStringKey(c.ratings.filter { $0.count > 0 }.map { "\($0.country) ★\($0.average.formatted(.number.precision(.fractionLength(1))))" }.joined(separator: " · ")))
                if let w = extras.website {
                    BekendrTile(title: "Paginaweergaven", value: w.views, symbol: "eye.fill", color: WeekdotPalette.mac, note: "weekdot.com")
                }
            }
        }
    }
}

// MARK: TestFlight-feedback

struct WeekdotFeedbackView: View {
    let store: WeekdotStore
    @State private var list: WeekdotFeedbackList?
    @State private var showAll = false
    @State private var logs: [String: String] = [:]
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Picker("Filter", selection: $showAll) {
                    Text("Open (\(list?.open ?? 0))").tag(false)
                    Text("Alles (\(list?.items.count ?? 0))").tag(true)
                }
                .pickerStyle(.segmented).frame(maxWidth: 280)
                Spacer()
                Button { Task { await reload(sync: true) } } label: { Label("Nu ophalen", systemImage: "arrow.down.circle") }
            }
            if let e = error ?? list?.error { Text(e).font(.footnote).foregroundStyle(Theme.bad) }
            let items = (list?.items ?? []).filter { showAll || !$0.handled }
            if items.isEmpty, list != nil {
                ContentUnavailableView("Geen open feedback", systemImage: "checkmark.bubble")
            }
            ForEach(items) { item in card(item) }
        }
        .task { await reload() }
    }

    private func card(_ f: WeekdotFeedbackList.Item) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(f.kind == "crash" ? "Crash" : "Feedback")
                    .font(.caption.bold()).padding(.horizontal, 8).padding(.vertical, 3)
                    .background((f.kind == "crash" ? Theme.bad : WeekdotPalette.android).opacity(0.15), in: Capsule())
                Text(verbatim: f.device ?? "?").bold()
                Text(verbatim: "\(f.os ?? "") · build \(f.build ?? "?")").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Text(f.date, format: .dateTime.day().month().hour().minute()).font(.caption).foregroundStyle(.secondary)
            }
            if let c = f.comment, !c.isEmpty { Text(verbatim: c).textSelection(.enabled) }
            if !f.shots.isEmpty {
                ScrollView(.horizontal) {
                    HStack {
                        ForEach(f.shots) { s in
                            if let u = URL(string: s.url) {
                                Link(destination: u) {
                                    AsyncImage(url: u) { $0.resizable().scaledToFit() } placeholder: { ProgressView() }
                                        .frame(height: 220).clipShape(RoundedRectangle(cornerRadius: 12))
                                }
                            }
                        }
                    }
                }
            }
            HStack {
                if let mail = f.email, let u = URL(string: "mailto:\(mail)?subject=Weekdot") {
                    Link(destination: u) { Label(mail, systemImage: "envelope") }.font(.footnote)
                }
                if f.kind == "crash" {
                    Button("Crashlog") {
                        Task {
                            if logs[f.id] != nil { logs[f.id] = nil; return }
                            let log = (try? await store.crashLog(f.id)) ?? "–"
                            logs[f.id] = log
                        }
                    }
                        .font(.footnote)
                }
                Spacer()
                Toggle("Afgehandeld", isOn: Binding(get: { f.handled }, set: { v in
                    Task { do { list = try await store.setHandled(f.id, v); await store.loadExtras() } catch { self.error = error.localizedDescription } }
                }))
                .fixedSize()
            }
            if let log = logs[f.id] {
                ScrollView { Text(verbatim: log).font(.caption.monospaced()).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }
                    .frame(maxHeight: 300).padding(8).background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 10))
            }
        }
        .opacity(f.handled ? 0.6 : 1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .lrCard()
    }

    private func reload(sync: Bool = false) async {
        do { list = try await store.loadFeedback(sync: sync); error = nil } catch { self.error = error.localizedDescription }
    }
}

// MARK: reviews

struct WeekdotReviewsView: View {
    let store: WeekdotStore
    @State private var list: WeekdotReviewList?
    @State private var drafts: [String: String] = [:]
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let l = list {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Sterren per land").font(Theme.display(.headline))
                        Spacer()
                        Button { Task { await reload(sync: true) } } label: { Label("Nu ophalen", systemImage: "arrow.down.circle") }
                    }
                    ForEach(l.ratings) { r in
                        LabeledContent(r.country) {
                            Text(verbatim: r.count > 0 ? "★ \(r.average.formatted(.number.precision(.fractionLength(1)))) · \(r.count)" : "–").monospacedDigit()
                        }
                    }
                    let total = max(1, l.distribution.values.reduce(0, +))
                    ForEach([5, 4, 3, 2, 1], id: \.self) { n in
                        HStack {
                            Text(verbatim: String(repeating: "★", count: n)).font(.caption).foregroundStyle(.orange).frame(width: 70, alignment: .leading)
                            ProgressView(value: Double(l.distribution["\(n)"] ?? 0) / Double(total)).tint(WeekdotPalette.brand)
                            Text(verbatim: "\(l.distribution["\(n)"] ?? 0)").font(.caption).monospacedDigit().frame(width: 30)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .lrCard()
                if let e = error { Text(e).font(.footnote).foregroundStyle(Theme.bad) }
                ForEach(l.items) { r in card(r) }
            } else {
                ProgressView().frame(maxWidth: .infinity).padding(.top, 40)
            }
        }
        .task { await reload() }
    }

    private func card(_ r: WeekdotReviewList.Item) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: String(repeating: "★", count: r.rating) + String(repeating: "☆", count: max(0, 5 - r.rating))).foregroundStyle(.orange)
                Text(verbatim: r.title ?? "").bold()
                Spacer()
                Text(verbatim: "\(r.territory ?? "") · ").font(.caption).foregroundStyle(.secondary)
                    + Text(r.date, format: .dateTime.day().month().year()).font(.caption).foregroundStyle(.secondary)
            }
            if let b = r.body { Text(verbatim: b).textSelection(.enabled) }
            if let resp = r.response {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Antwoord").font(.caption.bold()) + Text(verbatim: "  \(resp.state ?? "")").font(.caption).foregroundStyle(.secondary)
                    Text(verbatim: resp.body ?? "")
                }
                .padding(.leading, 10)
                .overlay(alignment: .leading) { Rectangle().fill(WeekdotPalette.brand).frame(width: 3) }
            }
            TextField("Antwoorden…", text: Binding(get: { drafts[r.id] ?? r.response?.body ?? "" }, set: { drafts[r.id] = $0 }), axis: .vertical)
                .lineLimit(2...8)
                .textFieldStyle(.roundedBorder)
            HStack {
                Button {
                    Task {
                        do { list = try await store.reply(r.id, drafts[r.id] ?? r.response?.body ?? ""); drafts[r.id] = nil; await store.loadExtras() }
                        catch { self.error = error.localizedDescription }
                    }
                } label: { Text("Antwoorden").bold() }
                .buttonStyle(.borderedProminent).tint(WeekdotPalette.brand)
                .disabled((drafts[r.id] ?? r.response?.body ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                if r.response != nil {
                    Button("Verwijderen", role: .destructive) {
                        Task { do { list = try await store.deleteReply(r.id) } catch { self.error = error.localizedDescription } }
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .lrCard()
    }

    private func reload(sync: Bool = false) async {
        do { list = try await store.loadReviews(sync: sync); error = nil } catch { self.error = error.localizedDescription }
    }
}

// MARK: TestFlight

struct WeekdotTestflightView: View {
    let store: WeekdotStore
    @State private var tf: WeekdotTestflight?
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let e = error ?? tf?.error { Text(e).font(.footnote).foregroundStyle(Theme.bad) }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                BekendrTile(title: "Testers", value: tf?.testers ?? 0, symbol: "person.2.fill", color: WeekdotPalette.mac, note: "TestFlight")
                BekendrTile(title: "Groepen", value: tf?.groups?.count ?? 0, symbol: "person.3.fill", color: .secondary)
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Builds").font(Theme.display(.headline))
                    Spacer()
                    Button { Task { await reload(force: true) } } label: { Label("Nu ophalen", systemImage: "arrow.down.circle") }
                }
                ForEach(tf?.builds ?? []) { b in
                    LabeledContent {
                        Text(verbatim: b.expired ? String(localized: "verlopen") : b.daysLeft.map { String(format: String(localized: "%lld dagen"), $0) } ?? "–")
                            .foregroundStyle(b.expired || (b.daysLeft ?? 99) <= 7 ? Theme.bad : .secondary)
                    } label: {
                        Text(verbatim: "\(b.version ?? "?") (\(b.build ?? "?")) · \(b.platform ?? "")")
                        Text(verbatim: [b.processing, b.external].compactMap { $0 }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .lrCard()
            VStack(alignment: .leading, spacing: 8) {
                Text("Groepen").font(Theme.display(.headline))
                ForEach(tf?.groups ?? []) { g in
                    LabeledContent {
                        if let l = g.publicLink, let u = URL(string: l) { Link(destination: u) { Text(verbatim: l).lineLimit(1) } } else { Text(verbatim: "–") }
                    } label: { Text(verbatim: g.name + (g.isInternal ? " (intern)" : "")) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .lrCard()
        }
        .task { await reload() }
    }

    private func reload(force: Bool = false) async {
        do { tf = try await store.loadTestflight(force: force); error = nil } catch { self.error = error.localizedDescription }
    }
}

// MARK: weekoverzicht en export

struct WeekdotReportView: View {
    let store: WeekdotStore
    @State private var report: WeekdotReport?
    @State private var file: URL?
    @State private var message: String?

    private let exports: [(String, LocalizedStringKey)] = [("daily", "Per dag"), ("sales", "App Store Connect"), ("android", "Android"),
                                                           ("pages", "Paginaweergaven"), ("reviews", "Reviews"), ("feedback", "TestFlight-feedback")]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let r = report {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Weekoverzicht \(r.current.week)").font(Theme.display(.headline))
                        Spacer()
                        Text(verbatim: "\(r.current.current.from) – \(r.current.current.to)").font(.caption).foregroundStyle(.secondary)
                    }
                    line("Downloads (App Store)", r.current.current.appleDownloads, r.current.previous.appleDownloads)
                    line("Updates", r.current.current.appleUpdates, r.current.previous.appleUpdates)
                    line("Android-kliks", r.current.current.androidClicks, r.current.previous.androidClicks)
                    line("Nieuwe Android-installaties", r.current.current.androidNew, r.current.previous.androidNew)
                    line("Paginaweergaven", r.current.current.pageviews, r.current.previous.pageviews)
                    line("Reviews", r.current.current.reviews, r.current.previous.reviews)
                    line("TestFlight-feedback", r.current.current.feedback, r.current.previous.feedback)
                    Text("Elke maandag vanaf 8:00 als melding.").font(.caption).foregroundStyle(.secondary)
                    Button("Nu versturen") { Task { try? await store.sendReport(); message = String(localized: "Verstuurd") } }
                        .buttonStyle(.bordered)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .lrCard()
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("Exporteren (CSV)").font(Theme.display(.headline))
                Text("Periode: \(store.days) dagen").font(.caption).foregroundStyle(.secondary)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 8)], spacing: 8) {
                    ForEach(exports, id: \.0) { e in
                        Button { Task { do { file = try await store.export(e.0) } catch { message = error.localizedDescription } } } label: {
                            Text(e.1).frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                    }
                }
                if let file { ShareLink(item: file) { Label(file.lastPathComponent, systemImage: "square.and.arrow.up") } }
                if let message { Text(message).font(.footnote).foregroundStyle(.secondary) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .lrCard()
        }
        .task { report = try? await store.loadReport() }
    }

    private func line(_ title: LocalizedStringKey, _ now: Int, _ before: Int) -> some View {
        LabeledContent(title) {
            HStack(spacing: 8) {
                Text(now.formatted()).monospacedDigit().bold()
                Text(verbatim: now == before ? "–" : (now > before ? "+" : "") + (now - before).formatted())
                    .font(.caption).monospacedDigit().foregroundStyle(now > before ? Theme.good : now < before ? Theme.bad : .secondary)
            }
        }
    }
}

// MARK: meldingen voor de beheerder

struct WeekdotNotificationsView: View {
    let store: WeekdotStore
    @Environment(\.dismiss) private var dismiss
    @State private var state: WeekdotStore.PushState?
    @State private var authorized = false
    @State private var message: String?

    var body: some View {
        NavigationStack {
            Form {
                if !authorized || store.pushToken == nil {
                    Section {
                        Button { Task { authorized = await store.enablePush() } } label: { Label("Meldingen toestaan", systemImage: "bell.badge") }
                    } footer: { Text("Weekdot-beheer stuurt meldingen naar dit apparaat via beheer.weekdot.com.") }
                }
                Section("Soorten meldingen") {
                    ForEach(WeekdotNoticeKind.allCases) { k in
                        Toggle(isOn: Binding(get: { state?.kinds[k.rawValue] ?? true }, set: { v in
                            Task { state = try? await store.registerPush(kinds: [k.rawValue: v]) }
                        })) { Label(k.title, systemImage: k.symbol) }
                    }
                }
                .disabled(store.pushToken == nil)
                Section {
                    Button("Testmelding") { Task { do { try await store.testPush(); message = String(localized: "Verstuurd") } catch { message = error.localizedDescription } } }
                        .disabled(store.pushToken == nil)
                    if let message { Text(message).foregroundStyle(.secondary) }
                }
                if let n = state?.notices, !n.isEmpty {
                    Section("Laatste meldingen") {
                        ForEach(n.prefix(20)) { x in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(verbatim: x.title ?? "").bold()
                                if let b = x.body, !b.isEmpty { Text(verbatim: b).font(.caption).foregroundStyle(.secondary) }
                                Text(Date(timeIntervalSince1970: x.at), format: .dateTime.day().month().hour().minute()).font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Meldingen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Klaar") { dismiss() } } }
            .task {
                let s = await UNUserNotificationCenter.current().notificationSettings()
                authorized = s.authorizationStatus == .authorized || s.authorizationStatus == .provisional
                if authorized { UIApplication.shared.registerForRemoteNotifications() }
                state = try? await store.registerPush()
            }
        }
    }
}

// MARK: Android-minimumversie

struct WeekdotAndroidMinimumCard: View {
    let store: WeekdotStore
    let current: WeekdotAndroidRelease
    @State private var min = 0
    @State private var urgentNL = ""
    @State private var urgentEN = ""
    @State private var notesNL = ""
    @State private var notesEN = ""
    @State private var message: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Minimumversie").font(Theme.display(.headline))
            Text("Builds onder deze versionCode krijgen een dringende update-melding (elke dag tot ze bijgewerkt zijn). 0 = uit.")
                .font(.footnote).foregroundStyle(.secondary)
            TextField("minVersionCode", value: $min, format: .number)
            TextField("Dringende tekst (NL)", text: $urgentNL, axis: .vertical)
            TextField("Dringende tekst (EN)", text: $urgentEN, axis: .vertical)
            Text("Wat is er nieuw voor build \(current.versionCode)").font(.subheadline.bold()).padding(.top, 4)
            TextField("Notities (NL)", text: $notesNL, axis: .vertical)
            TextField("Notities (EN)", text: $notesEN, axis: .vertical)
            if let message { Text(message).font(.footnote).foregroundStyle(.secondary) }
            Button {
                Task {
                    do {
                        try await store.saveAndroidExtra(min: min, urgentNL: urgentNL, urgentEN: urgentEN, notesFor: current.versionCode, notesNL: notesNL, notesEN: notesEN)
                        message = String(localized: "Opgeslagen")
                    } catch { message = error.localizedDescription }
                }
            } label: { Text("Opslaan").bold() }
            .buttonStyle(.borderedProminent).tint(WeekdotPalette.brand)
        }
        .textFieldStyle(.roundedBorder)
        .frame(maxWidth: .infinity, alignment: .leading)
        .lrCard()
        .task {
            if let x = await store.loadAndroidExtra() {
                min = x.minVersionCode
                urgentNL = x.urgent?.nl ?? ""; urgentEN = x.urgent?.en ?? ""
                if x.notes?.versionCode == current.versionCode { notesNL = x.notes?.nl ?? ""; notesEN = x.notes?.en ?? "" }
            }
        }
    }
}

// MARK: website-uitbreiding en aflevering

struct WeekdotPageviewsCard: View {
    let website: WeekdotWebsite

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Paginaweergaven").font(Theme.display(.headline))
                Spacer()
                Text(website.views.formatted()).bold().monospacedDigit()
            }
            Chart(website.perDay) { d in
                BarMark(x: .value("Dag", d.date, unit: .day), y: .value("Weergaven", d.views)).foregroundStyle(Color(rgb: 0x6366F1))
            }
            .frame(height: 160)
            Text("Pagina's en conversie").font(.subheadline.bold()).padding(.top, 4)
            ForEach(website.pages) { p in
                LabeledContent {
                    Text(verbatim: "\(p.views.formatted()) · \(p.clicks.formatted()) · \(p.rate.formatted())%").monospacedDigit()
                } label: { Text(verbatim: p.page) }
            }
            Text("Weergaven · downloadkliks · conversie").font(.caption).foregroundStyle(.secondary)
            Text("Verwijzers").font(.subheadline.bold()).padding(.top, 4)
            ForEach(website.referrers) { r in
                LabeledContent {
                    Text(r.views.formatted()).monospacedDigit()
                } label: {
                    if let ref = r.ref { Text(verbatim: ref) } else { Text("Direct") }
                }
            }
            Text("Geen cookies en geen IP-adressen; alleen de naam van de verwijzende site.").font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .lrCard()
    }
}

struct WeekdotDeliveryCard: View {
    let delivery: WeekdotDelivery

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Aflevering van update-meldingen").font(Theme.display(.headline))
                Spacer()
                Text("90 dagen").font(.caption).foregroundStyle(.secondary)
            }
            LabeledContent("Gelukt", value: delivery.ok.formatted())
            LabeledContent("Mislukt", value: delivery.failed.formatted())
            LabeledContent("Uitgeschakeld (app verwijderd)", value: delivery.disabled.formatted())
            LabeledContent("Opgeruimd na 30 dagen", value: delivery.cleaned.formatted())
            ForEach(delivery.reasons) { r in
                LabeledContent { Text(r.n.formatted()) } label: { Text(verbatim: r.reason).font(.caption).foregroundStyle(.secondary) }
            }
            if let h = delivery.homey {
                Divider()
                HStack {
                    Text("Homey-wekker").font(.subheadline.bold())
                    Spacer()
                    Text("elk uur").font(.caption).foregroundStyle(.secondary)
                }
                LabeledContent("Apparaten met Homey", value: h.devices.formatted())
                LabeledContent {
                    Text(verbatim: "\(h.lastOk.formatted()) / \(h.lastFailed.formatted())").monospacedDigit()
                } label: {
                    Text("Laatste ronde (gelukt / mislukt)")
                    if let t = h.lastRun { Text(Date(timeIntervalSince1970: t), format: .dateTime.day().month().hour().minute()).font(.caption).foregroundStyle(.secondary) }
                }
                Text("Een stille push wekt Weekdot zodat gewijzigde afspraken sneller op Homey staan.").font(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .lrCard()
    }
}

struct WeekdotAppleVersionsCard: View {
    let extras: WeekdotExtras

    var body: some View {
        if let a = extras.adoption {
            VStack(alignment: .leading, spacing: 8) {
                Text("Actieve Apple-apparaten per versie").font(Theme.display(.headline))
                ForEach(["ios", "macos"], id: \.self) { pf in
                    ForEach(a[pf]?.versions ?? []) { v in
                        LabeledContent {
                            Text(verbatim: "\(v.active7) · \(v.active30)").monospacedDigit()
                        } label: {
                            Text(verbatim: "\(pf == "ios" ? "iPhone/iPad" : "Mac") \(v.version ?? "?") (\(v.build.map(String.init) ?? "?"))")
                        }
                    }
                }
                Text("Actief 7 dagen · actief 30 dagen (apparaten met update-meldingen)").font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .lrCard()
        }
    }
}
