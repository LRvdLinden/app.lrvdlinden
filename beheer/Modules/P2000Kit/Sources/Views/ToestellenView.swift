import SwiftUI

// MARK: - Alle toestellen, met per toestel de schakelaar Heel Nederland (landelijke toegang, alleen via het beheer).
// GET /v1/beheer/toestellen?zoek=&landelijk=0|1&limit=100&offset=0, POST /v1/beheer/toestellen/landelijk {id, aan}

struct ToestellenLijst: Decodable {
    let totaal: Int
    let toestellen: [BeheerToestel]
}

struct BeheerToestel: Decodable, Identifiable {
    let id: String
    let code: String
    let platform: String
    let model: String?
    let os: String?
    let app_version: String?
    let build: String?
    let push: Bool
    let taal: String?
    let eerst: String?
    let laatst: String?
    var landelijk: Bool
    var landelijk_sinds: String?

    private enum CodingKeys: String, CodingKey {
        case id, code, platform, model, os, app_version, build, push, taal, eerst, laatst, landelijk, landelijk_sinds
    }

    /// Ruim lezen: de server mag getallen als tekst of 0/1 als bool sturen.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        platform = (try? c.decode(String.self, forKey: .platform)) ?? ""
        model = Self.tekst(c, .model)
        os = Self.tekst(c, .os)
        app_version = Self.tekst(c, .app_version)
        build = Self.tekst(c, .build)
        push = Self.vlag(c, .push)
        taal = Self.tekst(c, .taal)
        eerst = Self.tekst(c, .eerst)
        laatst = Self.tekst(c, .laatst)
        landelijk = Self.vlag(c, .landelijk)
        landelijk_sinds = Self.tekst(c, .landelijk_sinds)
        let ruw = Self.tekst(c, .code) ?? ""
        code = ruw.isEmpty ? Self.code(id) : ruw
    }

    /// Eerste 8 hex van het install id als XXXX-XXXX (zelfde als in de apps).
    static func code(_ id: String) -> String {
        let hex = id.uppercased().filter { $0.isHexDigit }.prefix(8)
        guard hex.count == 8 else { return id.uppercased() }
        return "\(hex.prefix(4))-\(hex.suffix(4))"
    }

    private static func tekst(_ c: KeyedDecodingContainer<CodingKeys>, _ k: CodingKeys) -> String? {
        if let s = try? c.decode(String.self, forKey: k) { return s.isEmpty ? nil : s }
        if let i = try? c.decode(Int.self, forKey: k) { return String(i) }
        if let d = try? c.decode(Double.self, forKey: k) { return String(d) }
        return nil
    }

    private static func vlag(_ c: KeyedDecodingContainer<CodingKeys>, _ k: CodingKeys) -> Bool {
        if let b = try? c.decode(Bool.self, forKey: k) { return b }
        if let i = try? c.decode(Int.self, forKey: k) { return i != 0 }
        if let s = try? c.decode(String.self, forKey: k) { return s == "1" || s.lowercased() == "true" }
        return false
    }

    var platformNaam: String {
        switch platform.lowercased() {
        case "ios": "iPhone"
        case "ipados": "iPad"
        case "macos": "Mac"
        case "android": "Android"
        case "tvos": "Apple TV"
        case "watchos": "Apple Watch"
        default: platform.isEmpty ? "?" : platform
        }
    }

    var platformSymbool: String {
        switch platform.lowercased() {
        case "ios": "iphone"
        case "ipados": "ipad"
        case "macos": "laptopcomputer"
        case "android": "candybarphone"
        case "tvos": "appletv"
        case "watchos": "applewatch"
        default: "questionmark.square.dashed"
        }
    }
}

private struct LandelijkBody: Encodable { let id: String; let aan: Bool }

struct ToestellenView: View {
    @Environment(Session.self) private var session
    @State private var toestellen: [BeheerToestel] = []
    @State private var totaal = 0
    @State private var zoek = ""
    @State private var alleenLandelijk = false
    @State private var laden = false
    @State private var geladen = false
    @State private var error: String?
    @State private var bezig: Set<String> = []
    @State private var gekopieerd: String?
    @State private var fout: SchakelFout?
    @State private var zoekTaak: Task<Void, Never>?
    @State private var generatie = 0
    private let pagina = 100

