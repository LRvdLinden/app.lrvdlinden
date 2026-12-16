import SwiftUI
import UniformTypeIdentifiers

// MARK: - Databronnen (A-Alerts 2.1.1): /v1/admin/… achter de bestaande beheer-login (api.a-alerts.nl)
// Elke officiële bron van de statistieken en actuele informatie (politie, brandweer, ambulance, helikopters,
// hulpdienstlocaties, veiligheidsregio's) met de stand van de synchronisatie en alle beheeracties. Gelijk aan het
// tabblad Databronnen van het web-beheer (beheer/web in p2000-apeldoorn). De velden worden ruim gelezen: wat de API
// (nog) niet geeft, staat als "–"; er wordt nooit een getal verzonnen.

/// Vrije JSON-waarde: de bronnen hebben per soort andere velden, en de ruwe API-response wordt letterlijk getoond.
enum JSONWaarde: Codable, Hashable, Sendable {
    case string(String), number(Double), bool(Bool), object([String: JSONWaarde]), array([JSONWaarde]), null

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let b = try? c.decode(Bool.self) { self = .bool(b) }
        else if let n = try? c.decode(Double.self) { self = .number(n) }
        else if let s = try? c.decode(String.self) { self = .string(s) }
        else if let o = try? c.decode([String: JSONWaarde].self) { self = .object(o) }
        else if let a = try? c.decode([JSONWaarde].self) { self = .array(a) }
        else { self = .null }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .string(let s): try c.encode(s)
        case .number(let n): try c.encode(n)
        case .bool(let b): try c.encode(b)
        case .object(let o): try c.encode(o)
        case .array(let a): try c.encode(a)
        case .null: try c.encodeNil()
        }
    }

    subscript(_ key: String) -> JSONWaarde? { if case .object(let o) = self { return o[key] }; return nil }
    var string: String? {
        switch self {
        case .string(let s): return s.isEmpty ? nil : s
        case .number(let n): return n.rounded() == n ? String(Int(n)) : String(n)
        default: return nil
        }
    }
    var double: Double? {
        switch self {
        case .number(let n): return n
        case .string(let s): return Double(s)
        default: return nil
        }
    }
    var int: Int? { double.map { Int($0) } }
    var bool: Bool? {
        switch self {
        case .bool(let b): return b
        case .number(let n): return n != 0
        default: return nil
        }
    }
    var object: [String: JSONWaarde]? { if case .object(let o) = self { return o }; return nil }
    var array: [JSONWaarde]? { if case .array(let a) = self { return a }; return nil }
    var isNull: Bool { if case .null = self { return true }; return false }

    /// Leesbare JSON (ingesprongen, sleutels gesorteerd) voor "API-response bekijken" en de foutlogs.
    var pretty: String {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        guard let d = try? enc.encode(self), let s = String(data: d, encoding: .utf8) else { return "" }
        return s
    }
    /// Korte tekst van een foutmelding of logregel, ook als het een object is.
    var tekst: String? {
        if let s = string { return s }
        if let o = object { return (o["bericht"] ?? o["tekst"] ?? o["message"] ?? o["fout"])?.string ?? pretty }
        return nil
    }
}

/// Lijst uit een antwoord dat een array is of een object met bronnen/sources/items/logs/imports.
private func lijst(_ w: JSONWaarde, _ sleutels: [String]) -> [JSONWaarde] {
    if let a = w.array { return a }
    for k in sleutels { if let a = w[k]?.array { return a } }
    return []
}

