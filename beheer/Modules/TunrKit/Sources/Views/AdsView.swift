import Charts
import ImageIO
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// Advertenties (acties `ads_list`, `ad_save`, `ad_delete`; docs/CONTRACT.md): per plek het formaat en de banners,
/// met nieuw, bewerken en verwijderen. De afbeelding staat bij de adverteerder; je plakt alleen de URL.
struct AdsView: View {
    @EnvironmentObject private var session: Session
    @State private var data: AdsResponse?
    @State private var loading = false
    @State private var error: String?
    @State private var editing: AdDraft?
    @State private var deleting: AdItem?
    @State private var statsFor: AdItem?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(L("Banners in de Tunr-apps (iPhone, iPad, Mac, Android, Windows en de webspeler). Upload een afbeelding (PNG, JPEG, GIF of WebP) of plak een URL, plus een link; de afbeelding moet het formaat van de plek hebben."))
                    .font(.subheadline)
                    .foregroundStyle(BeheerTheme.secondary)
                if let error { NoticeBanner(text: error) }
                if let data {
                    if !data.ads.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            SectionHeader(title: L("Alle advertenties"), subtitle: L("Weergaven en kliks van alle advertenties samen"))
                            AdStatsChart(adID: nil)
                        }
                        .card()
                    }
                    ForEach(data.spots) { spot in
                        spotCard(spot, data.ads.filter { $0.spot == spot.key })
                    }
                    Text(L("Weergaven en kliks tellen anoniem (dag en advertentie, geen IP); een weergave hoogstens 1× per 10 minuten per app. Meerdere actieve advertenties op een plek: de app kiest er per keer één."))
                        .font(.caption)
                        .foregroundStyle(BeheerTheme.dim)
                } else if error == nil {
                    ProgressView().frame(maxWidth: .infinity).padding(.top, 60)
                }
            }
            .padding(BeheerTheme.edge)
            .frame(maxWidth: 1200, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .screenBackground()
        .navigationTitle(L("Advertenties"))
        .largeTitle()
        .refreshable { await load() }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { editing = AdDraft(spot: data?.spots.first ?? AdSpot.defaults[0]) } label: {
                    Label(L("Nieuwe advertentie"), systemImage: "plus")
                }
            }
            ToolbarItem(placement: .primaryAction) {
                RefreshButton(busy: loading) { Task { await load() } }
            }
        }
        .task { if data == nil { await load() } }
        .onChange(of: session.refreshTick) { _, _ in Task { await load() } }
        .sheet(item: $editing) { draft in
            AdEditor(draft: draft, spots: data?.spots ?? AdSpot.defaults) { await load() }
                .environmentObject(session)
        }
        .sheet(item: $statsFor) { ad in
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        AdPreview(url: ad.imageURL, ratio: (data?.spots.first { $0.key == ad.spot } ?? AdSpot.defaults[0]).ratio)
                        AdStatsChart(adID: ad.id)
                    }
                    .padding(BeheerTheme.edge)
                }
                .screenBackground()
                .navigationTitle(ad.title.isEmpty ? L("Statistieken") : ad.title)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L("Klaar")) { statsFor = nil } } }
            }
            .environmentObject(session)
            #if os(macOS)
            .frame(minWidth: 640, minHeight: 560)
            #endif
        }
        .confirmationDialog(L("Advertentie verwijderen?"), isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible, presenting: deleting) { ad in
            Button(L("Verwijderen"), role: .destructive) { Task { await delete(ad) } }
            Button(L("Annuleren"), role: .cancel) {}
        } message: { ad in
            Text(String(format: L("„%@” en de kliks worden verwijderd."), ad.title.isEmpty ? ad.linkURL : ad.title))
        }
    }

    @ViewBuilder private func spotCard(_ spot: AdSpot, _ items: [AdItem]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                SectionHeader(title: spot.title, subtitle: spot.place)
                Spacer(minLength: 8)
                Text(verbatim: spot.format)
                    .font(.caption.weight(.heavy))
                    .foregroundStyle(Color(hex: 0xFFD9A8))
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(BeheerTheme.accent.opacity(0.12), in: Capsule())
                    .overlay(Capsule().stroke(BeheerTheme.accent.opacity(0.35)))
            }
            if items.isEmpty {
                Text(L("Geen advertenties op deze plek; de plek is dan onzichtbaar in de apps."))
                    .font(.subheadline)
                    .foregroundStyle(BeheerTheme.dim)
            }
            ForEach(items) { ad in
                Divider().overlay(BeheerTheme.stroke)
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .center, spacing: 16) {
                        AdPreview(url: ad.imageURL, ratio: spot.ratio).frame(width: 300)
                        details(ad)
                        Spacer(minLength: 8)
                        actions(ad, spot)
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        AdPreview(url: ad.imageURL, ratio: spot.ratio)
                        details(ad)
                        actions(ad, spot)
                    }
                }
            }
        }
        .card()
    }

    private func details(_ ad: AdItem) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(verbatim: ad.title.isEmpty ? "—" : ad.title).font(.headline).foregroundStyle(.white)
                AdStateBadge(state: ad.state)
            }
            Text(verbatim: ad.linkURL).font(.caption).foregroundStyle(BeheerTheme.secondary).lineLimit(2).textSelection(.enabled)
            Text(verbatim: AdFormat.range(ad)).font(.caption).foregroundStyle(BeheerTheme.dim)
            HStack(spacing: 6) {
                numberTile(L("Vandaag"), ad.clicksToday, ad.viewsToday)
                numberTile(L("7 dagen"), ad.clicks7d, ad.views7d)
                numberTile(L("30 dagen"), ad.clicks30d, ad.views30d)
                numberTile(L("Totaal"), ad.clicksTotal, ad.viewsTotal)
            }
            .padding(.top, 4)
        }
    }

    private func numberTile(_ label: String, _ clicks: Int, _ views: Int) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption2.weight(.semibold)).foregroundStyle(BeheerTheme.dim)
            Text(String(format: L("%@ kliks"), Fmt.num(clicks))).font(.caption.weight(.bold)).foregroundStyle(.white)
            Text(String(format: L("%@× getoond"), Fmt.num(views))).font(.caption2).foregroundStyle(BeheerTheme.secondary)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .padding(.horizontal, 8).padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private func actions(_ ad: AdItem, _ spot: AdSpot) -> some View {
        HStack(spacing: 8) {
            Button(L("Statistieken")) { statsFor = ad }.buttonStyle(.secondary)
            Button(L("Bewerken")) { editing = AdDraft(ad: ad, spot: spot) }.buttonStyle(.secondary)
            Button(L("Verwijderen")) { deleting = ad }.buttonStyle(.secondary)
        }
    }

    private func load() async {
        guard !loading else { return }
        loading = true
        defer { loading = false }
        do {
            data = try await session.call("ads_list", as: AdsResponse.self)
            error = nil
        } catch {
            if error is CancellationError { return }
            if let e = error as? APIError, e.isUnauthorized { return }
            self.error = (error as? APIError)?.errorDescription ?? L("Er ging iets mis.")
        }
    }

    private func delete(_ ad: AdItem) async {
        do {
            _ = try await session.call("ad_delete", ["id": ad.id], as: OKResponse.self)
            await load()
        } catch {
            if let e = error as? APIError, e.isUnauthorized { return }
            self.error = (error as? APIError)?.errorDescription ?? L("Er ging iets mis.")
        }
    }
}