    private struct SchakelFout: Identifiable {
        let id = UUID()
        let aan: Bool
        let code: String
        let tekst: String
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Toggle(isOn: $alleenLandelijk) {
                        Label("Alleen landelijk", systemImage: "map")
                    }
                } footer: {
                    Text("Met Heel Nederland krijgt een toestel alle P2000-meldingen van Nederland en kiest de gebruiker in de app het gebied. Andere toestellen merken niets.")
                }
                if let error {
                    Section { Text(verbatim: error).foregroundStyle(.red) }
                }
                if geladen && toestellen.isEmpty && error == nil {
                    ContentUnavailableView("Geen toestellen", systemImage: "iphone.slash",
                                           description: Text(zoek.isEmpty ? LocalizedStringKey("Er zijn nog geen toestellen.") : LocalizedStringKey("Geen toestel gevonden met deze zoekterm.")))
                }
                if !toestellen.isEmpty {
                    Section {
                        ForEach(toestellen) { t in rij(t) }
                        if toestellen.count < totaal {
                            HStack {
                                Spacer()
                                if laden { ProgressView() } else { Button("Meer laden") { Task { await laad(opnieuw: false) } } }
                                Spacer()
                            }
                        }
                    } header: {
                        Text("\(toestellen.count) van \(totaal) toestellen")
                    }
                }
            }
            .overlay { if laden && !geladen { ProgressView() } }
            .searchable(text: $zoek, prompt: Text("Zoek op code, model of platform"))
            .onSubmit(of: .search) { opnieuwZoeken(direct: true) }
            .onChange(of: zoek) { _, _ in opnieuwZoeken(direct: false) }
            .onChange(of: alleenLandelijk) { _, _ in opnieuwZoeken(direct: true) }
            .refreshable { await laad(opnieuw: true) }
            .task { if !geladen { await laad(opnieuw: true) } }
            .navigationTitle("Alle toestellen")
            .alert(item: $fout) { f in
                Alert(title: Text(f.aan ? LocalizedStringKey("Heel Nederland aanzetten mislukt") : LocalizedStringKey("Heel Nederland uitzetten mislukt")),
                      message: Text(verbatim: "\(f.code): \(f.tekst)"),
                      dismissButton: .default(Text("OK")))
            }
        }
    }

    // MARK: Rij

    @ViewBuilder
    private func rij(_ t: BeheerToestel) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: t.platformSymbool)
                    .foregroundStyle(.secondary)
                    .frame(width: 22)
                    .accessibilityLabel(Text(verbatim: t.platformNaam))
                Text(verbatim: t.code)
                    .font(.body.monospaced().weight(.semibold))
                    .textSelection(.enabled)
                Button {
                    kopieer(t.code); gekopieerd = t.id
                } label: {
                    Image(systemName: gekopieerd == t.id ? "checkmark" : "doc.on.doc")
                }
                .buttonStyle(.borderless)
                .help(Text("Kopieer code"))
                .accessibilityLabel(Text("Kopieer code"))
                if t.landelijk {
                    Text("Landelijk")
                        .font(.caption2.bold())
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Theme.red.opacity(0.15), in: Capsule())
                        .foregroundStyle(Theme.red)
                }
                Spacer(minLength: 0)
            }
            Text(verbatim: [t.platformNaam + (t.os.map { " " + $0 } ?? ""), t.model].compactMap { $0 }.joined(separator: " · "))
                .font(.subheadline)
            HStack(spacing: 12) {
                Text(verbatim: "A-Alerts \(t.app_version ?? "?") (\(t.build ?? "?"))")
                Label(t.push ? LocalizedStringKey("Push aan") : LocalizedStringKey("Push uit"), systemImage: t.push ? "bell.fill" : "bell.slash")
                    .labelStyle(.titleAndIcon)
            }
            .font(.footnote).foregroundStyle(.secondary)
            HStack(spacing: 4) {
                Text("Laatst gezien")
                if let d = t.laatst.flatMap(Self.isoDatum) {
                    Text(d, format: .relative(presentation: .named))
                } else {
                    Text("Nooit")
                }
                if t.landelijk, let d = t.landelijk_sinds.flatMap(Self.isoDatum) {
                    Text(verbatim: "·")
                    Text("Landelijk sinds")
                    Text(d, format: .dateTime.day().month(.abbreviated).year())
                }
            }
            .font(.footnote).foregroundStyle(.secondary)
            Toggle(isOn: schakelaar(t)) {
                Label("Heel Nederland", systemImage: "map.fill")
            }
            .disabled(bezig.contains(t.id))
        }
        .padding(.vertical, 2)
        .contextMenu {
            Button("Kopieer code", systemImage: "doc.on.doc") { kopieer(t.code) }
            Button("Kopieer installatie-ID", systemImage: "number") { kopieer(t.id) }
        }
    }

    private func schakelaar(_ t: BeheerToestel) -> Binding<Bool> {
        Binding(
            get: { toestellen.first(where: { $0.id == t.id })?.landelijk ?? t.landelijk },
            set: { aan in zet(t.id, aan) }
        )
    }

    // MARK: Acties

    /// Optimistisch: de schakelaar springt meteen om; mislukt de server, dan terug en een foutmelding.
    private func zet(_ id: String, _ aan: Bool) {
        guard let i = toestellen.firstIndex(where: { $0.id == id }), toestellen[i].landelijk != aan else { return }
        let oud = toestellen[i]
        toestellen[i].landelijk = aan
        bezig.insert(id)
        Task {
            defer { bezig.remove(id) }
            do {
                let nieuw: BeheerToestel = try await session.call {
                    try await BeheerAPI.shared.sendJSON("POST", "v1/beheer/toestellen/landelijk", body: LandelijkBody(id: id, aan: aan), token: $0)
                }
                if let j = toestellen.firstIndex(where: { $0.id == id }) { toestellen[j] = nieuw }
            } catch {
                if let j = toestellen.firstIndex(where: { $0.id == id }) { toestellen[j] = oud }
                fout = SchakelFout(aan: aan, code: oud.code, tekst: error.localizedDescription)
            }
        }
    }

    private func opnieuwZoeken(direct: Bool) {
        zoekTaak?.cancel()
        zoekTaak = Task {
            if !direct {
                try? await Task.sleep(for: .milliseconds(400))
                if Task.isCancelled { return }
            }
            await laad(opnieuw: true)
        }
    }

    private func laad(opnieuw: Bool) async {
        generatie += 1
        let mijn = generatie
        laden = true
        defer { if mijn == generatie { laden = false } }
        var q = ["limit": String(pagina), "offset": String(opnieuw ? 0 : toestellen.count)]
        let z = zoek.trimmingCharacters(in: .whitespacesAndNewlines)
        if !z.isEmpty { q["zoek"] = z }
        if alleenLandelijk { q["landelijk"] = "1" }
        do {
            let r: ToestellenLijst = try await session.call {
                try await BeheerAPI.shared.getJSON("v1/beheer/toestellen", query: q, token: $0)
            }
            guard mijn == generatie else { return }
            if opnieuw {
                toestellen = r.toestellen
            } else {
                let bekend = Set(toestellen.map(\.id))
                toestellen += r.toestellen.filter { !bekend.contains($0.id) }
            }
            totaal = r.totaal
            error = nil
            geladen = true
        } catch {
            guard mijn == generatie, !(error is CancellationError) else { return }
            self.error = error.localizedDescription
            geladen = true
        }
    }

    private func kopieer(_ s: String) {
        #if canImport(UIKit)
        UIPasteboard.general.string = s
        #elseif canImport(AppKit)
        NSPasteboard.general.clearContents(); NSPasteboard.general.setString(s, forType: .string)
        #endif
    }

    static func isoDatum(_ iso: String) -> Date? {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: iso) ?? ISO8601DateFormatter().date(from: iso)
    }
}
