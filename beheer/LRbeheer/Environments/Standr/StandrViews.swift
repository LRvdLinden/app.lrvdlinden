import Charts
import SwiftUI

/// Beheeromgeving Standr: bezoekers van de website, APK-downloads en de App Store.
/// Zelfde gegevens en inlog als het web-beheer op standr.lrvdlinden.app/beheer.
struct StandrRoot: View {
    @State private var store = StandrStore.shared

    var body: some View {
        Group {
            if store.isSignedIn {
                StandrMain(store: store)
            } else {
                StandrLoginView(store: store)
            }
        }
        .background(Theme.bg.ignoresSafeArea())
    }
}

enum StandrPalette {
    static let brand = Color(light: 0x3651E8, dark: 0x8A9DFF)
    static let visitors = Color(light: 0x3651E8, dark: 0x8A9DFF)
    static let views = Color(light: 0x0E9F6E, dark: 0x34D399)
    static let apk = Color(light: 0x2E8B57, dark: 0x7ED321)
    static let appstore = Color(light: 0xE08A1E, dark: 0xF5B731)
    static let iPhone = Color(light: 0x3651E8, dark: 0x8A9DFF)
    static let iPad = Color(light: 0x14A884, dark: 0x2ED3A3)
    static let mac = Color(light: 0x7B61FF, dark: 0xA08CFF)
    static let other = Color(rgb: 0x8A97A6)
}

/// Wat de grafiek toont.
enum StandrMetric: String, CaseIterable, Identifiable {
    case visitors, views, apk, appstore
    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .visitors: "Bezoekers"
        case .views: "Paginaweergaven"
        case .apk: "APK-downloads"
        case .appstore: "App Store-klikken"
        }
    }

    var symbol: String {
        switch self {
        case .visitors: "person.2.fill"
        case .views: "doc.text.fill"
        case .apk: "arrow.down.app.fill"
        case .appstore: "apple.logo"
        }
    }

    var color: Color {
        switch self {
        case .visitors: StandrPalette.visitors
        case .views: StandrPalette.views
        case .apk: StandrPalette.apk
        case .appstore: StandrPalette.appstore
        }
    }

    func value(_ d: StandrStats.Day) -> Int {
        switch self {
        case .visitors: d.visitors
        case .views: d.views
        case .apk: d.apk
        case .appstore: d.appstore
        }
    }
}

/// Periode van de grafiek (W · M · K · J).
enum StandrRange: Int, CaseIterable, Identifiable {
    case week = 7, month = 30, quarter = 90, year = 365
    var id: Int { rawValue }
    var short: String {
        switch self {
        case .week: String(localized: "W")
        case .month: String(localized: "M")
        case .quarter: String(localized: "K")
        case .year: String(localized: "J")
        }
    }
    var label: LocalizedStringKey {
        switch self {
        case .week: "Week"
        case .month: "Maand"
        case .quarter: "Kwartaal"
        case .year: "Jaar"
        }
    }
}

// MARK: overzicht

struct StandrMain: View {
    @Bindable var store: StandrStore
    @State private var confirmSignOut = false
    @State private var section = Part.overview
    @Environment(\.openURL) private var openURL