struct DataBron: Identifiable, Hashable {
    let raw: JSONWaarde
    /// Veld van de bron zelf of van de synchronisatiestand (de API bewaart die in "state").
    private func v(_ k: String) -> JSONWaarde? {
        if let w = raw[k], !w.isNull { return w }
        if let w = raw["state"]?[k], !w.isNull { return w }
        return nil
    }
    /// Tijdstip als ISO-tekst; de API kan ook milliseconden sinds 1970 geven.
    private func tijd(_ k: String) -> String? {
        guard let w = v(k) else { return nil }
        if case .number(let n) = w {
            guard n > 0 else { return nil }
            return ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: n < 1e12 ? n : n / 1000))
        }
        return w.string
    }
    var id: String { raw["id"]?.string ?? naam }
    var naam: String { raw["naam"]?.string ?? raw["name"]?.string ?? raw["id"]?.string ?? "?" }
    var url: URL? { raw["url"]?.string.flatMap(URL.init(string:)) }
    var type: String? { raw["type"]?.string ?? raw["koppeling"]?.string }
    var actief: Bool { raw["actief"]?.bool ?? raw["aan"]?.bool ?? true }
    var verborgen: Bool { raw["verborgen"]?.bool ?? false }
    var beschikbaar: Bool { raw["beschikbaar"]?.bool ?? true }
    var reden: String? { raw["reden"]?.string }
    var regio: String? { raw["regio"]?.string ?? raw["veiligheidsregio"]?.string }
    var regioNaam: String? { raw["regio_naam"]?.string }
    var frequentieS: Int? { raw["frequentie_s"]?.int }
    var frequentie: String? {
        if let f = raw["frequentie"]?.string { return f }
        guard let s = frequentieS else { return nil }
        return s == 0 ? String(localized: "realtime of op aanvraag") : String(localized: "elke \(s / 60) min")
    }
    var interval: Int? { raw["interval_min"]?.int ?? frequentieS.flatMap { $0 > 0 ? $0 / 60 : nil } ?? raw["interval"]?.int }
    var laatsteSync: String? { tijd("laatste_sync") }
    var laatsteSucces: String? { tijd("laatste_succes") }
    var volgendeSync: String? { tijd("volgende_sync") }
    var nieuwste: String? { v("nieuwste_periode")?.string ?? v("nieuwste")?.string }
    var oudste: String? { v("oudste_periode")?.string ?? v("oudste")?.string }
    var licentie: String? { raw["licentie"]?.string }
    var bronvermelding: String? { raw["bronvermelding"]?.string }
    func records(_ k: String) -> Int? {
        v("records_\(k)")?.int ?? raw["records"]?[k]?.int ?? (k == "geimporteerd" ? v("records_nieuw")?.int : nil)
    }
    var duurMs: Double? { v("duur_ms")?.double ?? raw["duur_s"]?.double.map { $0 * 1000 } ?? raw["duur"]?.double }

    /// Status: de waarde van de API, met uit en niet beschikbaar voorop.
    var status: String {
        if !actief { return "uit" }
        if !beschikbaar { return "onbeschikbaar" }
        // "status" kan ook het onderdeel van de statuspagina zijn: neem de eerste waarde die een bekende stand is.
        for w in [raw["staat"], raw["status"], raw["state"]?["status"], raw["sync_status"]] {
            if let s = w?.string?.lowercased(), DataBronStijl.soort(s) != "geen" { return s }
        }
        return "geen"
    }

    var fout: String? {
        let f = raw["fouten"] ?? v("fout") ?? raw["laatste_fout"]
        guard let f, !f.isNull else { return nil }
        if let a = f.array { return a.isEmpty ? nil : a.compactMap(\.tekst).joined(separator: " · ") }
        if case .number(let n) = f { return n == 0 ? nil : "\(Int(n)) fout\(n == 1 ? "" : "en")" }
        return f.tekst
    }

    struct Schakelaar: Identifiable, Hashable { let id: String; let label: String; var aan: Bool; var beschikbaar = true; var reden: String? = nil }

    var features: [Schakelaar] {
        let f = raw["features"] ?? raw["functies"]
        if let a = f?.array {
            return a.compactMap { x in
                if let s = x.string { return Schakelaar(id: s, label: s, aan: true) }
                guard let id = x["id"]?.string else { return nil }
                return Schakelaar(id: id, label: x["label"]?.string ?? x["naam"]?.string ?? id, aan: x["aan"]?.bool ?? x["actief"]?.bool ?? true)
            }
        }
        if let o = f?.object {
            return o.keys.sorted().map { k in
                let v = o[k]!
                if v.object != nil { return Schakelaar(id: k, label: v["label"]?.string ?? k, aan: v["aan"]?.bool ?? v["actief"]?.bool ?? true) }
                return Schakelaar(id: k, label: k, aan: v.bool ?? false)
            }
        }
        return []
    }

    var tabs: [Schakelaar] {
        let verborgen = Set((raw["verborgen_tabs"]?.array ?? []).compactMap(\.string))
        return (raw["tabs"]?.array ?? []).compactMap { t in
            if let s = t.string { return Schakelaar(id: s, label: s, aan: !verborgen.contains(s)) }
            guard let id = t["id"]?.string else { return nil }
            let ok = t["beschikbaar"]?.bool ?? true
            return Schakelaar(id: id, label: t["label"]?.string ?? id, aan: ok && !verborgen.contains(id), beschikbaar: ok, reden: t["reden"]?.string)
        }
    }

    /// Notificaties per bron: een object met schakelaars, of één bool (pushmeldingen naar gebruikers).
    var notificaties: [Schakelaar] {
        let n = raw["notificaties"]
        if let o = n?.object, !o.isEmpty {
            return o.keys.sorted().map { Schakelaar(id: $0, label: DataBronStijl.notificatie($0), aan: o[$0]?.bool ?? false) }
        }
        return [Schakelaar(id: "gebruikers", label: DataBronStijl.notificatie("gebruikers"), aan: n?.bool ?? true)]
    }

    var fouten24u: Int? { raw["fouten_24u"]?.int }
    var website: URL? { raw["website"]?.string.flatMap(URL.init(string:)) }
    var voorwaarden: String? { raw["voorwaarden"]?.string }
    var opmerking: String? { raw["opmerking"]?.string }
    var isImport: Bool { type?.lowercased() == "import" }
    /// Koppeling van een veiligheidsregio (config: url, type rss|json, soort incident|nieuws).
    var configURL: String { raw["config"]?["url"]?.string ?? ((type == "rss" || type == "json") ? (raw["url"]?.string ?? "") : "") }
    var configType: String { raw["config"]?["type"]?.string ?? (type == "json" ? "json" : "rss") }
    var configSoort: String { raw["config"]?["soort"]?.string ?? raw["soort"]?.string ?? "incident" }

    var datasets: [String] {
        if let o = raw["datasets"]?.object { return o.keys.sorted() }
        return (raw["datasets"]?.array ?? []).compactMap { $0.string ?? $0["id"]?.string }
    }

    var categorie: String {
        if regio != nil { return "veiligheidsregio" }
        let c = ((raw["categorie"]?.string ?? "") + " " + id).lowercased()
        if c.contains("p2000") || c.contains("persalarm") { return "p2000" }
        if c.contains("heli") || c.contains("adsb") { return "helikopters" }
        if c.contains("locatie") { return "locaties" }
        if c.contains("vnog") || c.contains("veiligheidsregio") || c.contains("safety") { return "veiligheidsregio" }
        if c.contains("politie") || c.contains("police") || c.contains("misdaad") { return "politie" }
        if c.contains("brandweer") || c.contains("fire") || c.contains("nipv") { return "brandweer" }
        if c.contains("ambu") || c.contains("rav") || c.contains("witte") { return "ambulance" }
        return "overig"
    }

    static func == (a: DataBron, b: DataBron) -> Bool { a.raw == b.raw }
    func hash(into h: inout Hasher) { h.combine(id) }
}

enum DataBronStijl {
    struct Categorie: Identifiable { let id: String; let naam: String; let icoon: String }
    static let categorieen: [Categorie] = [
        .init(id: "p2000", naam: "P2000", icoon: "aalerts_tegel_p2000"), .init(id: "politie", naam: "Politie", icoon: "aalerts_icon_politie"),
        .init(id: "brandweer", naam: "Brandweer", icoon: "aalerts_icon_brandweer"), .init(id: "ambulance", naam: "Ambulance", icoon: "aalerts_icon_ambulance"),
        .init(id: "helikopters", naam: "Helikopters", icoon: "aalerts_icon_traumaheli"),
        .init(id: "locaties", naam: "Hulpdienstlocaties", icoon: "aalerts_rond_brandweer"),
        .init(id: "veiligheidsregio", naam: "Veiligheidsregio's", icoon: "aalerts_tegel_veiligheidsregios"),
        .init(id: "overig", naam: "Overige", icoon: "aalerts_tegel_p2000"),
    ]

    static func icoon(_ b: DataBron) -> String {
        if b.id.lowercased().contains("vnog") { return "aalerts_icon_vnog" }
        return categorieen.first { $0.id == b.categorie }?.icoon ?? "aalerts_tegel_p2000"
    }