enum AdFormat {
    static func day(_ s: String?) -> String? {
        guard let s, let d = Fmt.parseDay(s) else { return nil }
        return Fmt.day(d, template: "d MMM y")
    }
    static func range(_ ad: AdItem) -> String {
        switch (day(ad.startsOn), day(ad.endsOn)) {
        case let (a?, b?): return String(format: L("%@ t/m %@"), a, b)
        case let (a?, nil): return String(format: L("vanaf %@"), a)
        case let (nil, b?): return String(format: L("t/m %@"), b)
        default: return L("Altijd")
        }
    }
}

struct AdStateBadge: View {
    let state: AdItem.State
    var body: some View {
        let (text, color): (String, Color) = {
            switch state {
            case .on: return (L("Actief"), BeheerTheme.good)
            case .off: return (L("Uit"), BeheerTheme.secondary)
            case .scheduled: return (L("Gepland"), BeheerTheme.accent2)
            case .expired: return (L("Verlopen"), BeheerTheme.secondary)
            }
        }()
        Text(text)
            .font(.caption2.weight(.heavy))
            .foregroundStyle(color)
            .padding(.horizontal, 7).padding(.vertical, 2)
            .background(color.opacity(0.15), in: Capsule())
    }
}

/// Voorbeeld in de verhouding van de plek, bijgesneden zoals in de apps, met het label "Advertentie".
struct AdPreview: View {
    let url: String
    let ratio: CGFloat

