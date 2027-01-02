import SwiftUI

/// Beheeromgeving Weerzo: statistieken van stats.lrvdlinden.app, meldingen en toestellen van de apps, de website en de weerbronnen.
struct WeerzoRoot: View {
    @State private var store = WeerzoStore.shared
    @State private var stats = StatsAuth.shared
    @State private var part: WeerzoStore.Part = .stats

    var body: some View {
        VStack(spacing: 0) {
            Picker("Onderdeel", selection: $part) {
                Text("Statistieken").tag(WeerzoStore.Part.stats)
                Text("Meldingen").tag(WeerzoStore.Part.push)
                Text("Website").tag(WeerzoStore.Part.site)
                Text("Bronnen").tag(WeerzoStore.Part.sources)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16).padding(.vertical, 8)
            .frame(maxWidth: 560)
            Group {
                if part == .stats { StatsSection(env: .weerzo) }
                else if !store.isSignedIn { WeerzoLogin(store: store) }
                else if part == .push { WeerzoPushView(store: store) }
                else if part == .site { WeerzoSiteView(store: store) }
                else { WeerzoSourcesView(store: store) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Theme.bg.ignoresSafeArea())
        .onAppear { takeRequest() }
        .onChange(of: store.requested) { _, _ in takeRequest() }
        .onChange(of: stats.requestedApp) { _, _ in takeRequest() }
    }

    private func takeRequest() {
        if let r = store.requested { store.requested = nil; part = r } else if stats.requestedApp == "weerzo" { part = .stats }
    }
}

private struct WeerzoLogin: View {
    let store: WeerzoStore
    @State private var user = ""
    @State private var password = ""
    @State private var busy = false
    @State private var error: String?
    var body: some View {
        Form {
            Section {
                TextField("Gebruikersnaam", text: $user).textContentType(.username).textInputAutocapitalization(.never).autocorrectionDisabled()
                SecureField("Wachtwoord", text: $password).textContentType(.password)
                if let error { Text(verbatim: error).foregroundStyle(Theme.bad) }
                Button { signIn() } label: { HStack { if busy { ProgressView() }; Text("Inloggen").bold() } }.disabled(busy || user.isEmpty || password.isEmpty)
            } header: { Text(verbatim: "weerzo.lrvdlinden.app/beheer") }
        }
    }
    private func signIn() {
        busy = true; error = nil
        Task {
            do { try await store.signIn(user: user.trimmingCharacters(in: .whitespaces), password: password); password = "" } catch { self.error = error.localizedDescription }
            busy = false
        }
    }
}

/// Toestellen, alarmen, de noodrem, een bericht sturen en wat er verstuurd is.
private struct WeerzoPushView: View {
    let store: WeerzoStore
    @State private var title = ""
    @State private var text = ""
    @State private var link = ""
    @State private var platform = ""
    @State private var language = ""
    @State private var count: Int?
    @State private var result: String?
    private static let languages: [(String, LocalizedStringKey)] = [("", "Alle talen"), ("nl", "Nederlands"), ("en", "Engels"), ("de", "Duits"), ("fr", "Frans"), ("es", "Spaans"),
                                                                    ("it", "Italiaans"), ("sv", "Zweeds"), ("no", "Noors"), ("da", "Deens"), ("pl", "Pools")]
    private static let kinds: [String: LocalizedStringKey] = ["regen": "Regenalarm", "onweer": "Onweer", "knmi": "KNMI-waarschuwing", "krabben": "Krabalarm", "beheer": "Beheer", "test": "Test"]

    var body: some View {
        let app = store.data?["app"], push = app?["push"]
        List {
            WeerzoStatus(store: store)
            if let app, let push {
                Section("WeerZo-apps") {
                    row("Actief vandaag", app["actief"]["dag"].int)
                    row("Actief in 30 dagen", app["actief"]["maand"].int)
                    row("Apple-toestellen met meldingen", app["toestellen"]["ios"].int)
                    row("Android-toestellen met meldingen", app["toestellen"]["android"].int)
                    row("Waarvan via Firebase", app["toestellen"]["fcm"].int)
                    if let v = app["android"]["versionName"].string { LabeledContent("Android-versie op de site") { Text(verbatim: v) } }
                }
                Section("Alarmen aan") {
                    row("Regenalarm", app["alarmen"]["regen"].int)
                    row("Onweer", app["alarmen"]["onweer"].int)
                    row("KNMI-waarschuwing", app["alarmen"]["knmi"].int)
                    row("Krabalarm", app["alarmen"]["krabben"].int)
                }
                Section {
                    Toggle("Pushmeldingen", isOn: Binding(get: { push["aan"].bool ?? true }, set: { on in Task { await store.setPush(on) } })).disabled(store.busy)
                    LabeledContent("Apple (APNs)") { Text(push["apns"].bool == true ? "Ingesteld" : "Ontbreekt").foregroundStyle(push["apns"].bool == true ? Theme.good : Theme.bad) }
                    LabeledContent("Firebase (Android)") { Text(push["fcm"].bool == true ? "Ingesteld" : "Niet ingesteld").foregroundStyle(push["fcm"].bool == true ? Theme.good : .secondary) }
                    if let last = push["cron"].date { LabeledContent("Minuuttaak op de server") { Text(last, style: .relative) } } else { Label("De minuuttaak op de server heeft nog niet gedraaid.", systemImage: "clock.badge.exclamationmark").foregroundStyle(Theme.bad) }
                    row("In de wachtrij", push["wachtrij"].int)
                } footer: { Text("Zet je dit uit, dan krijgt niemand nog een regenalarm, krabalarm, onweersmelding of KNMI-waarschuwing. Berichten die je hieronder stuurt, gaan wel door.") }
                Section("Bericht sturen") {
                    TextField("Titel", text: $title)
                    TextField("Tekst", text: $text, axis: .vertical).lineLimit(2...6)
                    TextField("Link, mag leeg", text: $link).textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                    Picker("Ontvangers", selection: $platform) { Text("Apple en Android").tag(""); Text("Apple").tag("ios"); Text("Android").tag("android") }
                    Picker("Taal van de app", selection: $language) { ForEach(Self.languages, id: \.0) { Text($0.1).tag($0.0) } }
                    Button("Versturen") { Task { count = await store.recipients(platform, language: language) } }.disabled(title.isEmpty || text.isEmpty || store.busy)
                    if let result { Text(verbatim: result).foregroundStyle(.secondary) }
                }
                list("Gevolgde plaatsen", app["plaatsen"].array)
                list("Talen", app["talen"].array)
                list("Versies, 30 dagen", app["versies"].array)
                Section("Verzonden") {
                    if app["rondes"].array.isEmpty { Text("Nog niets verstuurd.").foregroundStyle(.secondary) }
                    ForEach(Array(app["rondes"].array.enumerated()), id: \.offset) { _, r in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack { Text(verbatim: r["titel"].string ?? "").font(.headline); Spacer(); if let d = r["op"].date { Text(d, format: .dateTime.day().month().hour().minute()).font(.caption).foregroundStyle(.secondary) } }
                            if let k = Self.kinds[r["soort"].string ?? ""] { Text(k).font(.caption).foregroundStyle(.secondary) }
                            if let t = r["tekst"].string, !t.isEmpty { Text(verbatim: t).font(.subheadline) }
                            Text("\(r["aantal"].int ?? 0) toestellen, \(r["ok"].int ?? 0) aangekomen, \(r["fout"].int ?? 0) mislukt").font(.caption).foregroundStyle((r["fout"].int ?? 0) > 0 ? Theme.bad : .secondary)
                            if let x = r["reden"].string, !x.isEmpty { Text(verbatim: x).font(.caption).foregroundStyle(Theme.bad) }
                        }
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .refreshable { await store.load() }
        .task { await store.load() }
        .confirmationDialog("Bericht versturen?", isPresented: Binding(get: { count != nil }, set: { if !$0 { count = nil } }), titleVisibility: .visible) {
            if let n = count, n > 0 {
                Button("Verstuur naar \(n) toestellen") { Task { if let n = await store.send(title: title, text: text, link: link, platform: platform, language: language) { result = String(format: String(localized: "Verstuurd naar %lld toestellen."), n); title = ""; text = ""; link = "" } } }
            }
            Button("Annuleer", role: .cancel) {}
        } message: { if count == 0 { Text("Er zijn nog geen toestellen die berichten willen.") } else { Text(verbatim: title) } }
    }
    private func row(_ t: LocalizedStringKey, _ n: Int?) -> some View { LabeledContent(t) { Text(verbatim: (n ?? 0).formatted()).monospacedDigit() } }
    @ViewBuilder private func list(_ t: LocalizedStringKey, _ l: [LaadvrijJSON]) -> some View { if !l.isEmpty { Section(t) { WeerzoPairs(list: l) } } }
}

/// Paren [naam, aantal] van de server.
private struct WeerzoPairs: View {
    let list: [LaadvrijJSON]
    var body: some View {
        ForEach(Array(list.enumerated()), id: \.offset) { _, r in
            LabeledContent { Text(verbatim: (r.array.last?.int ?? 0).formatted()).monospacedDigit() } label: { Text(verbatim: r.array.first?.string ?? "") }
        }
    }
}

private struct WeerzoStatus: View {
    let store: WeerzoStore
    var body: some View {
        if let e = store.error { Section { Label(e, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Theme.bad) } }
        else if store.data == nil { Section { HStack(spacing: 10) { ProgressView(); Text("Laden").foregroundStyle(.secondary) } } }
    }
}

/// Bezoek van de site: pagina's, plaatsen, knoppen, apparaat en API-gebruik.
private struct WeerzoSiteView: View {
    @Bindable var store: WeerzoStore
    private static let parts: [(LocalizedStringKey, String)] = [("Pagina's", "paginas"), ("Plaatsen", "plaatsen"), ("Knoppen", "acties"), ("Apparaat", "apparaat"), ("API-gebruik", "api")]
    var body: some View {
        List {
            WeerzoStatus(store: store)
            if let d = store.data {
                let days = store.visits
                Section {
                    Picker("Periode", selection: $store.days) { Text("7 dagen").tag(7); Text("30 dagen").tag(30); Text("90 dagen").tag(90); Text("1 jaar").tag(365) }
                    LabeledContent("Bezoekers vandaag") { Text(verbatim: (days.last?.visitors ?? 0).formatted()).monospacedDigit() }
                    LabeledContent("Bezoekers, per dag geteld") { Text(verbatim: days.reduce(0) { $0 + $1.visitors }.formatted()).monospacedDigit() }
                    LabeledContent("Pagina's bekeken") { Text(verbatim: days.reduce(0) { $0 + $1.pages }.formatted()).monospacedDigit() }
                }
                ForEach(Self.parts.indices, id: \.self) { i in
                    let x = Self.parts[i]
                    if !d[x.1].array.isEmpty { Section(x.0) { WeerzoPairs(list: d[x.1].array) } }
                }
                Section { Link("weerzo.lrvdlinden.app/beheer", destination: URL(string: "https://weerzo.lrvdlinden.app/beheer/")!) }
            }
        }
        .scrollContentBackground(.hidden)
        .refreshable { await store.load() }
        .task(id: store.days) { await store.load() }
    }
}

/// De weerbronnen (Open-Meteo, Weerlive, KNMI, RainViewer …), de KNMI-stand en de instellingen op de server.
private struct WeerzoSourcesView: View {
    let store: WeerzoStore
    private static let names: [String: LocalizedStringKey] = ["open-meteo": "Open-Meteo (verwachting)", "weerlive": "Weerlive (actueel NL)", "knmi": "KNMI-waarschuwingen",
        "radar": "RainViewer (radar)", "luchtkwaliteit": "Luchtkwaliteit en pollen", "zoeken": "Plaatsen zoeken", "plaatsnaam": "Plaatsnaam (OpenStreetMap)"]
    private static let levels: [LocalizedStringKey] = ["Geen", "Code geel", "Code oranje", "Code rood"]
    var body: some View {
        List {
            WeerzoStatus(store: store)
            if let d = store.data {
                Section("KNMI") {
                    if d["knmi"]["t"].date == nil { Label("KNMI niet bereikbaar", systemImage: "exclamationmark.triangle.fill").foregroundStyle(Theme.bad) }
                    else {
                        LabeledContent("Waarschuwingen nu of straks") { Text(verbatim: (d["knmi"]["aantal"].int ?? 0).formatted()) }
                        LabeledContent("Hoogste code") { Text(Self.levels[min(3, max(0, d["knmi"]["hoogste"].int ?? 0))]) }
                        if let t = d["knmi"]["t"].date { LabeledContent("Bijgewerkt") { Text(t, style: .relative) } }
                    }
                }
                Section {
                    if d["bronnen"].array.isEmpty { Text("Nog niets opgehaald.").foregroundStyle(.secondary) }
                    ForEach(Array(d["bronnen"].array.enumerated()), id: \.offset) { _, b in
                        let naam = b["naam"].string ?? ""
                        LabeledContent {
                            VStack(alignment: .trailing) {
                                if b["ok"].int == 1 { Text("In orde").foregroundStyle(Theme.good) } else { Text(verbatim: b["fout"].string ?? "").foregroundStyle(Theme.bad) }
                                if let t = b["op"].date { Text(t, style: .relative).font(.caption) }
                                Text("\(b["n"].int ?? 0) keer, \(b["nfout"].int ?? 0) mislukt").font(.caption).foregroundStyle(.secondary)
                            }
                        } label: { if let n = Self.names[naam] { Text(n) } else { Text(verbatim: naam) } }
                    }
                    Button("Ververs bronnen") { Task { await store.refreshSources() } }.disabled(store.busy)
                } header: { Text("Weerbronnen") } footer: { Text("Alles gaat via de cache: een plaats wordt hooguit elke 10 minuten opgehaald, KNMI en radar elke 5 minuten.") }
                Section("Instellingen op de server") {
                    LabeledContent("Apple-push (APNs)") { Text(d["instellingen"]["apns"].bool == true ? "Aan" : "Uit") }
                    LabeledContent("Firebase (Android)") { Text(d["instellingen"]["fcm"].bool == true ? "Aan" : "Uit") }
                    LabeledContent("Weerlive-sleutel") { Text(d["instellingen"]["weerlive"].string == "eigen" ? "Eigen" : "Standaard") }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .refreshable { await store.load() }
        .task { await store.load() }
    }
}