    /// Soort status: wacht op publicatie (volgens planning) is uitdrukkelijk geen storing.
    static func soort(_ s: String) -> String {
        switch s {
        case "ok", "operational", "live", "ongewijzigd": "ok"
        case "degraded", "degraded_performance", "warn", "vertraagd": "verstoord"
        case "partial", "partial_outage": "gedeeltelijk"
        case "down", "fout", "error", "major_outage", "storing": "storing"
        case "maint", "maintenance", "onderhoud": "onderhoud"
        case "wacht", "wacht_op_publicatie", "gepland", "geen_nieuwe_publicatie", "scheduled": "wacht"
        case "onbekend": "onbekend"
        case "bezig", "sync": "bezig"
        case "uit", "inactief": "uit"
        case "onbeschikbaar", "niet_beschikbaar": "onbeschikbaar"
        default: "geen"
        }
    }

    static func label(_ s: String) -> LocalizedStringKey {
        switch soort(s) {
        case "ok": "Werkt"
        case "verstoord": "Verstoord"
        case "gedeeltelijk": "Gedeeltelijke storing"
        case "storing": "Storing"
        case "onderhoud": "Onderhoud"
        case "wacht": "Wacht op publicatie"
        case "bezig": "Synchroniseert"
        case "uit": "Uit"
        case "onbeschikbaar": "Niet beschikbaar"
        case "onbekend": "Nog geen gegevens"
        default: "Geen gegevens"
        }
    }

    static func kleur(_ s: String) -> Color {
        switch soort(s) {
        case "ok": Color(red: 0.086, green: 0.639, blue: 0.290)
        case "verstoord": .orange
        case "gedeeltelijk": Color(red: 0.918, green: 0.345, blue: 0.047)
        case "storing": Theme.red
        case "onderhoud", "bezig": .blue
        case "wacht": Color(red: 0.392, green: 0.455, blue: 0.545)
        default: .gray
        }
    }

    static func type(_ t: String?) -> String {
        guard let t else { return "–" }
        let namen = ["api": "API", "rss": "RSS", "odata": "OData", "csv": "CSV", "xlsx": "Excel", "excel": "Excel", "json": "JSON",
                     "website": "Website", "html": "Website", "p2000": "P2000-stroom", "adsb": "ADS-B", "import": "Handmatige import",
                     "geojson": "GeoJSON", "wfs": "WFS"]
        return namen[t.lowercased()] ?? t
    }

    static func notificatie(_ k: String) -> String {
        switch k {
        case "gebruikers": String(localized: "Pushmeldingen naar gebruikers (bij nieuwe gegevens van deze bron)")
        case "beheer": String(localized: "Beheer-push bij een storing van deze bron")
        default: k
        }
    }

    struct Interval: Identifiable { let id: Int; let naam: LocalizedStringKey }
    static let intervallen: [Interval] = [
        .init(id: 5, naam: "Elke 5 minuten"), .init(id: 15, naam: "Elke 15 minuten"), .init(id: 60, naam: "Elk uur"),
        .init(id: 360, naam: "Elke 6 uur"), .init(id: 1440, naam: "Dagelijks"), .init(id: 10080, naam: "Wekelijks"),
        .init(id: 43200, naam: "Maandelijks"),
    ]

    static func duur(_ ms: Double?) -> String {
        guard let ms else { return "–" }
        if ms < 1000 { return "\(Int(ms)) ms" }
        if ms < 60000 { return (ms / 1000).formatted(.number.precision(.fractionLength(1))) + " s" }
        return "\(Int(ms) / 60000) min \(Int(ms) % 60000 / 1000) s"
    }

    static func tijd(_ iso: String?) -> String {
        guard let iso, let d = Fmt.parse(iso) else { return "–" }
        return "\(Fmt.dateTime(d)) (\(Fmt.relative(iso)))"
    }
}

// MARK: - API

extension BeheerAPI {
    private struct Leeg: Encodable {}

    /// GET /v1/admin/sources → {bijgewerkt, bronnen[], politie_wachtrij}.
    func databronnen(token: String) async throws -> (bronnen: [DataBron], wachtrij: [String: JSONWaarde]) {
        let w: JSONWaarde = try await getJSON("v1/admin/sources", token: token)
        return (lijst(w, ["bronnen", "sources", "items"]).map(DataBron.init(raw:)), w["politie_wachtrij"]?.object ?? [:])
    }
    func databronAanpassen(_ id: String, _ body: JSONWaarde, token: String) async throws {
        let _: JSONWaarde = try await sendJSON("PATCH", "v1/admin/sources/\(id)", body: body, token: token)
    }
    func databronSync(_ id: String, historisch: (vanaf: String, tot: String?)? = nil, token: String) async throws -> JSONWaarde {
        if let h = historisch {
            var o: [String: JSONWaarde] = ["historisch": .bool(true), "vanaf": .string(h.vanaf)]
            o["tot"] = h.tot.map { .string($0) } ?? .null
            return try await sendJSON("POST", "v1/admin/sources/\(id)/sync", body: JSONWaarde.object(o), token: token)
        }
        return try await sendJSON("POST", "v1/admin/sources/\(id)/sync", body: Leeg(), token: token)
    }
    func databronTest(_ id: String, token: String) async throws -> JSONWaarde {
        try await sendJSON("POST", "v1/admin/sources/\(id)/test", body: Leeg(), token: token)
    }
    func databronResponse(_ id: String, token: String) async throws -> JSONWaarde {
        try await getJSON("v1/admin/sources/\(id)/response", token: token)
    }
    /// {fouten[], syncs[], versies[]}
    func databronLogs(_ id: String, token: String) async throws -> JSONWaarde {
        try await getJSON("v1/admin/sources/\(id)/logs", token: token)
    }
    func imports(token: String) async throws -> [JSONWaarde] {
        lijst(try await getJSON("v1/admin/imports", token: token), ["imports", "items"])
    }