    var body: some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(Color.white.opacity(0.04))
            .aspectRatio(ratio, contentMode: .fit)
            .overlay {
                if let u = URL(string: url), u.scheme == "https" {
                    AsyncImage(url: u) { phase in
                        switch phase {
                        case .success(let img): img.resizable().scaledToFill()
                        case .failure: Image(systemName: "photo.badge.exclamationmark").foregroundStyle(BeheerTheme.dim)
                        default: ProgressView()
                        }
                    }
                } else {
                    Text(L("Nog geen afbeelding")).font(.caption).foregroundStyle(BeheerTheme.dim)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(alignment: .topLeading) {
                Text(L("Advertentie"))
                    .font(.system(size: 10, weight: .heavy))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 5))
                    .padding(6)
            }
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(BeheerTheme.stroke))
    }
}

struct AdDraft: Identifiable {
    let id = UUID()
    var adID: String?
    var spot: String
    var title = ""
    var image = ""
    var link = ""
    var active = true
    var hasStart = false
    var start = Date()
    var hasEnd = false
    var end = Date().addingTimeInterval(30 * 86400)

    init(spot: AdSpot) { self.spot = spot.key }
    init(ad: AdItem, spot: AdSpot) {
        adID = ad.id; self.spot = spot.key; title = ad.title; image = ad.imageURL; link = ad.linkURL; active = ad.active
        if let s = ad.startsOn, let d = Fmt.parseDay(s) { hasStart = true; start = d }
        if let e = ad.endsOn, let d = Fmt.parseDay(e) { hasEnd = true; end = d }
    }
}

/// Nieuwe advertentie of bewerken: plek (met formaat), titel, afbeeldings-URL (voorbeeld + controle van het formaat),
/// link, looptijd en actief.
struct AdEditor: View {
    @EnvironmentObject private var session: Session
    @Environment(\.dismiss) private var dismiss
    @State var draft: AdDraft
    let spots: [AdSpot]
    let onSaved: () async -> Void
    @State private var saving = false
    @State private var error: String?
    @State private var check: (text: String, warn: Bool)?
    @State private var photo: PhotosPickerItem?
    @State private var importing = false
    @State private var uploading = false
    @State private var upload: (text: String, warn: Bool)?