    enum Part: Hashable { case overview, push, catalog, accounts }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Onderdeel", selection: $section) {
                    Text("Overzicht").tag(Part.overview)
                    Text("Meldingen").tag(Part.push)
                    Text("Tarieven").tag(Part.catalog)
                    Text("Accounts").tag(Part.accounts)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16).padding(.vertical, 8)
                .frame(maxWidth: 520)
                switch section {
                case .overview: overview
                case .push: StandrPushView(store: store)
                case .catalog: StandrCatalogView(store: store)
                case .accounts: StandrAccountsView(store: store)
                }
            }
            .background(Theme.bg)
            .navigationTitle("Standr")
            .toolbar { toolbar }
            .task { if store.stats == nil { await store.load() } }
            .onAppear { openAccountsIfRequested() }
            .onChange(of: store.openAccounts) { _, _ in openAccountsIfRequested() }
            .confirmationDialog("Uitloggen bij Standr?", isPresented: $confirmSignOut, titleVisibility: .visible) {
                Button("Uitloggen", role: .destructive) { store.signOut() }
            }
        }
    }

    /// Pushmelding "Nieuw Standr-account" → tab Accounts.
    private func openAccountsIfRequested() {
        guard store.openAccounts else { return }
        store.openAccounts = false
        section = .accounts
        Task { await store.loadAccounts() }
    }

    private var overview: some View {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let e = store.error {
                        Label(e, systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote).foregroundStyle(Theme.bad)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .lrCard()
                    }
                    if let s = store.stats {
                        content(s)
                    } else if store.loading {
                        ProgressView().frame(maxWidth: .infinity).padding(.top, 60)
                    } else {
                        ContentUnavailableView("Nog geen gegevens", systemImage: "chart.bar.xaxis",
                                               description: Text("Trek omlaag om de bezoekers en downloads op te halen."))
                    }
                }
                .padding(16)
                .frame(maxWidth: 900)
                .frame(maxWidth: .infinity)
            }
            .refreshable { await store.load() }
            .background(Theme.bg)
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Button {
                Task {
                    switch section {
                    case .overview: await store.load()
                    case .push: await store.loadPush()
                    case .catalog: await store.loadCatalog()
                    case .accounts: await store.loadAccounts()
                    }
                }
            } label: { Label("Vernieuwen", systemImage: "arrow.clockwise") }
                .disabled(store.loading || store.pushLoading || store.catalogLoading || store.accountsLoading)
        }
        ToolbarItem(placement: .secondaryAction) {
            Menu {
                Button { openURL(StandrStore.web) } label: { Label("Web-beheer openen", systemImage: "safari") }
                Button { openURL(StandrStore.site) } label: { Label(String("standr.lrvdlinden.app"), systemImage: "globe") }
                Button { openURL(StandrStore.android) } label: { Label("Android-pagina", systemImage: "arrow.down.app") }
                Button { openURL(StandrStore.actions) } label: { Label("Builds op GitHub", systemImage: "hammer") }
                Divider()
                Button(role: .destructive) { confirmSignOut = true } label: { Label("Uitloggen", systemImage: "rectangle.portrait.and.arrow.right") }
            } label: { Label("Meer", systemImage: "ellipsis.circle") }
        }
    }

    @ViewBuilder private func content(_ s: StandrStats) -> some View {
        let t = s.site.totals
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
            BekendrTile(title: "Bezoekers vandaag", value: t.visitors.today, symbol: StandrMetric.visitors.symbol, color: StandrPalette.visitors,
                        note: "\(t.visitors.d7.formatted()) in 7 dagen")
            BekendrTile(title: "Bezoekers 30 dagen", value: t.visitors.d30, symbol: "calendar", color: StandrPalette.visitors,
                        note: "\(t.visitors.d365.formatted()) in een jaar")
            BekendrTile(title: "Paginaweergaven", value: t.views.d30, symbol: StandrMetric.views.symbol, color: StandrPalette.views,
                        note: "30 dagen, \(t.views.today.formatted()) vandaag")
            BekendrTile(title: "APK-downloads", value: t.apk.d30, symbol: StandrMetric.apk.symbol, color: StandrPalette.apk,
                        note: "30 dagen, \(t.apk.today.formatted()) vandaag")
            BekendrTile(title: "App Store", value: s.apple.configured ? s.apple.downloads : t.appstore.d30, symbol: StandrMetric.appstore.symbol,
                        color: StandrPalette.appstore, note: s.apple.configured ? "Eerste downloads" : "Klikken op de knop (30 dagen)")
        }

        StandrInsightsCard(days: s.site.days)

        LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 12)], spacing: 12) {
            StandrListCard(title: "Populairste pagina's", note: "Paginaweergaven, 30 dagen", items: s.site.pages, label: { $0 })
            StandrListCard(title: "Verwijzers", note: "Waar bezoekers vandaan komen, 30 dagen", items: s.site.referrers, label: Self.referrer)
            StandrDevicesCard(devices: s.site.devices)
            StandrAndroidCard(apk: s.apk, totals: t.apk, pages: s.site.apkPages)
        }

        StandrAppleCard(apple: s.apple, clicks: t.appstore)

        Text("De website telt anoniem en zonder cookies: geen IP-adressen, geen volgen over dagen heen. Een bezoeker is uniek per dag.")
            .font(.caption).foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
        if let d = s.syncedDate {
            Text("App Store Connect bijgewerkt \(d.formatted(.relative(presentation: .named)))")
                .font(.caption).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
        }
    }

    static func referrer(_ key: String) -> String {
        switch key {
        case "direct": String(localized: "Direct of onbekend")
        case "google": String("Google")
        default: key
        }
    }
}