    /// CSV/Excel naar /v1/admin/import/validate of /v1/admin/import (multipart: bron, dataset, bestand).
    func importeer(valideren: Bool, bron: String, dataset: String, bestand: Data?, naam: String, validatieID: String?,
                   token: String) async throws -> JSONWaarde {
        let grens = "AAlerts-\(UUID().uuidString)"
        var body = Data()
        func veld(_ k: String, _ v: String) {
            body.append(Data("--\(grens)\r\nContent-Disposition: form-data; name=\"\(k)\"\r\n\r\n\(v)\r\n".utf8))
        }
        veld("bron", bron)
        veld("dataset", dataset)
        if let validatieID { veld("validatie_id", validatieID) }
        let ext = (naam as NSString).pathExtension.lowercased()
        let mime = ext == "csv" ? "text/csv" : "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
        let veilig = naam.replacingOccurrences(of: "\"", with: "")
        // Met een validatie_id importeert de server de al gecontroleerde rijen (1 uur geldig), zonder nieuwe upload.
        if let bestand {
            body.append(Data("--\(grens)\r\nContent-Disposition: form-data; name=\"bestand\"; filename=\"\(veilig)\"\r\nContent-Type: \(mime)\r\n\r\n".utf8))
            body.append(bestand)
            body.append(Data("\r\n".utf8))
        }
        body.append(Data("--\(grens)--\r\n".utf8))

        var req = URLRequest(url: Self.base.appendingPathComponent(valideren ? "v1/admin/import/validate" : "v1/admin/import"))
        req.httpMethod = "POST"
        req.timeoutInterval = 120
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("multipart/form-data; boundary=\(grens)", forHTTPHeaderField: "Content-Type")
        let (data, response) = try await URLSession.shared.upload(for: req, from: body)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let w = (try? JSONDecoder().decode(JSONWaarde.self, from: data)) ?? .null
        // 422: import geweigerd, met hetzelfde antwoord als de validatie (geldig:false, fouten).
        if status == 422, w["geldig"] != nil { return w }
        guard (200..<300).contains(status) else {
            let m = w["error"]?.string ?? ""
            if status == 401 { throw APIError.unauthorized(m.isEmpty ? "Niet ingelogd" : m) }
            throw APIError.server(status, m)
        }
        return w
    }
}

// MARK: - Overzicht

struct DatabronnenView: View {
    @Environment(Session.self) private var session
    @State private var bronnen: [DataBron] = []
    @State private var wachtrij: [String: JSONWaarde] = [:]
    @State private var geladen = false
    @State private var error: String?
    @State private var zoek = ""
    @State private var filter = ""
    @State private var importOpen = false
    @State private var historieOpen = false