    private var spot: AdSpot { spots.first { $0.key == draft.spot } ?? AdSpot.defaults[0] }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker(L("Plek"), selection: $draft.spot) {
                        ForEach(spots) { s in Text(verbatim: "\(s.title) · \(s.w) × \(s.h)").tag(s.key) }
                    }
                } footer: {
                    Text(String(format: L("Formaat: %@ px (%@) · liefst ≤ 300 kB, een GIF ≤ 1 MB"), "\(spot.w) × \(spot.h)", spot.ratioText))
                }
                Section {
                    TextField(L("Titel (ook voor schermlezers)"), text: $draft.title)
                }
                Section {
                    HStack(spacing: 10) {
                        PhotosPicker(selection: $photo, matching: .images) {
                            Label(L("Uit Foto's"), systemImage: "photo.on.rectangle")
                        }
                        Button { importing = true } label: {
                            Label(L("Bestand kiezen"), systemImage: "folder")
                        }
                        Spacer(minLength: 0)
                        if uploading { ProgressView().controlSize(.small) }
                    }
                    .buttonStyle(.borderless)
                    .disabled(uploading)
                    if let upload {
                        Text(upload.text).font(.footnote).foregroundStyle(upload.warn ? BeheerTheme.accent2 : BeheerTheme.good)
                    }
                    TextField(L("of plak een afbeeldings-URL (https)"), text: $draft.image)
                        .autocorrectionDisabled()
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.URL)
                        #endif
                } header: {
                    Text(L("Afbeelding"))
                } footer: {
                    Text(L("PNG, JPEG, GIF (ook bewegend) of WebP, max. 10 MB. Een foto in een ander formaat wordt JPEG."))
                }
                Section {
                    TextField(L("Link bij tikken (https)"), text: $draft.link)
                        .autocorrectionDisabled()
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.URL)
                        #endif
                }
                Section(L("Voorbeeld")) {
                    AdPreview(url: draft.image.trimmingCharacters(in: .whitespaces), ratio: spot.ratio)
                        .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
                    if let check {
                        Text(check.text).font(.footnote).foregroundStyle(check.warn ? BeheerTheme.accent2 : BeheerTheme.good)
                    }
                }
                Section {
                    Toggle(L("Vanaf"), isOn: $draft.hasStart)
                    if draft.hasStart { DatePicker(L("Vanaf"), selection: $draft.start, displayedComponents: .date) }
                    Toggle(L("Tot en met"), isOn: $draft.hasEnd)
                    if draft.hasEnd { DatePicker(L("Tot en met"), selection: $draft.end, displayedComponents: .date) }
                    Toggle(L("Actief"), isOn: $draft.active)
                }
                if let error {
                    Section { Text(error).foregroundStyle(BeheerTheme.bad) }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(draft.adID == nil ? L("Nieuwe advertentie") : L("Advertentie bewerken"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("Annuleren")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if saving { ProgressView() } else { Button(L("Opslaan")) { Task { await save() } } }
                }
            }
            .task(id: "\(draft.image)|\(draft.spot)") { await checkImage() }
            .onChange(of: photo) { _, item in
                guard let item else { return }
                photo = nil
                Task {
                    let data = try? await item.loadTransferable(type: Data.self)
                    await uploadData(data, name: L("Foto"))
                }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.png, .jpeg, .gif, .webP, .image]) { result in
                guard case .success(let url) = result else { return }
                let access = url.startAccessingSecurityScopedResource()
                let data = try? Data(contentsOf: url)
                if access { url.stopAccessingSecurityScopedResource() }
                Task { await uploadData(data, name: url.lastPathComponent) }
            }
        }
        #if os(macOS)
        .frame(minWidth: 520, minHeight: 620)
        #endif
    }

    /// Laadt de afbeelding en vergelijkt het formaat met de plek (meer dan 5 % afwijking in verhouding = waarschuwing).
    private func checkImage() async {
        check = nil
        let s = draft.image.trimmingCharacters(in: .whitespaces)
        guard let url = URL(string: s), url.scheme == "https" else { return }
        try? await Task.sleep(nanoseconds: 400_000_000)
        guard !Task.isCancelled else { return }
        guard let (data, _) = try? await URLSession.shared.data(from: url),
              let src = CGImageSourceCreateWithData(data as CFData, nil),
              let p = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let w = p[kCGImagePropertyPixelWidth] as? Int, let h = p[kCGImagePropertyPixelHeight] as? Int, h > 0 else {
            if !Task.isCancelled { check = (L("De afbeelding laadt niet. Controleer de URL (https, openbaar)."), true) }
            return
        }
        let sp = spot
        let off = abs(CGFloat(w) / CGFloat(h) - sp.ratio) / sp.ratio
        if off > 0.05 {
            check = (String(format: L("Let op: de afbeelding is %@ px; deze plek verwacht %@ px. Hij wordt bijgesneden."), "\(w) × \(h)", "\(sp.w) × \(sp.h)"), true)
        } else if CGFloat(w) < CGFloat(sp.w) * 0.75 {
            check = (String(format: L("Let op: %@ px is kleiner dan %@ px en kan wazig worden."), "\(w) × \(h)", "\(sp.w) × \(sp.h)"), true)
        } else {
            check = (String(format: L("Formaat klopt: %@ px."), "\(w) × \(h)"), false)
        }
    }

    /// Uploaden (actie `ad_upload` + PUT naar Supabase Storage). PNG/JPEG/GIF/WebP blijven zoals ze zijn (een GIF
    /// blijft bewegen); een ander beeldformaat (bv. HEIC uit Foto's) wordt eerst JPEG.
    private func uploadData(_ raw: Data?, name: String) async {
        guard let raw, !raw.isEmpty, let (data, type) = AdUpload.prepare(raw) else {
            upload = (L("Kies een PNG, JPEG, GIF of WebP van maximaal 10 MB."), true)
            return
        }
        guard data.count <= AdUpload.maxBytes else {
            upload = (L("Het bestand is groter dan 10 MB."), true)
            return
        }
        uploading = true
        upload = (String(format: L("Uploaden… %@"), Fmt.bytes(data.count)), false)
        defer { uploading = false }
        do {
            let r = try await session.call("ad_upload", ["spot": draft.spot, "type": type, "size": data.count], as: AdUploadResponse.self)
            guard let url = URL(string: r.uploadURL), url.scheme == "https", url.host == URL(string: Config.supabaseURL)?.host else {
                upload = (L("Uploaden is mislukt. Probeer het opnieuw."), true)
                return
            }
            var req = URLRequest(url: url, timeoutInterval: 120)
            req.httpMethod = "PUT"
            req.setValue(type, forHTTPHeaderField: "Content-Type")
            req.setValue("max-age=31536000", forHTTPHeaderField: "cache-control")
            let (_, resp) = try await URLSession.shared.upload(for: req, from: data)
            guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                upload = (L("Uploaden is mislukt. Probeer het opnieuw."), true)
                return
            }
            draft.image = r.imageURL
            upload = (String(format: L("Geüpload: %@ (%@)"), name, Fmt.bytes(data.count)), false)
        } catch {
            if let e = error as? APIError, e.isUnauthorized { dismiss(); return }
            upload = ((error as? APIError)?.errorDescription ?? L("Uploaden is mislukt. Probeer het opnieuw."), true)
        }
    }

    private func save() async {
        saving = true
        defer { saving = false }
        var p: [String: Any] = [
            "spot": draft.spot, "title": draft.title.trimmingCharacters(in: .whitespaces),
            "image_url": draft.image.trimmingCharacters(in: .whitespaces), "link_url": draft.link.trimmingCharacters(in: .whitespaces),
            "active": draft.active,
            "starts_on": draft.hasStart ? Fmt.isoLocalDay(draft.start) : NSNull(),
            "ends_on": draft.hasEnd ? Fmt.isoLocalDay(draft.end) : NSNull(),
        ]
        if let id = draft.adID { p["id"] = id }
        do {
            _ = try await session.call("ad_save", p, as: AdSaveResponse.self)
            await onSaved()
            dismiss()
        } catch {
            if let e = error as? APIError, e.isUnauthorized { dismiss(); return }
            self.error = (error as? APIError)?.errorDescription ?? L("Er ging iets mis.")
        }
    }
}

