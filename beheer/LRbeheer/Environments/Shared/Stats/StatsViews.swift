import Charts
import SwiftUI

/// Statistieken van de apps van een omgeving (stats.lrvdlinden.app): App Store, Android, updates, reviews, TestFlight en
/// weekoverzicht. Met een app-kiezer als de omgeving meer apps heeft (Pasr en Pasr Zakelijk; LRvdLinden toont alle apps).
/// `onClose` gezet = als blad geopend vanuit de omgevingsbalk.
struct StatsSection: View {
    let env: BeheerEnvironment
    var onClose: (() -> Void)?
    @State private var auth = StatsAuth.shared
    @State private var selected: String?

    private var apps: [StatsApp] { StatsApp.apps(for: env) }

    var body: some View {
        let id = selected ?? apps.first?.id ?? "weekdot"
        Group {
            if auth.isSignedIn {
                StatsMain(store: StatsStore.store(id), apps: apps, selected: Binding(get: { id }, set: { selected = $0 }), onClose: onClose)
                    .id(id)
            } else {
                NavigationStack {
                    StatsLoginView(tint: StatsApp.find(id)?.tint ?? Theme.accent)
                        .toolbar {
                            if let onClose { ToolbarItem(placement: .cancellationAction) { Button("Sluiten", action: onClose) } }
                        }
                }
            }
        }
        .background(Theme.bg.ignoresSafeArea())
        .onAppear { takeRequest() }
        .onChange(of: auth.requestedApp) { _, _ in takeRequest() }
    }

    private func takeRequest() {
        if let r = auth.requestedApp, apps.contains(where: { $0.id == r }) {
            selected = r
            auth.requestedApp = nil
        }
    }
}

enum StatsPalette {
    static let brand = Color(rgb: 0xE8352F)
    static let iPhone = Color(rgb: 0xE8352F)
    static let iPad = Color(rgb: 0xF59E0B)
    static let mac = Color(rgb: 0x3B82F6)
    static let watch = Color(rgb: 0x16A34A)
    static let android = Color(rgb: 0x14B8A6)
    static let other = Color(rgb: 0x9CA3AF)
    static let versions: [Color] = [Color(rgb: 0xE8352F), Color(rgb: 0x3B82F6), Color(rgb: 0xF59E0B), Color(rgb: 0x14B8A6), Color(rgb: 0x8B5CF6), Color(rgb: 0x9CA3AF)]

    static func color(_ platform: String) -> Color {
        switch platform {
        case "ios": iPhone
        case "ipados": iPad
        case "macos": mac
        case "watchos": watch
        case "android": android
        default: other
        }
    }
}

// MARK: hoofdscherm met onderdelen

struct StatsMain: View {
    @Bindable var store: StatsStore
    var apps: [StatsApp] = []
    @Binding var selected: String
    var onClose: (() -> Void)?
    @State private var section: Section = .overview
    @State private var confirmSignOut = false
    @State private var showNotifications = false
    @Environment(\.openURL) private var openURL

    enum Section: String, CaseIterable, Identifiable {
        case overview, appStore, android, website, updates, feedback, reviews, testflight, report
        var id: String { rawValue }
        var title: LocalizedStringKey {
            switch self {
            case .overview: "Overzicht"
            case .appStore: "App Store"
            case .android: "Android"
            case .website: "Website"
            case .updates: "Updates"
            case .feedback: "Feedback"
            case .reviews: "Reviews"
            case .testflight: "TestFlight"
            case .report: "Weekoverzicht"
            }
        }
        var symbol: String {
            switch self {
            case .overview: "square.grid.2x2"
            case .appStore: "apple.logo"
            case .android: "arrow.down.app"
            case .website: "globe"
            case .updates: "bell.badge"
            case .feedback: "exclamationmark.bubble"
            case .reviews: "star"
            case .testflight: "airplane"
            case .report: "calendar.badge.clock"
            }
        }
    }

    private var brand: Color { store.app.tint }