    private var zichtbaar: [DataBron] {
        let z = zoek.lowercased()
        return bronnen.filter { b in
            (filter.isEmpty || b.categorie == filter)
                && (z.isEmpty || "\(b.naam) \(b.id) \(b.url?.absoluteString ?? "") \(b.regio ?? "")".lowercased().contains(z))
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if let error { ErrorBanner(text: error).listRowInsets(EdgeInsets()).listRowBackground(Color.clear) }
                if geladen {
                    if !wachtrij.isEmpty {
                        Section("Historische import Politie Open Data") {
                            ForEach(wachtrij.keys.sorted(), id: \.self) { ds in
                                let j = wachtrij[ds]!
                                LabeledContent(ds) {
                                    Text("\(j["vanaf"]?.string ?? "–") · \(j["klaar"]?.int ?? 0) klaar, \(j["open"]?.int ?? 0) open · \(j["nieuw"]?.int ?? 0) nieuw")
                                        .font(.caption).monospacedDigit()
                                }
                            }
                        }
                    }
                    Section { samenvatting } footer: {
                        Text("Wacht op publicatie betekent dat de bron volgens haar planning nog geen nieuwe cijfers heeft (bijvoorbeeld een jaarlijkse dataset). Dat is geen storing en staat op de statuspagina niet in het rood.")
                    }
                    ForEach(DataBronStijl.categorieen) { cat in
                        let rijen = sorteer(zichtbaar.filter { $0.categorie == cat.id }, cat.id)
                        if !rijen.isEmpty {
                            Section {
                                ForEach(rijen) { b in
                                    NavigationLink(value: b) { DataBronRij(bron: b) }
                                }
                            } header: {
                                HStack(spacing: 8) {
                                    Image(cat.icoon).resizable().scaledToFit().frame(width: 18, height: 18)
                                    Text(LocalizedStringKey(cat.naam))
                                    Text("\(rijen.count)").foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    if zichtbaar.isEmpty {
                        Text(bronnen.isEmpty ? "De API geeft nog geen databronnen terug." : "Geen bronnen die passen bij de filter.")
                            .foregroundStyle(.secondary)
                    }
                } else if error == nil {
                    ProgressView().frame(maxWidth: .infinity).padding(.vertical, 40)
                }
            }
            .navigationTitle("Databronnen")
            .navigationDestination(for: DataBron.self) { b in
                DatabronDetailView(bron: b, alle: bronnen) { await load() }
            }
            .searchable(text: $zoek, prompt: Text("Zoek op naam, id, URL of regio"))
            .toolbar {
                ToolbarItemGroup {
                    Menu {
                        Picker("Categorie", selection: $filter) {
                            Text("Alle categorieën").tag("")
                            ForEach(DataBronStijl.categorieen) { Text(LocalizedStringKey($0.naam)).tag($0.id) }
                        }
                    } label: {
                        Label("Categorie", systemImage: filter.isEmpty ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
                    }
                    Menu {
                        Button { importOpen = true } label: { Label("Bestand importeren", systemImage: "square.and.arrow.down") }
                        Button { historieOpen = true } label: { Label("Importgeschiedenis", systemImage: "clock.arrow.circlepath") }
                    } label: {
                        Label("Importeren", systemImage: "tray.and.arrow.down")
                    }
                    Button { Task { await load() } } label: { Label("Vernieuwen", systemImage: "arrow.clockwise") }
                }
            }
            .refreshable { await load() }
            .sheet(isPresented: $importOpen) { ImportView(bronnen: bronnen.filter(\.isImport).isEmpty ? bronnen : bronnen.filter(\.isImport), gekozen: nil) { await load() } }
            .sheet(isPresented: $historieOpen) { ImportHistorieView() }
            .task {
                while !Task.isCancelled {
                    await load()
                    try? await Task.sleep(for: .seconds(60))
                }
            }
        }
    }

    private func sorteer(_ l: [DataBron], _ cat: String) -> [DataBron] {
        cat == "veiligheidsregio"
            ? l.sorted { ($0.regio ?? $0.id).localizedStandardCompare($1.regio ?? $1.id) == .orderedAscending }
            : l
    }

    private var samenvatting: some View {
        let s = bronnen.map { DataBronStijl.soort($0.status) }
        let tegels: [(LocalizedStringKey, Int, Color)] = [
            ("Databronnen", bronnen.count, .primary),
            ("Werken", s.filter { $0 == "ok" }.count, DataBronStijl.kleur("ok")),
            ("Wacht op publicatie", s.filter { $0 == "wacht" }.count, DataBronStijl.kleur("wacht")),
            ("Verstoord", s.filter { $0 == "verstoord" || $0 == "gedeeltelijk" }.count, .orange),
            ("Storing", s.filter { $0 == "storing" }.count, Theme.red),
            ("Niet beschikbaar", s.filter { $0 == "onbeschikbaar" }.count, .gray),
        ]
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 10)], spacing: 10) {
            ForEach(Array(tegels.enumerated()), id: \.offset) { _, t in
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(t.1)").font(.system(size: 26, weight: .black, design: .rounded)).foregroundStyle(t.2).monospacedDigit()
                    Text(t.0).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.vertical, 4)
    }

    private func load() async {
        do {
            let r = try await session.call { try await BeheerAPI.shared.databronnen(token: $0) }
            bronnen = r.bronnen
            wachtrij = r.wachtrij
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
        geladen = true
    }
}

struct DataBronRij: View {
    let bron: DataBron
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(DataBronStijl.icoon(bron)).resizable().scaledToFit().frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(bron.naam).font(.callout.weight(.semibold))
                    if let r = bron.regio { Text(r).font(.caption2.bold()).padding(.horizontal, 5).background(.blue.opacity(0.15), in: Capsule()) }
                    if bron.verborgen { Image(systemName: "eye.slash").font(.caption).foregroundStyle(.secondary) }
                }
                Text(verbatim: "\(DataBronStijl.type(bron.type)) · \(String(localized: "laatste sync")) \(Fmt.relative(bron.laatsteSync))\(bron.nieuwste.map { " · t/m \($0)" } ?? "")")
                    .font(.caption).foregroundStyle(.secondary)
                if DataBronStijl.soort(bron.status) == "onbeschikbaar", let r = bron.reden {
                    Text(r).font(.caption).foregroundStyle(.secondary).lineLimit(3)
                } else if let f = bron.fout, !["ok", "wacht"].contains(DataBronStijl.soort(bron.status)) {
                    Text(f).font(.caption).foregroundStyle(Theme.red).lineLimit(3)
                }
            }
            Spacer(minLength: 6)
            HStack(spacing: 5) {
                Circle().fill(DataBronStijl.kleur(bron.status)).frame(width: 9, height: 9)
                Text(DataBronStijl.label(bron.status)).font(.caption.weight(.semibold)).foregroundStyle(DataBronStijl.kleur(bron.status))
            }
            .fixedSize()
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Detail

struct DatabronDetailView: View {
    @Environment(Session.self) private var session
    let bron: DataBron
    let alle: [DataBron]
    let opgeslagen: () async -> Void

    @State private var actief = true
    @State private var verborgen = false
    @State private var interval: Int?
    @State private var features: [DataBron.Schakelaar] = []
    @State private var tabs: [DataBron.Schakelaar] = []
    @State private var notificaties: [DataBron.Schakelaar] = []
    @State private var bezig: String?
    @State private var melding: String?
    @State private var uitvoer: Uitvoer?
    @State private var historischOpen = false
    @State private var importOpen = false
    @State private var vanaf = ""
    @State private var tot = ""
    @State private var cfgURL = ""
    @State private var cfgType = "rss"
    @State private var cfgSoort = "incident"

    struct Uitvoer: Identifiable { let id = UUID(); let titel: String; let tekst: String }

    var body: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    Image(DataBronStijl.icoon(bron)).resizable().scaledToFit().frame(width: 40, height: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(bron.naam).font(.headline)
                        Text(bron.id).font(.caption.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
                    }
                    Spacer()
                    Text(DataBronStijl.label(bron.status)).font(.caption.bold()).foregroundStyle(DataBronStijl.kleur(bron.status))
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(DataBronStijl.kleur(bron.status).opacity(0.15), in: Capsule())
                }
                if DataBronStijl.soort(bron.status) == "onbeschikbaar", let r = bron.reden {
                    Label(r, systemImage: "info.circle").font(.callout)
                }
                if let f = bron.fout { Label(f, systemImage: "exclamationmark.triangle.fill").font(.callout).foregroundStyle(Theme.red) }
                if let melding { Text(melding).font(.callout).foregroundStyle(.secondary) }
            }

            Section("Gegevens") {
                if let u = bron.url { Link(destination: u) { LabeledContent("URL") { Text(u.absoluteString).lineLimit(2) } } }
                else { LabeledContent("URL", value: "–") }
                LabeledContent("Type koppeling", value: DataBronStijl.type(bron.type))
                if let r = bron.regio { LabeledContent("Veiligheidsregio", value: [r, bron.regioNaam].compactMap { $0 }.joined(separator: " · ")) }
                LabeledContent("Frequentie", value: bron.frequentie ?? "–")
                LabeledContent("Laatste synchronisatie", value: DataBronStijl.tijd(bron.laatsteSync))
                LabeledContent("Laatste geslaagde synchronisatie", value: DataBronStijl.tijd(bron.laatsteSucces))
                LabeledContent("Volgende synchronisatie", value: DataBronStijl.tijd(bron.volgendeSync))
                LabeledContent("Duur laatste synchronisatie", value: DataBronStijl.duur(bron.duurMs))
                LabeledContent("Records geïmporteerd", value: bron.records("geimporteerd")?.formatted() ?? "–")
                LabeledContent("Records gewijzigd", value: bron.records("gewijzigd")?.formatted() ?? "–")
                if let t = bron.records("totaal") { LabeledContent("Records totaal", value: t.formatted()) }
                LabeledContent("Nieuwste gegevensperiode", value: bron.nieuwste ?? "–")
                LabeledContent("Oudste gegevensperiode", value: bron.oudste ?? "–")
                LabeledContent("Fouten (24 uur)", value: bron.fouten24u?.formatted() ?? "–")
                if let w = bron.website { Link(destination: w) { LabeledContent("Website") { Text(w.absoluteString).lineLimit(2) } } }
                if let v = bron.voorwaarden { LabeledContent("Voorwaarden", value: v) }
                if let o = bron.opmerking { LabeledContent("Opmerking", value: o) }
                LabeledContent("Licentie", value: bron.licentie ?? "–")
                LabeledContent("Bronvermelding", value: bron.bronvermelding ?? "–")
            }

            Section {
                Toggle("Bron actief (synchroniseren)", isOn: $actief)
                Toggle("Verbergen in de apps en op de website", isOn: $verborgen)
                Picker("Synchronisatie-interval", selection: $interval) {
                    if bron.interval == nil { Text("Standaard (\(bron.frequentie ?? "server"))").tag(Int?.none) }
                    ForEach(DataBronStijl.intervallen) { Text($0.naam).tag(Int?.some($0.id)) }
                    if let i = bron.interval, !DataBronStijl.intervallen.contains(where: { $0.id == i }) {
                        Text("Elke \(i) minuten").tag(Int?.some(i))
                    }
                }
            } header: { Text("Instellingen") }

            if !features.isEmpty {
                Section("Functies van deze bron") {
                    ForEach($features) { $f in Toggle(f.label, isOn: $f.aan) }
                }
            }
            if !tabs.isEmpty {
                Section {
                    ForEach($tabs) { $t in
                        Toggle(isOn: $t.aan) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(t.label)
                                if !t.beschikbaar { Text(t.reden ?? String(localized: "Geen gegevens van de bron")).font(.caption).foregroundStyle(.secondary) }
                            }
                        }
                        .disabled(!t.beschikbaar)
                    }
                } header: { Text("Onderdelen in de app") } footer: {
                    Text("Uitzetten = verbergen in de apps en op de website. Onderdelen zonder gegevens zijn altijd verborgen.")
                }
            }
            if bron.categorie == "veiligheidsregio" {
                Section {
                    TextField("Feed-URL (https)", text: $cfgURL)
                        .autocorrectionDisabled()
                    Picker("Type", selection: $cfgType) { Text("RSS").tag("rss"); Text("JSON").tag("json") }
                    Picker("Soort", selection: $cfgSoort) { Text("Incidenten").tag("incident"); Text("Nieuws").tag("nieuws") }
                } header: { Text("Koppeling van deze veiligheidsregio") } footer: {
                    Text("Leeg = geen feed (de regio blijft uit). Alleen openbare feeds.")
                }
            }
            Section("Notificaties") {
                ForEach($notificaties) { $n in Toggle(n.label, isOn: $n.aan) }
            }
            Section {
                Button { Task { await opslaan() } } label: { Label("Opslaan", systemImage: "checkmark.circle") }
                    .disabled(bezig != nil)
            }

            Section("Acties") {
                actie("Nu synchroniseren", "arrow.triangle.2.circlepath", "sync") {
                    let r = try await session.call { try await BeheerAPI.shared.databronSync(bron.id, token: $0) }
                    melding = String(localized: "Synchronisatie gestart")
                    uitvoer = .init(titel: String(localized: "Synchroniseren"), tekst: r.pretty)
                }
                actie("Verbinding testen", "network", "test") {
                    let r = try await session.call { try await BeheerAPI.shared.databronTest(bron.id, token: $0) }
                    let ok = r["ok"]?.bool ?? r["bereikbaar"]?.bool ?? true
                    let extra = [r["status"]?.int.map { "HTTP \($0)" }, r["duur_ms"]?.int.map { "\($0) ms" }, r["fout"]?.string].compactMap { $0 }
                    melding = (ok ? String(localized: "Verbinding werkt") : String(localized: "Verbinding mislukt")) + (extra.isEmpty ? "" : " · " + extra.joined(separator: " · "))
                    uitvoer = .init(titel: String(localized: "Verbinding testen"), tekst: r.pretty)
                }
                actie("API-response bekijken", "curlybraces", "response") {
                    let r = try await session.call { try await BeheerAPI.shared.databronResponse(bron.id, token: $0) }
                    uitvoer = .init(titel: String(localized: "API-response"), tekst: String(r.pretty.prefix(200_000)))
                }
                actie("Foutlogs", "doc.text.magnifyingglass", "logs") {
                    let r = try await session.call { try await BeheerAPI.shared.databronLogs(bron.id, token: $0) }
                    let fouten = r.array ?? r["fouten"]?.array ?? []
                    let syncs = r["syncs"]?.array ?? []
                    let versies = r["versies"]?.array ?? []
                    let tijd: (JSONWaarde?) -> String = { w in w?.string.flatMap(Fmt.parse).map(Fmt.dateTime) ?? "" }
                    var delen = [fouten.isEmpty ? String(localized: "Geen foutlogs.") : fouten.map { x in
                        let n = x["niveau"]?.string ?? "info"
                        let b = x["bericht"]?.string ?? x["tekst"]?.string ?? ""
                        let c = x["context"].map { $0.string ?? $0.pretty } ?? ""
                        return "[\(n)] \(tijd(x["at"] ?? x["tijd"]))\n\(b)\(c.isEmpty ? "" : "\n\(c)")"
                    }.joined(separator: "\n\n")]
                    if !syncs.isEmpty {
                        delen.append(String(localized: "Synchronisaties") + "\n" + syncs.map { x in
                            "\(tijd(x["start"]))  \(x["soort"]?.string ?? "")  \(x["ok"]?.bool == true ? "ok" : "fout \(x["fout"]?.string ?? "")")  +\(x["nieuw"]?.int ?? 0) ~\(x["gewijzigd"]?.int ?? 0) =\(x["totaal"]?.int ?? 0)"
                        }.joined(separator: "\n"))
                    }
                    if !versies.isEmpty {
                        delen.append(String(localized: "Datasetversies") + "\n" + versies.map { x in
                            "\(x["dataset"]?.string ?? "") \(x["versie"]?.string ?? "") \(x["reden"]?.string ?? "")"
                        }.joined(separator: "\n"))
                    }
                    let tekst = delen.joined(separator: "\n\n— — —\n\n")
                    uitvoer = .init(titel: String(localized: "Foutlogs"), tekst: tekst)
                }
                if bron.id == "politie_open_data" {
                    Button { historischOpen = true } label: { Label("Historische import…", systemImage: "clock.arrow.circlepath") }
                }
                if bron.isImport {
                    Button { importOpen = true } label: { Label("Bestand importeren…", systemImage: "square.and.arrow.down") }
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle(bron.naam)
        .onAppear(perform: vul)
        .sheet(item: $uitvoer) { u in TekstSheet(titel: u.titel, tekst: u.tekst) }
        .sheet(isPresented: $importOpen) { ImportView(bronnen: alle.filter(\.isImport), gekozen: bron.id) { await opgeslagen() } }
        .alert("Historische import", isPresented: $historischOpen) {
            TextField("Vanaf (jaar, vanaf 2012)", text: $vanaf)
            TextField("Tot en met (leeg = nu)", text: $tot)
            Button("Annuleer", role: .cancel) {}
            Button("Start") { Task { await historisch() } }
        } message: {
            Text("Haalt oudere perioden op bij de bron. Tijdens deze import gaan er geen pushmeldingen naar gebruikers.")
        }
    }

    private func actie(_ titel: LocalizedStringKey, _ icoon: String, _ id: String, _ werk: @escaping () async throws -> Void) -> some View {
        Button {
            Task {
                bezig = id
                do { try await werk() } catch { melding = error.localizedDescription }
                bezig = nil
            }
        } label: {
            HStack {
                Label(titel, systemImage: icoon)
                if bezig == id { Spacer(); ProgressView().controlSize(.small) }
            }
        }
        .disabled(bezig != nil)
    }

    private func vul() {
        actief = bron.actief
        verborgen = bron.verborgen
        interval = bron.interval
        features = bron.features
        tabs = bron.tabs
        notificaties = bron.notificaties
        vanaf = "2012"
        cfgURL = bron.configURL
        cfgType = bron.configType
        cfgSoort = bron.configSoort
    }

    private func opslaan() async {
        bezig = "opslaan"
        var o: [String: JSONWaarde] = ["actief": .bool(actief), "verborgen": .bool(verborgen)]
        if let interval { o["interval_min"] = .number(Double(interval)) }
        if bron.categorie == "veiligheidsregio" {
            o["config"] = .object(["url": .string(cfgURL.trimmingCharacters(in: .whitespaces)), "type": .string(cfgType), "soort": .string(cfgSoort)])
        }
        if !features.isEmpty { o["features"] = .object(Dictionary(uniqueKeysWithValues: features.map { ($0.id, .bool($0.aan)) })) }
        if !tabs.isEmpty { o["verborgen_tabs"] = .array(tabs.filter { $0.beschikbaar && !$0.aan }.map { .string($0.id) }) }
        // Zelfde vorm terug als de API gaf: een object met schakelaars, of één bool.
        if bron.raw["notificaties"]?.object != nil {
            o["notificaties"] = .object(Dictionary(uniqueKeysWithValues: notificaties.map { ($0.id, .bool($0.aan)) }))
        } else {
            o["notificaties"] = .bool(notificaties.first?.aan ?? true)
        }
        do {
            try await session.call { try await BeheerAPI.shared.databronAanpassen(bron.id, .object(o), token: $0) }
            melding = String(localized: "Opgeslagen")
            await opgeslagen()
        } catch {
            melding = error.localizedDescription
        }
        bezig = nil
    }

    private func historisch() async {
        let v = vanaf.trimmingCharacters(in: .whitespaces)
        guard !v.isEmpty else { return }
        bezig = "historisch"
        do {
            let t = tot.trimmingCharacters(in: .whitespaces)
            let r = try await session.call { try await BeheerAPI.shared.databronSync(bron.id, historisch: (v, t.isEmpty ? nil : t), token: $0) }
            melding = String(localized: "Historische import gestart")
            uitvoer = .init(titel: String(localized: "Historische import"), tekst: r.pretty)
        } catch {
            melding = error.localizedDescription
        }
        bezig = nil
    }
}