struct AdUploadResponse: Decodable {
    let uploadURL: String
    let imageURL: String
    enum CodingKeys: String, CodingKey { case uploadURL = "upload_url", imageURL = "image_url" }
}

/// Bestandssoort herkennen aan de eerste bytes; onbekende beeldformaten omzetten naar JPEG.
enum AdUpload {
    static let maxBytes = 10 * 1024 * 1024

    static func sniff(_ d: Data) -> String? {
        let b = [UInt8](d.prefix(12))
        guard b.count >= 12 else { return nil }
        if b[0] == 0x89, b[1] == 0x50, b[2] == 0x4E, b[3] == 0x47 { return "image/png" }
        if b[0] == 0xFF, b[1] == 0xD8, b[2] == 0xFF { return "image/jpeg" }
        if b[0] == 0x47, b[1] == 0x49, b[2] == 0x46, b[3] == 0x38 { return "image/gif" }
        if b[0] == 0x52, b[1] == 0x49, b[2] == 0x46, b[3] == 0x46, b[8] == 0x57, b[9] == 0x45, b[10] == 0x42, b[11] == 0x50 { return "image/webp" }
        return nil
    }

    static func prepare(_ d: Data) -> (Data, String)? {
        if let t = sniff(d) { return (d, t) }
        guard let src = CGImageSourceCreateWithData(d as CFData, nil), let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, img, [kCGImageDestinationLossyCompressionQuality: 0.88] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return (out as Data, "image/jpeg")
    }
}