/// Grafiek in Homey Insights-stijl: meetwaarde-kiezer, kop met periode en waarde, vloeiende lijn met verloop,
/// gestippeld raster, selectie met ring-punt en periodekiezer W · M · K · J.
struct StandrInsightsCard: View {
    let days: [StandrStats.Day]
    @AppStorage("standr.metric") private var metricRaw = StandrMetric.visitors.rawValue
    @AppStorage("standr.range") private var rangeRaw = StandrRange.month.rawValue
    @State private var selected: StandrStats.Day?
    @State private var selectedDate: Date?

    private var metric: StandrMetric { StandrMetric(rawValue: metricRaw) ?? .visitors }
    private var range: StandrRange { StandrRange(rawValue: rangeRaw) ?? .month }
    private var shown: [StandrStats.Day] { Array(days.suffix(range.rawValue)) }
    private var total: Int { shown.reduce(0) { $0 + metric.value($1) } }

    private var xAxis: (component: Calendar.Component, count: Int, format: Date.FormatStyle) {
        switch range {
        case .week: (.day, 1, .dateTime.weekday(.narrow))
        case .month: (.day, 7, .dateTime.day())
        case .quarter: (.month, 1, .dateTime.month(.abbreviated))
        case .year: (.month, 1, .dateTime.month(.narrow))
        }
    }

    var body: some View {
        VStack(spacing: 14) {
            Menu {
                ForEach(StandrMetric.allCases) { m in
                    Button { metricRaw = m.rawValue } label: { Label(m.title, systemImage: m.symbol) }
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: metric.symbol)
                    Text(metric.title)
                    Image(systemName: "chevron.down").font(.caption.bold())
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(metric.color)
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(Color.primary.opacity(0.07), in: Capsule())
            }
            .accessibilityLabel(Text("Meetwaarde"))

            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(range.label).font(Theme.display(.title2))
                    Group {
                        if let s = selected {
                            Text(s.date.formatted(date: .complete, time: .omitted))
                        } else if let f = shown.first, let l = shown.last {
                            Text(verbatim: "\(f.date.formatted(.dateTime.day().month(.abbreviated))) – \(l.date.formatted(.dateTime.day().month(.abbreviated).year()))")
                        }
                    }
                    .font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text((selected.map(metric.value) ?? total).formatted())
                        .font(Theme.display(.title2)).foregroundStyle(metric.color).monospacedDigit()
                        .contentTransition(.numericText())
                    Text(selected == nil ? "Totaal" : "Geselecteerd").font(.caption).foregroundStyle(.secondary)
                }
            }