struct TekstSheet: View {
    @Environment(\.dismiss) private var dismiss
    let titel: String
    let tekst: String
    var body: some View {
        NavigationStack {
            ScrollView([.vertical, .horizontal]) {
                Text(tekst.isEmpty ? "–" : tekst)
                    .font(.system(.footnote, design: .monospaced))
                    .textSelection(.enabled)
                    .padding()
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .navigationTitle(titel)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Klaar") { dismiss() } }
                ToolbarItem { ShareLink(item: tekst) { Label("Delen", systemImage: "square.and.arrow.up") } }
            }
        }
    }
}

// MARK: - CSV/Excel-import met validatie vooraf

struct ImportView: View {
    @Environment(Session.self) private var session
    @Environment(\.dismiss) private var dismiss
    let bronnen: [DataBron]
    let gekozen: String?
    let klaar: () async -> Void

    @State private var bron = ""
    @State private var dataset = ""
    @State private var bestand: (naam: String, data: Data)?
    @State private var kiezen = false
    @State private var bezig = false
    @State private var resultaat: JSONWaarde?
    @State private var geldig = false
    @State private var error: String?

    private static let typen: [UTType] = [.commaSeparatedText, UTType(filenameExtension: "xlsx")].compactMap { $0 }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Databron", selection: $bron) {
                        ForEach(bronnen) { Text($0.naam).tag($0.id) }
                    }
                    TextField("Dataset (bijv. responstijden-2025)", text: $dataset)
                        .autocorrectionDisabled()
                    let sets = bronnen.first { $0.id == bron }?.datasets ?? []
                    if !sets.isEmpty {
                        Menu("Kies een bekende dataset") { ForEach(sets, id: \.self) { s in Button(s) { dataset = s } } }
                    }
                    Button { kiezen = true } label: {
                        LabeledContent { Text(bestand?.naam ?? String(localized: "Kies…")).lineLimit(1) } label: {
                            Label("Bestand (.csv of .xlsx, max. 10 MB)", systemImage: "doc")
                        }
                    }
                } footer: {
                    Text("Eerst valideren: de server controleert kolommen, perioden, gebiedscodes en dubbelingen en laat zien wat er verandert. Pas daarna kun je importeren. Tijdens een import gaan er geen pushmeldingen naar gebruikers.\n\nKolommen: dataset, geo_code (CBS-code of 4 cijfers = gemeente), geo_naam, categorie, subcategorie, meting, periode (JJJJ, JJJJ-MM of JJJJ-Kn, of een kolom jaar), waarde (leeg = onbekend), eenheid, voorlopig.")
                }
                if let error { Section { Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Theme.red) } }
                if let r = resultaat { validatie(r) }
                Section {
                    Button { Task { await stuur(valideren: true) } } label: { Label("Valideren", systemImage: "checkmark.seal") }
                        .disabled(bezig || bestand == nil || bron.isEmpty || dataset.trimmingCharacters(in: .whitespaces).isEmpty)
                    Button { Task { await stuur(valideren: false) } } label: { Label("Importeren", systemImage: "square.and.arrow.down.fill") }
                        .disabled(bezig || !geldig)
                    if bezig { ProgressView() }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Bestand importeren")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Annuleer") { dismiss() } } }
            .fileImporter(isPresented: $kiezen, allowedContentTypes: Self.typen) { r in
                guard case .success(let url) = r else { return }
                let toegang = url.startAccessingSecurityScopedResource()
                defer { if toegang { url.stopAccessingSecurityScopedResource() } }
                if let d = try? Data(contentsOf: url) { bestand = (url.lastPathComponent, d); opnieuw() }
                else { error = String(localized: "Kan dit bestand niet lezen") }
            }
            .onAppear { if bron.isEmpty { bron = gekozen ?? bronnen.first?.id ?? "" } }
            .onChange(of: bron) { opnieuw() }
            .onChange(of: dataset) { opnieuw() }
        }
    }

    private func opnieuw() { geldig = false; resultaat = nil }

    @ViewBuilder private func validatie(_ r: JSONWaarde) -> some View {
        let fouten = r["fouten"]?.array ?? r["errors"]?.array ?? []
        let waarsch = r["waarschuwingen"]?.array ?? r["warnings"]?.array ?? []
        let voorbeeld = r["voorbeeld"]?.array ?? r["preview"]?.array ?? []
        let ok = geldig
        Section("Resultaat van de validatie") {
            Label(ok ? "Bestand is geldig" : "Bestand bevat fouten", systemImage: ok ? "checkmark.circle.fill" : "xmark.octagon.fill")
                .foregroundStyle(ok ? DataBronStijl.kleur("ok") : Theme.red)
            if let n = r["rijen"]?.int { LabeledContent("Rijen", value: n.formatted()) }
            if let n = r["nieuw"]?.int { LabeledContent("Nieuw", value: n.formatted()) }
            if let n = r["gewijzigd"]?.int { LabeledContent("Gewijzigd", value: n.formatted()) }
            if let n = r["ongewijzigd"]?.int { LabeledContent("Ongewijzigd", value: n.formatted()) }
            if let p = r["periode"] {
                LabeledContent("Periode", value: p.string ?? "\(p["van"]?.string ?? "?") – \(p["tot"]?.string ?? "?")")
            }
        }
        if !fouten.isEmpty {
            Section("Fouten (\(fouten.count))") {
                ForEach(Array(fouten.prefix(200).enumerated()), id: \.offset) { _, f in Text(regel(f)).font(.caption).foregroundStyle(Theme.red) }
            }
        }
        if !waarsch.isEmpty {
            Section("Waarschuwingen (\(waarsch.count))") {
                ForEach(Array(waarsch.prefix(100).enumerated()), id: \.offset) { _, f in Text(regel(f)).font(.caption) }
            }
        }
        if !voorbeeld.isEmpty {
            Section("Voorbeeld") {
                ForEach(Array(voorbeeld.prefix(20).enumerated()), id: \.offset) { _, rij in
                    Text(rij.array.map { $0.map { $0.string ?? "" }.joined(separator: " · ") }
                         ?? rij.object.map { o in o.keys.sorted().map { "\($0): \(o[$0]?.string ?? "")" }.joined(separator: " · ") } ?? "")
                        .font(.caption.monospaced()).lineLimit(3)
                }
            }
        }
    }

    private func regel(_ f: JSONWaarde) -> String {
        if let s = f.string { return s }
        let rij = f["rij"]?.string.map { String(localized: "rij \($0)") + ": " } ?? ""
        let kol = f["kolom"]?.string.map { "\($0) – " } ?? ""
        return rij + kol + (f["tekst"]?.string ?? f["bericht"]?.string ?? f["message"]?.string ?? "")
    }

    private func stuur(valideren: Bool) async {
        guard let bestand else { return }
        bezig = true
        error = nil
        let ds = dataset.trimmingCharacters(in: .whitespaces)
        let vid = resultaat?["validatie_id"]?.string ?? resultaat?["id"]?.string
        do {
            let r = try await session.call {
                try await BeheerAPI.shared.importeer(valideren: valideren, bron: bron, dataset: ds, bestand: valideren || vid == nil ? bestand.data : nil,
                                                     naam: bestand.naam, validatieID: valideren ? nil : vid, token: $0)
            }
            if valideren {
                let fouten = r["fouten"]?.array ?? r["errors"]?.array ?? []
                resultaat = r
                geldig = (r["geldig"]?.bool ?? r["ok"]?.bool ?? fouten.isEmpty) && fouten.isEmpty
            } else if r["geldig"]?.bool == false {
                resultaat = r
                geldig = false
                error = String(localized: "Import geweigerd: het bestand bevat fouten")
            } else {
                await klaar()
                dismiss()
            }
        } catch {
            self.error = error.localizedDescription
        }
        bezig = false
    }
}

