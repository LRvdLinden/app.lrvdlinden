import SwiftUI

/// Beheeromgeving Hectometerpaal: statistieken van stats.lrvdlinden.app, meldingen en toestellen van Paalvinder, en de website.
struct HectometerpaalRoot: View {
    @State private var store = HectometerpaalStore.shared
    @State private var stats = StatsAuth.shared
    @State private var part: HectometerpaalStore.Part = .stats

    var body: some View {
        VStack(spacing: 0) {
            Picker("Onderdeel", selection: $part) {
                Text("Statistieken").tag(HectometerpaalStore.Part.stats)
                Text("Meldingen").tag(HectometerpaalStore.Part.push)
                Text("Website").tag(HectometerpaalStore.Part.site)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16).padding(.vertical, 8)
            .frame(maxWidth: 480)
            Group {
                if part == .stats { StatsSection(env: .hectometerpaal) }
                else if !store.isSignedIn { HectometerpaalLogin(store: store) }
                else if part == .push { HectometerpaalPushView(store: store) }
                else { HectometerpaalSiteView(store: store) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Theme.bg.ignoresSafeArea())
        .onAppear { takeRequest() }
        .onChange(of: store.requested) { _, _ in takeRequest() }
        .onChange(of: stats.requestedApp) { _, _ in takeRequest() }
    }

    private func takeRequest() {
        if let r = store.requested { store.requested = nil; part = r } else if stats.requestedApp == "hectometerpaal" { part = .stats }
    }
}

private struct HectometerpaalLogin: View {
    let store: HectometerpaalStore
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
            } header: { Text(verbatim: "hectometerpaal.lrvdlinden.app/beheer") }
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

/// Toestellen, de noodrem, een bericht sturen en wat er verstuurd is.
private struct HectometerpaalPushView: View {
    let store: HectometerpaalStore
    @State private var title = ""
    @State private var text = ""
    @State private var link = ""
    @State private var platform = ""
    @State private var count: Int?
    @State private var result: String?

    var body: some View {
        let app = store.data?["app"], push = app?["push"]
        List {
            HectometerpaalStatus(store: store)
            if let app, let push {
                Section("Paalvinder") {
                    row("Actief vandaag", app["actief"]["dag"].int)
                    row("Actief in 30 dagen", app["actief"]["maand"].int)
                    row("iPhones en iPads met meldingen", app["toestellen"]["ios"].int)
                    row("Android-toestellen met meldingen", app["toestellen"]["android"].int)
                }
                Section {
                    Toggle("Verkeersmeldingen", isOn: Binding(get: { push["aan"].bool ?? true }, set: { on in Task { await store.setPush(on) } })).disabled(store.busy)
                    if push["ingesteld"].bool == false { Label("Apple-pushsleutel ontbreekt: start Hectometerpaal config.", systemImage: "key.slash").foregroundStyle(Theme.bad) }
                    if let last = push["cron"].date { LabeledContent("Minuuttaak op de server") { Text(last, style: .relative) } } else { Label("De minuuttaak op de server heeft nog niet gedraaid.", systemImage: "clock.badge.exclamationmark").foregroundStyle(Theme.bad) }
                    row("In de wachtrij", push["wachtrij"].int)
                } footer: { Text("Zet je dit uit, dan krijgt niemand nog een melding over files of ongevallen. Berichten die je hieronder stuurt, gaan wel door.") }
                Section("Bericht sturen") {
                    TextField("Titel", text: $title)
                    TextField("Tekst", text: $text, axis: .vertical).lineLimit(2...6)
                    TextField("Link, mag leeg", text: $link).textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                    Picker("Ontvangers", selection: $platform) { Text("iPhone, iPad en Android").tag(""); Text("iPhone en iPad").tag("ios"); Text("Android").tag("android") }
                    Button("Versturen") { Task { count = await store.recipients(platform) } }.disabled(title.isEmpty || text.isEmpty || store.busy)
                    if let result { Text(verbatim: result).foregroundStyle(.secondary) }
                }
                list("Gevolgde wegen", app["wegen"].array)
                list("Versies, 30 dagen", app["versies"].array)
                Section("Verzonden") {
                    if app["rondes"].array.isEmpty { Text("Nog niets verstuurd.").foregroundStyle(.secondary) }
                    ForEach(Array(app["rondes"].array.enumerated()), id: \.offset) { _, r in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack { Text(verbatim: r["titel"].string ?? "").font(.headline); Spacer(); if let d = r["op"].date { Text(d, format: .dateTime.day().month().hour().minute()).font(.caption).foregroundStyle(.secondary) } }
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
                Button("Verstuur naar \(n) toestellen") { Task { if let n = await store.send(title: title, text: text, link: link, platform: platform) { result = String(format: String(localized: "Verstuurd naar %lld toestellen."), n); title = ""; text = ""; link = "" } } }
            }
            Button("Annuleer", role: .cancel) {}
        } message: { if count == 0 { Text("Er zijn nog geen toestellen die berichten willen.") } else { Text(verbatim: title) } }
    }
    private func row(_ t: LocalizedStringKey, _ n: Int?) -> some View { LabeledContent(t) { Text(verbatim: (n ?? 0).formatted()).monospacedDigit() } }
    @ViewBuilder private func list(_ t: LocalizedStringKey, _ l: [LaadvrijJSON]) -> some View { if !l.isEmpty { Section(t) { HectometerpaalPairs(list: l) } } }
}

/// Paren [naam, aantal] van de server.
private struct HectometerpaalPairs: View {
    let list: [LaadvrijJSON]
    var body: some View {
        ForEach(Array(list.enumerated()), id: \.offset) { _, r in
            LabeledContent { Text(verbatim: (r.array.last?.int ?? 0).formatted()).monospacedDigit() } label: { Text(verbatim: r.array.first?.string ?? "") }
        }
    }
}

private struct HectometerpaalStatus: View {
    let store: HectometerpaalStore
    var body: some View {
        if let e = store.error { Section { Label(e, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Theme.bad) } }
        else if store.data == nil { Section { HStack(spacing: 10) { ProgressView(); Text("Laden").foregroundStyle(.secondary) } } }
    }
}

/// Bezoek van de site en de bronnen van het verkeer.
private struct HectometerpaalSiteView: View {
    @Bindable var store: HectometerpaalStore
    private static let sources: [(String, LocalizedStringKey)] = [("drukte", "Verkeersdrukte"), ("borden", "Matrixborden"), ("meldingen", "Meldingen"), ("bruggen", "Brugopeningen")]
    var body: some View {
        List {
            HectometerpaalStatus(store: store)
            if let d = store.data {
                Section {
                    Picker("Periode", selection: $store.days) { Text("7 dagen").tag(7); Text("30 dagen").tag(30); Text("90 dagen").tag(90); Text("1 jaar").tag(365) }
                    LabeledContent("Palen, stand van") { Text(verbatim: d["data"]["datum"].string ?? "") }
                    LabeledContent("Apple Kaarten") { Text(d["apple"].bool == true ? "Aan" : "Uit") }
                }
                Section("Bronnen") {
                    ForEach(Self.sources, id: \.0) { id, name in
                        let b = d["bronnen"][id]
                        LabeledContent { VStack(alignment: .trailing) { if b["ok"].bool == true { Text("In orde").foregroundStyle(Theme.good) } else { Text(verbatim: b["fout"].string ?? String(localized: "Nog niet opgehaald")).foregroundStyle(Theme.bad) }; if let g = b["goed"].date { Text(g, style: .relative).font(.caption) } } } label: { Text(name) }
                    }
                    Button("Ververs verkeer") { Task { await store.refreshSources() } }.disabled(store.busy)
                }
                ForEach(Array([("Pagina's", "paginas"), ("Wegen", "wegen"), ("Palen", "palen"), ("Knoppen", "acties"), ("Apparaat", "apparaat")] as [(LocalizedStringKey, String)]).indices, id: \.self) { i in
                    let x = ([("Pagina's", "paginas"), ("Wegen", "wegen"), ("Palen", "palen"), ("Knoppen", "acties"), ("Apparaat", "apparaat")] as [(LocalizedStringKey, String)])[i]
                    if !d[x.1].array.isEmpty { Section(x.0) { HectometerpaalPairs(list: d[x.1].array) } }
                }
                Section { Link("hectometerpaal.lrvdlinden.app/beheer", destination: URL(string: "https://hectometerpaal.lrvdlinden.app/beheer/")!) }
            }
        }
        .scrollContentBackground(.hidden)
        .refreshable { await store.load() }
        .task(id: store.days) { await store.load() }
    }
}