            Chart {
                ForEach(shown) { d in
                    AreaMark(x: .value("Dag", d.date, unit: .day), y: .value("Aantal", metric.value(d)))
                        .interpolationMethod(.catmullRom)
                        .foregroundStyle(LinearGradient(colors: [metric.color.opacity(0.35), metric.color.opacity(0)], startPoint: .top, endPoint: .bottom))
                    LineMark(x: .value("Dag", d.date, unit: .day), y: .value("Aantal", metric.value(d)))
                        .interpolationMethod(.catmullRom)
                        .foregroundStyle(metric.color)
                        .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                }
                if let s = selected {
                    RuleMark(x: .value("Dag", s.date, unit: .day))
                        .foregroundStyle(Color.secondary.opacity(0.5))
                        .lineStyle(StrokeStyle(lineWidth: 1))
                    PointMark(x: .value("Dag", s.date, unit: .day), y: .value("Aantal", metric.value(s)))
                        .symbol {
                            Circle().fill(Theme.bg).frame(width: 10, height: 10)
                                .overlay(Circle().strokeBorder(metric.color, lineWidth: 2))
                        }
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading) { _ in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [3, 3]))
                    AxisValueLabel().font(.caption2)
                }
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: xAxis.component, count: xAxis.count)) { _ in
                    AxisValueLabel(format: xAxis.format).font(.caption2)
                }
            }
            .chartXSelection(value: $selectedDate)
            .onChange(of: selectedDate) { _, date in
                guard let date else { selected = nil; return }
                selected = shown.min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }
            }
            .onChange(of: rangeRaw) { _, _ in selected = nil }
            .onChange(of: metricRaw) { _, _ in selected = nil }
            .sensoryFeedback(.selection, trigger: selected?.day)
            .frame(height: 240)

            HStack(spacing: 4) {
                ForEach(StandrRange.allCases) { r in
                    Button { rangeRaw = r.rawValue } label: {
                        Text(verbatim: r.short)
                            .font(.subheadline.weight(.medium))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(range == r ? Color.primary.opacity(0.15) : .clear, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(range == r ? .primary : .secondary)
                    .accessibilityLabel(Text(r.label))
                    .accessibilityAddTraits(range == r ? .isSelected : [])
                }
            }
            .padding(4)
            .background(Color.primary.opacity(0.07), in: Capsule())
            .sensoryFeedback(.selection, trigger: rangeRaw)
        }
        .lrCard()
    }
}

/// Lijst met aantallen (pagina's of verwijzers) en een balkje per regel.
struct StandrListCard: View {
    let title: LocalizedStringKey
    let note: LocalizedStringKey
    let items: [StandrStats.Count]
    let label: (String) -> String

    var body: some View {
        let top = items.map(\.count).max() ?? 0
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(Theme.display(.headline))
            if items.isEmpty {
                Text("Nog niets geteld.").font(.subheadline).foregroundStyle(.secondary)
            }
            ForEach(items) { i in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(verbatim: label(i.key)).font(.subheadline).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Text(i.count.formatted()).font(.subheadline.weight(.semibold)).monospacedDigit()
                    }
                    GeometryReader { g in
                        Capsule().fill(StandrPalette.brand.opacity(0.25))
                            .frame(width: max(3, g.size.width * CGFloat(i.count) / CGFloat(max(top, 1))))
                    }
                    .frame(height: 4)
                    .accessibilityHidden(true)
                }
                .accessibilityElement(children: .combine)
            }
            Text(note).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .lrCard()
    }
}

/// Bezoekers per soort apparaat (30 dagen).
struct StandrDevicesCard: View {
    let devices: [StandrStats.Count]

    private func name(_ k: String) -> String {
        switch k {
        case "mobile": String(localized: "Telefoon")
        case "tablet": String(localized: "Tablet")
        default: String(localized: "Computer")
        }
    }
    private func color(_ k: String) -> Color {
        switch k {
        case "mobile": StandrPalette.iPhone
        case "tablet": StandrPalette.iPad
        default: StandrPalette.mac
        }
    }