    /// Android alleen voor apps met een Android-versie; Website alleen als er paginaweergaven of kliks binnenkomen.
    private var sections: [Section] {
        Section.allCases.filter { s in
            switch s {
            case .android: store.app.android
            case .website: (store.extras?.website?.views ?? 0) > 0 || (store.overview?.clicks.total ?? 0) > 0
            default: true
            }
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if apps.count > 1 {
                        // Eigen label: een Picker in menustijl toont het app-icoon op ware grootte.
                        Menu {
                            Picker("App", selection: $selected) {
                                ForEach(apps) { a in Text(verbatim: a.name).tag(a.id) }
                            }
                            .pickerStyle(.inline)
                        } label: {
                            HStack(spacing: 10) {
                                store.app.icon(size: 32)
                                Text(verbatim: store.app.name).font(.headline).foregroundStyle(Color.primary)
                                Image(systemName: "chevron.up.chevron.down").font(.caption.weight(.semibold)).foregroundStyle(brand)
                            }
                            .padding(.vertical, 6).padding(.leading, 6).padding(.trailing, 12)
                            .background(Color.secondary.opacity(0.12), in: Capsule())
                            .contentShape(Capsule())
                        }
                        .accessibilityLabel(Text("App"))
                        .accessibilityValue(Text(verbatim: store.app.name))
                    }
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(sections) { s in
                                Button { section = s } label: {
                                    HStack(spacing: 5) {
                                        Label(s.title, systemImage: s.symbol)
                                        if let n = badge(s), n > 0 {
                                            Text(verbatim: "\(n)").font(.caption2.bold()).padding(.horizontal, 5).padding(.vertical, 1)
                                                .background(section == s ? Color.white.opacity(0.3) : brand.opacity(0.2), in: Capsule())
                                        }
                                    }
                                    .font(.subheadline.weight(.semibold))
                                    .padding(.horizontal, 12).padding(.vertical, 7)
                                    .foregroundStyle(section == s ? Color.white : Color.primary)
                                    .background(section == s ? brand : Color.secondary.opacity(0.12), in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    if let e = store.error {
                        Label(e, systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote).foregroundStyle(Theme.bad)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .lrCard()
                    }

                    if let o = store.overview {
                        switch section {
                        case .overview:
                            if let x = store.extras { StatsCountsTiles(extras: x) }
                            StatsOverviewView(overview: o, app: store.app)
                            if let x = store.extras { StatsAdoptionCard(extras: x) }
                        case .appStore:
                            StatsAppStoreView(overview: o)
                            if let x = store.extras { StatsAppleVersionsCard(extras: x) }
                        case .android:
                            StatsAndroidView(store: store, overview: o, site: store.app.siteHost)
                            if o.android.versionCode > 0 { StatsAndroidMinimumCard(store: store, current: o.android) }
                        case .website:
                            if let w = store.extras?.website { StatsPageviewsCard(website: w) }
                            StatsWebsiteView(overview: o)
                        case .updates:
                            if let d = store.extras?.delivery { StatsDeliveryCard(delivery: d) }
                            StatsUpdatesView(store: store)
                        case .feedback: StatsFeedbackView(store: store)
                        case .reviews: StatsReviewsView(store: store)
                        case .testflight: StatsTestflightView(store: store)
                        case .report: StatsReportView(store: store)
                        }
                    } else if store.loading {
                        ProgressView().frame(maxWidth: .infinity).padding(.top, 60)
                    } else {
                        ContentUnavailableView("Nog geen gegevens", systemImage: "chart.bar",
                                               description: Text("Trek omlaag om de gegevens op te halen."))
                    }
                }
                .padding(16)
                .frame(maxWidth: 900)
                .frame(maxWidth: .infinity)
            }
            .refreshable { await store.load() }
            .background(Theme.bg)
            .navigationTitle(Text(verbatim: store.app.name))
            .toolbar { toolbar }
            .task { if store.overview == nil { await store.load() } }
            .task { _ = try? await StatsAuth.shared.registerPush() }
            .onAppear { if let r = store.requestedSection { section = r; store.requestedSection = nil } }
            .onChange(of: store.requestedSection) { _, r in if let r { section = r; store.requestedSection = nil } }
            .sheet(isPresented: $showNotifications) { StatsNotificationsView() }
            .onChange(of: store.days) { _, _ in Task { await store.load() } }
            .onChange(of: section) { _, s in if !sections.contains(s) { section = .overview } }
            .confirmationDialog("Uitloggen bij stats.lrvdlinden.app?", isPresented: $confirmSignOut, titleVisibility: .visible) {
                Button("Uitloggen", role: .destructive) { StatsAuth.shared.signOut() }
            }
        }
    }

    private func badge(_ s: Section) -> Int? {
        switch s {
        case .feedback: store.extras?.counts?.openFeedback
        case .reviews: store.extras?.counts?.unansweredReviews
        default: nil
        }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        if let onClose {
            ToolbarItem(placement: .cancellationAction) { Button("Klaar", action: onClose) }
        }
        ToolbarItem(placement: .primaryAction) {
            Button { Task { await store.load() } } label: { Label("Vernieuwen", systemImage: "arrow.clockwise") }
                .disabled(store.loading)
        }
        ToolbarItem(placement: .secondaryAction) {
            Menu {
                Picker("Periode", selection: $store.days) {
                    Text("7 dagen").tag(7)
                    Text("30 dagen").tag(30)
                    Text("90 dagen").tag(90)
                    Text("365 dagen").tag(365)
                }
                Divider()
                Button { Task { await store.syncNow() } } label: { Label("Nu ophalen uit App Store Connect", systemImage: "arrow.down.circle") }
                Button { showNotifications = true } label: { Label("Meldingen", systemImage: "bell.badge") }
                Button { openURL(URL(string: "https://stats.lrvdlinden.app/#\(store.app.id)") ?? StatsStore.web) } label: { Label("Web-beheer openen", systemImage: "safari") }
                if let site = URL(string: store.app.site) {
                    Button { openURL(site) } label: { Label(store.app.siteHost, systemImage: "globe") }
                }
                Divider()
                Button(role: .destructive) { confirmSignOut = true } label: { Label("Uitloggen", systemImage: "rectangle.portrait.and.arrow.right") }
            } label: { Label("Meer", systemImage: "ellipsis.circle") }
        }
    }
}

// MARK: overzicht

struct StatsOverviewView: View {
    let overview: StatsOverview
    let app: StatsApp