/// Grafiek per dag (actie `ad_stats`): weergaven als staafjes, kliks als lijn; periode Week · Maand · Kwartaal · Jaar.
/// `adID` nil = alle advertenties samen.
struct AdStatsChart: View {
    @EnvironmentObject private var session: Session
    let adID: String?
    @State private var days = 30
    @State private var data: AdStatsResponse?
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker(L("Periode"), selection: $days) {
                Text(L("Week")).tag(7)
                Text(L("Maand")).tag(30)
                Text(L("Kwartaal")).tag(90)
                Text(L("Jaar")).tag(365)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            if let error { NoticeBanner(text: error) }
            if let data {
                let s = data.summary
                HStack(spacing: 16) {
                    stat(L("Weergaven"), Fmt.num(s?.views ?? 0), Color(hex: 0x22D3EE))
                    stat(L("Kliks"), Fmt.num(s?.clicks ?? 0), BeheerTheme.accent)
                    stat(L("Klikratio"), Fmt.decimal(s?.ctr ?? 0) + "%", nil)
                }
                let maxV = max(1, data.perDay.map(\.views).max() ?? 1)
                let maxC = max(1, data.perDay.map(\.clicks).max() ?? 1)
                // kliks op dezelfde hoogte als de weergaven geschaald (eigen as rechts)
                let k = Double(maxV) / Double(maxC)
                Chart {
                    ForEach(data.perDay) { d in
                        BarMark(x: .value(L("Dag"), d.date, unit: .day), y: .value(L("Weergaven"), d.views))
                            .foregroundStyle(Color(hex: 0x22D3EE).opacity(0.55))
                    }
                    ForEach(data.perDay) { d in
                        LineMark(x: .value(L("Dag"), d.date, unit: .day), y: .value(L("Kliks"), Double(d.clicks) * k))
                            .foregroundStyle(BeheerTheme.accent)
                            .interpolationMethod(.monotone)
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading)
                    AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { v in
                        AxisValueLabel {
                            if let y = v.as(Double.self) { Text(Fmt.num(Int((y / k).rounded()))).foregroundStyle(BeheerTheme.accent) }
                        }
                    }
                }
                .frame(height: 200)
            } else if error == nil {
                ProgressView().frame(maxWidth: .infinity, minHeight: 200)
            }
        }
        .task(id: days) { await load() }
    }

    private func stat(_ label: String, _ value: String, _ color: Color?) -> some View {
        HStack(spacing: 6) {
            if let color { RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 9, height: 9) }
            Text(label).font(.caption).foregroundStyle(BeheerTheme.secondary)
            Text(value).font(.subheadline.weight(.bold)).foregroundStyle(.white).monospacedDigit()
        }
    }

    private func load() async {
        do {
            var p: [String: Any] = ["days": days]
            if let adID { p["id"] = adID }
            data = try await session.call("ad_stats", p, as: AdStatsResponse.self)
            error = nil
        } catch {
            if error is CancellationError { return }
            if let e = error as? APIError, e.isUnauthorized { return }
            self.error = (error as? APIError)?.errorDescription ?? L("Er ging iets mis.")
        }
    }
}