    var body: some View {
        let total = devices.reduce(0) { $0 + $1.count }
        VStack(alignment: .leading, spacing: 10) {
            Text("Apparaten").font(Theme.display(.headline))
            if total > 0 {
                Chart(devices) { d in
                    SectorMark(angle: .value("Bezoekers", d.count), innerRadius: .ratio(0.62), angularInset: 1.5)
                        .foregroundStyle(color(d.key))
                }
                .frame(height: 150)
                .accessibilityHidden(true)
            }
            ForEach(devices) { d in
                HStack(spacing: 8) {
                    Circle().fill(color(d.key)).frame(width: 10, height: 10)
                    Text(verbatim: name(d.key))
                    Spacer()
                    Text(total > 0 ? "\(Int((Double(d.count) / Double(total) * 100).rounded())) %" : "–").foregroundStyle(.secondary).monospacedDigit()
                    Text(d.count.formatted()).monospacedDigit().frame(minWidth: 44, alignment: .trailing)
                }
                .font(.subheadline)
                .accessibilityElement(children: .combine)
            }
            Text("Unieke bezoekers per dag, laatste 30 dagen").font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .lrCard()
    }
}

/// Android: de APK op de site (standr.json) en hoe vaak hij gedownload is.
struct StandrAndroidCard: View {
    let apk: StandrStats.Apk?
    let totals: StandrStats.Period
    let pages: [StandrStats.Count]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Android", systemImage: "arrow.down.app.fill").font(Theme.display(.headline)).foregroundStyle(StandrPalette.apk)
            if let a = apk {
                LabeledContent("Versie op de site", value: "\(a.version) (\(a.code))")
                if let d = BekendrStats.dayFormatter.date(from: a.date) {
                    LabeledContent("Gebouwd", value: d.formatted(date: .abbreviated, time: .omitted))
                }
                if a.size > 0 {
                    LabeledContent("Grootte", value: ByteCountFormatter.string(fromByteCount: Int64(a.size), countStyle: .file))
                }
            } else {
                Text("standr.json op de site was niet bereikbaar.").font(.caption).foregroundStyle(Theme.build)
            }
            Divider()
            LabeledContent("Downloads vandaag", value: totals.today.formatted())
            LabeledContent("7 dagen", value: totals.d7.formatted())
            LabeledContent("30 dagen", value: totals.d30.formatted())
            LabeledContent("Jaar", value: totals.d365.formatted())
            if !pages.isEmpty {
                Text("Gedownload vanaf: \(pages.map { "\($0.key) (\($0.count))" }.joined(separator: ", "))")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Text("Telt een tik op de downloadknop van de APK op de site (sinds de teller er is).")
                .font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .lrCard()
    }
}

/// App Store: downloads uit App Store Connect (zodra Standr in de App Store staat) en klikken op de knop van de site.
struct StandrAppleCard: View {
    let apple: StandrStats.Apple
    let clicks: StandrStats.Period