struct ImportHistorieView: View {
    @Environment(Session.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var items: [JSONWaarde]?
    @State private var error: String?

    private static func importStatusKleur(_ status: String?) -> Color {
        let s: String = status ?? ""
        return s.range(of: "fout|mislukt|error", options: .regularExpression) != nil ? Theme.red : .secondary
    }

    private static func importRegel(_ i: JSONWaarde) -> String {
        var delen: [String] = []
        let tijd: String? = i["tijd"]?.string ?? i["at"]?.string ?? i["created_at"]?.string
        if let t = tijd, let d = Fmt.parse(t) { delen.append(Fmt.dateTime(d)) }
        if let b = i["bestand"]?.string { delen.append(b) }
        let aantal: Int? = i["geimporteerd"]?.int ?? i["rijen"]?.int
        if let n = aantal { delen.append(String(localized: "\(n) records")) }
        if let g = i["gewijzigd"]?.int { delen.append(String(localized: "\(g) gewijzigd")) }
        return delen.joined(separator: " · ")
    }

    @ViewBuilder private func importRij(_ i: JSONWaarde) -> some View {
        let titel: String = [i["bron"]?.string, i["dataset"]?.string].compactMap { $0 }.joined(separator: " · ")
        let status: String? = i["status"]?.string
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(titel).font(.callout.weight(.semibold))
                Spacer()
                Text(status ?? "–").font(.caption.bold()).foregroundStyle(Self.importStatusKleur(status))
            }
            Text(Self.importRegel(i)).font(.caption).foregroundStyle(.secondary)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if let error { ErrorBanner(text: error) }
                if let items {
                    if items.isEmpty { Text("Nog geen imports.").foregroundStyle(.secondary) }
                    ForEach(Array(items.enumerated()), id: \.offset) { _, i in
                        importRij(i)
                    }
                } else if error == nil {
                    ProgressView().frame(maxWidth: .infinity)
                }
            }
            .navigationTitle("Importgeschiedenis")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Klaar") { dismiss() } } }
            .task {
                do { items = try await session.call { try await BeheerAPI.shared.imports(token: $0) } }
                catch { self.error = error.localizedDescription }
            }
        }
    }
}