    var body: some View {
        let t = overview.totals
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
            BekendrTile(title: "Downloads (App Store)", value: t.appleDownloads, symbol: "arrow.down.circle.fill", color: app.tint,
                        note: "\(t.appleUpdates) updates")
            if app.android {
                BekendrTile(title: "Android-kliks", value: t.androidClicks, symbol: "hand.tap.fill", color: StatsPalette.android,
                            note: LocalizedStringKey(app.siteHost))
                BekendrTile(title: "Android actief", value: t.androidActive30, symbol: "iphone.gen3", color: StatsPalette.android,
                            note: "\(t.androidActive7) in 7 dagen")
            }
            BekendrTile(title: "Update-meldingen", value: t.appleDevices, symbol: "bell.badge.fill", color: StatsPalette.mac,
                        note: "iPhone, iPad en Mac")
        }

        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Downloads per platform").font(Theme.display(.headline))
                Spacer()
                Text("\(overview.days) dagen").font(.caption).foregroundStyle(.secondary)
            }
            ForEach(overview.platforms.filter { app.android || $0.platform != "android" }) { p in
                LabeledContent {
                    Text(p.downloads.formatted()).monospacedDigit()
                } label: {
                    Label {
                        Text(verbatim: StatsOverview.platformName(p.platform))
                    } icon: {
                        Circle().fill(StatsPalette.color(p.platform)).frame(width: 9, height: 9)
                    }
                }
            }
            Text("Apple: eerste downloads uit App Store Connect. Android: downloadkliks op de website.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .lrCard()

        StatsDaysChart(overview: overview, includeAndroid: app.android)

        VStack(alignment: .leading, spacing: 10) {
            Text("Versies").font(Theme.display(.headline))
            LabeledContent("iPhone en iPad (App Store)", value: overview.live["ios"]?.liveText ?? "–")
            LabeledContent("Mac (App Store)", value: overview.live["macos"]?.liveText ?? "–")
            if app.android {
                LabeledContent("Android", value: overview.android.versionCode > 0 ? "\(overview.android.versionName) (\(overview.android.versionCode))" : "–")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .lrCard()
    }
}

/// Gestapelde staven per dag: iPhone, iPad, Mac, Apple Watch, overig (en Android-kliks).
struct StatsDaysChart: View {
    let overview: StatsOverview
    var includeAndroid = false

    private struct Point: Identifiable {
        let id = UUID()
        let date: Date
        let series: String
        let value: Int
    }

    private var points: [Point] {
        overview.perDay.flatMap { d in
            var p = [Point(date: d.date, series: "iPhone", value: d.ios), Point(date: d.date, series: "iPad", value: d.ipados),
                     Point(date: d.date, series: "Mac", value: d.macos), Point(date: d.date, series: "Apple Watch", value: d.watchos),
                     Point(date: d.date, series: String(localized: "Overig"), value: d.other)]
            if includeAndroid { p.append(Point(date: d.date, series: "Android", value: d.androidClicks)) }
            return p
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Downloads per dag").font(Theme.display(.headline))
                Spacer()
                Text("\(overview.days) dagen").font(.caption).foregroundStyle(.secondary)
            }
            if points.allSatisfy({ $0.value == 0 }) {
                Text("Nog geen downloads in deze periode. Apple komt een dag later binnen.")
                    .font(.footnote).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 100)
            } else {
                Chart(points) { p in
                    BarMark(x: .value("Dag", p.date, unit: .day), y: .value("Downloads", p.value))
                        .foregroundStyle(by: .value("Platform", p.series))
                }
                .chartForegroundStyleScale([
                    "iPhone": StatsPalette.iPhone, "iPad": StatsPalette.iPad, "Mac": StatsPalette.mac,
                    "Apple Watch": StatsPalette.watch, String(localized: "Overig"): StatsPalette.other, "Android": StatsPalette.android,
                ])
                .chartLegend(position: .bottom)
                .frame(height: 220)
            }
            if let d = overview.status.salesLastDay.flatMap({ BekendrStats.dayFormatter.date(from: $0) }) {
                Text("Laatste dag van App Store Connect: \(d.formatted(date: .abbreviated, time: .omitted))")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .lrCard()
    }
}

// MARK: App Store

struct StatsAppStoreView: View {
    let overview: StatsOverview

    var body: some View {
        let t = overview.totals
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
            BekendrTile(title: "Downloads", value: t.appleDownloads, symbol: "arrow.down.circle.fill", color: StatsPalette.brand, note: "App Store Connect")
            BekendrTile(title: "Updates", value: t.appleUpdates, symbol: "arrow.triangle.2.circlepath", color: StatsPalette.mac)
            BekendrTile(title: "Opnieuw gedownload", value: t.appleRedownloads, symbol: "arrow.uturn.down.circle", color: .secondary)
        }
        StatsDaysChart(overview: overview)

        VStack(alignment: .leading, spacing: 10) {
            Text("Per versie").font(Theme.display(.headline))
            if overview.appleVersions.isEmpty { Text("Nog geen gegevens.").font(.subheadline).foregroundStyle(.secondary) }
            ForEach(overview.appleVersions) { v in
                LabeledContent(v.version) {
                    Text("\(v.downloads) downloads · \(v.updates) updates").monospacedDigit()
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .lrCard()

        VStack(alignment: .leading, spacing: 10) {
            Text("Landen").font(Theme.display(.headline))
            if overview.countries.isEmpty { Text("Nog geen gegevens.").font(.subheadline).foregroundStyle(.secondary) }
            ForEach(overview.countries) { c in
                LabeledContent(Locale.current.localizedString(forRegionCode: c.country) ?? c.country, value: c.downloads.formatted())
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .lrCard()
    }
}

// MARK: Android

struct StatsAndroidView: View {
    let store: StatsStore
    let overview: StatsOverview
    var site = ""
    @State private var draft = StatsAndroidRelease(versionName: "", versionCode: 1, url: "", notes: .init(nl: "", en: ""))
    @State private var busy = false
    @State private var message: String?

    var body: some View {
        let t = overview.totals
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
            BekendrTile(title: "Android-kliks", value: t.androidClicks, symbol: "hand.tap.fill", color: StatsPalette.android, note: LocalizedStringKey(site))
            BekendrTile(title: "Actief (7 dagen)", value: t.androidActive7, symbol: "iphone.gen3", color: StatsPalette.android)
            BekendrTile(title: "Actief (30 dagen)", value: t.androidActive30, symbol: "iphone.gen3", color: .secondary)
            BekendrTile(title: "Installaties", value: t.androidInstalls, symbol: "square.stack.3d.up", color: .secondary, note: "Die zich ooit meldden")
        }

        let versions = Array(Set(overview.androidVersionDays.map(\.versionName))).sorted()
        VStack(alignment: .leading, spacing: 10) {
            Text("Actieve installaties per dag").font(Theme.display(.headline))
            if overview.androidVersionDays.isEmpty {
                Text("Nog geen Android-installaties gemeld.").font(.footnote).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 80)
            } else {
                Chart(overview.androidVersionDays) { d in
                    BarMark(x: .value("Dag", d.date, unit: .day), y: .value("Installaties", d.n))
                        .foregroundStyle(by: .value("Versie", d.versionName))
                }
                .chartForegroundStyleScale(domain: versions, range: versions.indices.map { StatsPalette.versions[$0 % StatsPalette.versions.count] })
                .chartLegend(position: .bottom)
                .frame(height: 200)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .lrCard()

        VStack(alignment: .leading, spacing: 10) {
            Text("Per versie").font(Theme.display(.headline))
            ForEach(overview.androidVersions) { v in
                LabeledContent("\(v.versionName) (\(v.versionCode.map(String.init) ?? "?"))") {
                    Text("\(v.active7) · \(v.active30) · \(v.installs)").monospacedDigit()
                }
            }
            Text("Actief 7 dagen · actief 30 dagen · totaal").font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .lrCard()

        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Huidige Android-versie").font(Theme.display(.headline))
                Spacer()
                Text(verbatim: overview.android.source ?? "").font(.caption).foregroundStyle(.secondary)
            }
            Text("Android-gebruikers krijgen een melding met downloadlink zodra deze versionCode hoger is dan die van hun app. Heeft android.json op de website een hogere versionCode, dan wint die.")
                .font(.footnote).foregroundStyle(.secondary)
            TextField("versionName", text: $draft.versionName)
            TextField("versionCode", value: $draft.versionCode, format: .number)
            TextField("URL", text: $draft.url)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
            TextField("Notities (NL)", text: Binding(get: { draft.notes?.nl ?? "" }, set: { draft.notes = .init(nl: $0, en: draft.notes?.en ?? "") }), axis: .vertical)
            TextField("Notities (EN)", text: Binding(get: { draft.notes?.en ?? "" }, set: { draft.notes = .init(nl: draft.notes?.nl ?? "", en: $0) }), axis: .vertical)
            if let message { Text(message).font(.footnote).foregroundStyle(.secondary) }
            HStack {
                Button {
                    busy = true
                    Task {
                        defer { busy = false }
                        do { try await store.saveAndroid(draft); message = String(localized: "Opgeslagen") }
                        catch { message = error.localizedDescription }
                    }
                } label: { Text("Opslaan").bold() }
                .buttonStyle(.borderedProminent).tint(store.app.tint)
                .disabled(busy || draft.versionName.isEmpty || draft.versionCode < 1 || draft.url.isEmpty)
                Button("Volg android.json") { Task { await store.followAndroidJSON() } }
                    .buttonStyle(.bordered)
            }
        }
        .textFieldStyle(.roundedBorder)
        .frame(maxWidth: .infinity, alignment: .leading)
        .lrCard()
        .onAppear { draft = overview.android }
    }
}

// MARK: website

struct StatsWebsiteView: View {
    let overview: StatsOverview

    private struct Point: Identifiable { let id = UUID(); let date: Date; let value: Int }

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
            ForEach(overview.clicks.perPlatform.sorted { $0.value > $1.value }, id: \.key) { k, v in
                BekendrTile(title: LocalizedStringKey(StatsOverview.platformName(k)), value: v, symbol: "hand.tap.fill",
                            color: StatsPalette.color(k), note: "Downloadkliks")
            }
        }
        VStack(alignment: .leading, spacing: 10) {
            Text("Android-downloadkliks per dag").font(Theme.display(.headline))
            Chart(overview.perDay.map { Point(date: $0.date, value: $0.androidClicks) }) { p in
                BarMark(x: .value("Dag", p.date, unit: .day), y: .value("Kliks", p.value)).foregroundStyle(StatsPalette.android)
            }
            .frame(height: 160)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .lrCard()
        VStack(alignment: .leading, spacing: 10) {
            Text("Pagina's").font(Theme.display(.headline))
            if overview.clicks.perPage.isEmpty { Text("Nog geen kliks.").font(.subheadline).foregroundStyle(.secondary) }
            ForEach(overview.clicks.perPage) { p in
                LabeledContent {
                    Text(p.n.formatted()).monospacedDigit()
                } label: {
                    Text(verbatim: "\(p.page) · \(p.lang) · \(StatsOverview.platformName(p.platform))")
                }
            }
            Text("Geen cookies en geen IP-adressen.").font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .lrCard()
    }
}

// MARK: update-meldingen (Apple)

struct StatsUpdatesView: View {
    let store: StatsStore
    @State private var confirm: String?
    @State private var message: String?

    var body: some View {
        if let a = store.apple {
            VStack(alignment: .leading, spacing: 10) {
                Text("Zo werkt het").font(Theme.display(.headline))
                Text("Elke 15 minuten vraagt de server App Store Connect naar de live versie van iOS en macOS, elk apart. Zodra een nieuwe versie READY_FOR_SALE is, krijgen de apparaten van dat platform met een oudere build één melding die de App Store opent.")
                    .font(.footnote).foregroundStyle(.secondary)
                Toggle("Automatisch versturen", isOn: Binding(get: { a.autoPush }, set: { on in Task { await store.setAutoPush(on) } }))
                LabeledContent("Pushmeldingen (APNs)") { StatsFlag(ok: a.apns) }
                LabeledContent("App Store Connect") { StatsFlag(ok: a.appStoreConnect) }
                if a.queued > 0 { LabeledContent("In de wachtrij", value: a.queued.formatted()) }
                Button { Task { await store.checkNow() } } label: { Label("Nu controleren", systemImage: "arrow.clockwise") }
                    .buttonStyle(.bordered)
                if let message { Text(message).font(.footnote).foregroundStyle(.secondary) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .lrCard()

            ForEach([("ios", String(localized: "iPhone en iPad")), ("macos", "Mac")], id: \.0) { pf, name in
                let l = a.live[pf]
                VStack(alignment: .leading, spacing: 8) {
                    Text(verbatim: name).font(Theme.display(.headline))
                    LabeledContent("Live in de App Store", value: l?.liveText ?? "–")
                    LabeledContent("Laatst gemeld", value: l?.pushed ?? "–")
                    if let p = l?.pending {
                        LabeledContent("Wacht op versturen") { Text(p).foregroundStyle(Theme.build) }
                    }
                    ForEach(l?.live?.states ?? []) { s in
                        Text(verbatim: "\(s.version): \(s.state)").font(.caption).foregroundStyle(.secondary)
                    }
                    Button("Versturen naar \(name)") { confirm = pf }
                        .buttonStyle(.bordered)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .lrCard()
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Meldingen").font(Theme.display(.headline))
                if a.runs.isEmpty { Text("Nog geen meldingen verstuurd.").font(.subheadline).foregroundStyle(.secondary) }
                ForEach(a.runs) { r in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: "\(r.platform == "macos" ? "Mac" : "iPhone/iPad") \(r.version)\(r.build.map { " (\($0))" } ?? "") · \(r.kind)")
                            .font(.subheadline.weight(.semibold))
                        Text("\(r.ok) van \(r.recipients) afgeleverd, \(r.failed) mislukt · \(r.date.formatted(date: .abbreviated, time: .shortened))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .lrCard()

            VStack(alignment: .leading, spacing: 8) {
                Text("Apparaten").font(Theme.display(.headline))
                Text(verbatim: a.counts.map { "\(StatsOverview.platformName($0.platform)) (\($0.env)): \($0.n)" }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
                ForEach(a.devices.prefix(25)) { d in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: "\(StatsOverview.platformName(d.platform)) \(d.version ?? "?") (\(d.build.map(String.init) ?? "?"))")
                                .font(.subheadline)
                            Text(verbatim: "…\(d.tokenEnd) · \(d.env) · \(d.locale ?? "")").font(.caption.monospaced()).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(d.lastSeenDate, format: .relative(presentation: .named)).font(.caption).foregroundStyle(.secondary)
                        Button("Test") {
                            Task {
                                do {
                                    let r = try await store.test(tokenEnd: d.tokenEnd)
                                    message = r.ok ? String(localized: "Testmelding verstuurd.") : "\(r.status) \(r.reason ?? "")"
                                } catch { message = error.localizedDescription }
                            }
                        }
                        .buttonStyle(.bordered).controlSize(.small)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .lrCard()

            VStack(alignment: .leading, spacing: 6) {
                Text("Antwoord van Apple").font(Theme.display(.headline))
                ForEach(a.log.prefix(30)) { l in
                    HStack {
                        Text(verbatim: "…\(l.tokenEnd ?? "") · \(l.env ?? "")").font(.caption.monospaced())
                        Spacer()
                        Text(verbatim: "\(l.status.map(String.init) ?? "–") \(l.reason ?? "")").font(.caption)
                            .foregroundStyle(l.ok ? Theme.good : Theme.bad)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .lrCard()
            .confirmationDialog("Update-melding versturen?", isPresented: Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } }),
                                titleVisibility: .visible) {
                Button("Versturen") {
                    guard let pf = confirm else { return }
                    Task {
                        do {
                            let r = try await store.send(platform: pf)
                            message = String(format: String(localized: "Verstuurd naar %lld apparaten."), r.run.recipients)
                        } catch { message = error.localizedDescription }
                    }
                }
            } message: {
                Text("Alleen apparaten met een oudere build krijgen de melding.")
            }
        } else {
            ProgressView().frame(maxWidth: .infinity).padding(.top, 40)
        }
    }
}

struct StatsFlag: View {
    let ok: Bool
    var body: some View {
        Image(systemName: ok ? "checkmark.circle.fill" : "xmark.octagon.fill")
            .foregroundStyle(ok ? Theme.good : Theme.bad)
            .accessibilityLabel(ok ? Text("In orde") : Text("Niet ingesteld"))
    }
}

// MARK: inloggen

struct StatsLoginView: View {
    var tint: Color = Theme.accent
    @State private var user = ""
    @State private var password = ""
    @State private var busy = false
    @State private var error: String?
    @FocusState private var focus: Field?
    private enum Field { case user, password }

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                Image(systemName: "chart.bar.xaxis")
                    .font(.system(size: 40, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 84, height: 84)
                    .background(tint.gradient, in: RoundedRectangle(cornerRadius: 84 * 0.2237, style: .continuous))
                    .padding(.top, 40)
                    .accessibilityHidden(true)
                VStack(spacing: 6) {
                    Text("Statistieken").font(Theme.display(.title2))
                    Text(verbatim: "stats.lrvdlinden.app").font(.subheadline).foregroundStyle(.secondary)
                }
                VStack(spacing: 12) {
                    TextField("Gebruikersnaam", text: $user)
                        .textContentType(.username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focus, equals: .user)
                        .submitLabel(.next)
                        .onSubmit { focus = .password }
                    SecureField("Wachtwoord", text: $password)
                        .textContentType(.password)
                        .focused($focus, equals: .password)
                        .submitLabel(.go)
                        .onSubmit(signIn)
                }
                .textFieldStyle(.roundedBorder)
                if let error {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote).foregroundStyle(Theme.bad)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                Button(action: signIn) {
                    HStack {
                        if busy { ProgressView().tint(.white) }
                        Text("Inloggen").bold()
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .tint(tint)
                .disabled(busy || user.isEmpty || password.isEmpty)
                Text("De gedeelde beheer-inlog, voor de statistieken van al je apps. Je sessie (30 dagen) wordt alleen op dit apparaat bewaard, in de sleutelhanger.")
                    .font(.footnote).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(24)
            .frame(maxWidth: 440)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .sensoryFeedback(.error, trigger: error)
    }

    private func signIn() {
        guard !busy, !user.isEmpty, !password.isEmpty else { return }
        busy = true
        error = nil
        Task {
            defer { busy = false }
            do {
                try await StatsAuth.shared.signIn(user: user.trimmingCharacters(in: .whitespaces), password: password)
                password = ""
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}