    private struct Point: Identifiable {
        let id = UUID()
        let date: Date
        let platform: String
        let value: Int
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("App Store", systemImage: "apple.logo").font(Theme.display(.headline))
            LabeledContent("Klikken op de App Store-knop (30 dagen)", value: clicks.d30.formatted())
            if apple.configured {
                LabeledContent("Eerste downloads", value: apple.downloads.formatted())
                LabeledContent("iPhone", value: apple.device("iPhone").formatted())
                LabeledContent("iPad", value: apple.device("iPad").formatted())
                LabeledContent("Opnieuw gedownload", value: apple.redownloads.formatted())
                LabeledContent("Updates", value: apple.updates.formatted())
                let recent = Array(apple.days.suffix(30))
                if recent.contains(where: { $0.total > 0 }) {
                    Chart(recent.flatMap { d in
                        [Point(date: d.date, platform: "iPhone", value: d.iPhone), Point(date: d.date, platform: "iPad", value: d.iPad),
                         Point(date: d.date, platform: "Mac", value: d.Mac), Point(date: d.date, platform: String(localized: "Overig"), value: d.other)]
                    }) { p in
                        BarMark(x: .value("Dag", p.date, unit: .day), y: .value("Downloads", p.value))
                            .foregroundStyle(by: .value("Platform", p.platform))
                    }
                    .chartForegroundStyleScale(["iPhone": StandrPalette.iPhone, "iPad": StandrPalette.iPad, "Mac": StandrPalette.mac,
                                                String(localized: "Overig"): StandrPalette.other])
                    .chartLegend(position: .bottom)
                    .frame(height: 180)
                }
                if let d = apple.lastDay.flatMap({ BekendrStats.dayFormatter.date(from: $0) }) {
                    Text("Laatste dag van App Store Connect: \(d.formatted(date: .abbreviated, time: .omitted))")
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    Text("App Store Connect is gekoppeld. Zolang Standr nog niet in de App Store staat, zijn er geen downloads.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            } else {
                Text("De App Store Connect-sleutel of het vendornummer ontbreekt op de server (LRBEHEER_ASC_* via LRbeheer push); daarom zijn er geen downloads.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .lrCard()
    }
}

// MARK: meldingen

/// Update-meldingen en berichten aan gebruikers: bereik, versies in gebruik, automatisch aan/uit, test, handmatig bericht, geschiedenis.
struct StandrPushView: View {
    @Bindable var store: StandrStore
    @State private var title = ""
    @State private var text = ""
    @State private var link = ""
    @State private var platform = "all"
    @State private var confirm = false
    @State private var result: String?
    @State private var failure: String?

    private var linkOK: Bool { link.isEmpty || link.lowercased().hasPrefix("https://") }
    private var valid: Bool {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return (3...80).contains(t.count) && text.count <= 400 && linkOK
    }

    var body: some View {
        Form {
            if let e = store.error {
                Label(e, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Theme.bad)
            }
            if let p = store.push {
                Section("Bereik") {
                    LabeledContent("iPhone met meldingen", value: p.devices.ios.formatted())
                    LabeledContent("iPad met meldingen", value: p.devices.ipados.formatted())
                    LabeledContent("Android actief (30 dagen)", value: p.devices.android30d.formatted())
                }
                if !p.versions.isEmpty {
                    Section("Versies in gebruik") {
                        ForEach(p.versions) { v in
                            LabeledContent {
                                Text(verbatim: "iOS \(v.ios) · Android \(v.android)").monospacedDigit()
                            } label: { Text(verbatim: v.key) }
                        }
                    }
                }
                Section {
                    Toggle("Bij een nieuwe App Store-versie", isOn: Binding(get: { p.auto.apple }, set: { v in Task { await store.setAuto(apple: v) } }))
                    Toggle("Bij een nieuwe APK", isOn: Binding(get: { p.auto.android }, set: { v in Task { await store.setAuto(android: v) } }))
                    LabeledContent("App Store nu", value: appleState(p.apple))
                    LabeledContent("APK nu", value: p.android.seen.map { "\($0.version) (\($0.code))" } ?? "–")
                    Button {
                        Task { await run { try await store.sendTest() } }
                    } label: { Label("Testmelding naar mijn LRbeheer", systemImage: "iphone.radiowaves.left.and.right") }
                        .disabled(store.sending)
                } header: {
                    Text("Automatische update-meldingen")
                } footer: {
                    Text("Elk uur kijkt de server of er een nieuwe versie is: in de App Store (Ready for Distribution) of een nieuwe APK op de site. Gebruikers met een oudere versie krijgen dan „Nieuwe versie van Standr”, met een tik naar de App Store of direct de APK. De eerste keer onthoudt de server alleen de huidige versie.")
                }
            } else if store.pushLoading {
                ProgressView().frame(maxWidth: .infinity)
            }

            Section {
                TextField("Titel", text: $title, axis: .vertical)
                TextField("Tekst", text: $text, axis: .vertical).lineLimit(3...8)
                TextField("Link (optioneel, https://)", text: $link)
                    .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                Picker("Apparaten", selection: $platform) {
                    Text("Alle apparaten").tag("all")
                    Text("iPhone en iPad").tag("ios")
                    Text(verbatim: "Android").tag("android")
                }
                Button { confirm = true } label: {
                    HStack {
                        if store.sending { ProgressView() }
                        Label("Versturen", systemImage: "paperplane.fill").bold()
                    }
                }
                .disabled(!valid || store.sending)
            } header: {
                Text("Bericht aan gebruikers")
            } footer: {
                HStack {
                    Text("Titel \(title.count)/80 · tekst \(text.count)/400")
                    if !linkOK { Text("· link moet met https:// beginnen").foregroundStyle(Theme.bad) }
                }
            }
            if let result { Label(result, systemImage: "checkmark.circle.fill").foregroundStyle(Theme.good) }
            if let failure { Label(failure, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Theme.bad) }

            Section("Geschiedenis") {
                let list = store.push?.messages ?? []
                if list.isEmpty { Text("Nog geen meldingen verstuurd.").foregroundStyle(.secondary) }
                ForEach(list) { m in
                    row(m)
                        .swipeActions(edge: .trailing) {
                            if !m.cancelled {
                                Button(role: .destructive) { Task { await store.cancel(m) } } label: { Label("Intrekken", systemImage: "arrow.uturn.backward") }
                            }
                        }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.bg)
        .refreshable { await store.loadPush() }
        .task { if store.push == nil { await store.loadPush() } }
        .confirmationDialog("Bericht versturen?", isPresented: $confirm, titleVisibility: .visible) {
            Button("Versturen") {
                Task {
                    await run { try await store.send(title: title, body: text, link: link, platform: platform) }
                    if failure == nil { title = ""; text = ""; link = "" }
                }
            }
        } message: {
            Text("\(title)\n\niPhone en iPad krijgen direct een pushmelding; dat kan niet worden teruggedraaid.")
        }
        .sensoryFeedback(.success, trigger: result)
    }

    private func appleState(_ a: StandrPush.Apple) -> String {
        if !a.keyConfigured { return String(localized: "sleutel ontbreekt") }
        if let v = a.seen?.version { return "\(v) (\(a.seen?.build ?? 0))" }
        return String(localized: "nog niet in de App Store")
    }

    private func row(_ m: StandrPush.Message) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Image(systemName: m.kind == "update" ? "arrow.down.app" : "text.bubble").foregroundStyle(.secondary)
                Text(verbatim: m.title).font(.subheadline.weight(.semibold)).strikethrough(m.cancelled)
                Spacer()
                if m.cancelled { Text("Ingetrokken").font(.caption.weight(.semibold)).foregroundStyle(Theme.build) }
            }
            if !m.body.isEmpty { Text(verbatim: m.body).font(.callout).foregroundStyle(.secondary).lineLimit(3) }
            HStack(spacing: 6) {
                if let d = m.date { Text(d.formatted(date: .abbreviated, time: .shortened)) }
                Text(verbatim: "· \(m.audience)")
            }
            .font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 12) {
                if m.platform != "android" {
                    Label { Text(verbatim: m.sentIos.formatted()) } icon: { Image(systemName: "iphone") }.help("Afgeleverd op iPhone en iPad")
                    if m.failedIos > 0 {
                        Label { Text(verbatim: m.failedIos.formatted()) } icon: { Image(systemName: "xmark.circle") }.foregroundStyle(Theme.bad)
                    }
                }
                if m.platform != "ios" {
                    Label { Text(verbatim: m.fetchedAndroid.formatted()) } icon: { Image(systemName: "apps.iphone") }.help("Opgehaald door Android")
                }
            }
            .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            if m.failedIos > 0, let why = StandrStore.explain(m.errors) { Text(why).font(.caption).foregroundStyle(Theme.bad) }
        }
        .padding(.vertical, 2)
    }

    private func run(_ f: () async throws -> String) async {
        result = nil
        failure = nil
        do { result = try await f() } catch { failure = error.localizedDescription }
    }
}

// MARK: inloggen

struct StandrLoginView: View {
    let store: StandrStore
    @State private var user = ""
    @State private var password = ""
    @State private var busy = false
    @State private var error: String?
    @FocusState private var focus: Field?
    private enum Field { case user, password }

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                Image("Env/standr")
                    .resizable().scaledToFill()
                    .frame(width: 84, height: 84)
                    .clipShape(RoundedRectangle(cornerRadius: 84 * 0.2237, style: .continuous))
                    .padding(.top, 40)
                    .accessibilityHidden(true)
                VStack(spacing: 6) {
                    Text("Standr beheer").font(Theme.display(.title2))
                    Text(verbatim: "standr.lrvdlinden.app/beheer").font(.subheadline).foregroundStyle(.secondary)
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
                .tint(StandrPalette.brand)
                .disabled(busy || user.isEmpty || password.isEmpty)
                Text("De gedeelde beheer-inlog. Je sessie (12 uur) wordt alleen op dit apparaat bewaard, in de sleutelhanger.")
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
                try await store.signIn(user: user.trimmingCharacters(in: .whitespaces), password: password)
                password = ""
                await store.load()
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}
