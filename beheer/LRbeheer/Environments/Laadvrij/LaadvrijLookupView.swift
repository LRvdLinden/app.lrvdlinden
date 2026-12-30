import Charts
import MapKit
import SwiftUI

/// Paal opzoeken: op straat en plaats, paalnummer, EVSE-id of paal-id.
struct LaadvrijLookupView: View {
    let store: LaadvrijStore
    @State private var query = ""

    var body: some View {
        LaadvrijPage(title: "Paal opzoeken", store: store, state: store.searchState, hasData: true, reload: { await store.search(query) }) {
            HStack(spacing: 10) {
                TextField("Straat en plaats, paalnummer of EVSE-id", text: $query)
                    .textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .submitLabel(.search)
                    .onSubmit(search)
                Button(action: search) {
                    if store.searchState.loading { ProgressView() } else { Image(systemName: "magnifyingglass") }
                }
                .buttonStyle(.borderedProminent)
                .tint(LaadvrijPalette.button)
                .disabled(store.searchState.loading || query.trimmingCharacters(in: .whitespaces).isEmpty)
                .accessibilityLabel("Zoeken")
            }
            if let n = store.searchNote { Label(n, systemImage: "info.circle").font(.footnote).foregroundStyle(.secondary) }
            if let hits = store.hits {
                VStack(alignment: .leading, spacing: 0) {
                    if hits.isEmpty { Text("Niets gevonden.").font(.subheadline).foregroundStyle(.secondary).padding(.vertical, 8) }
                    ForEach(hits) { h in
                        NavigationLink(value: h) {
                            HStack(spacing: 10) {
                                Image(systemName: "ev.charger").foregroundStyle(LaadvrijPalette.brand).accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(verbatim: h.name).font(.subheadline.weight(.semibold)).foregroundStyle(Color.primary)
                                    Text(verbatim: [h.address == h.name ? nil : h.address, h.provider].compactMap { $0 }.joined(separator: " · "))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 0)
                                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.secondary).accessibilityHidden(true)
                            }
                            .padding(.vertical, 10)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        if h.id != hits.last?.id { Divider() }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .lrCard()
                if hits.count >= 20 {
                    Text("Alleen de eerste 20. Zoek preciezer voor minder treffers.").font(.caption).foregroundStyle(.secondary)
                }
            } else if !store.searchState.loading, store.searchState.error == nil {
                ContentUnavailableView("Zoek een laadpaal", systemImage: "ev.charger",
                                       description: Text("Je ziet de status, prijzen, hoeveel mensen de paal volgen, storingen en hoe druk het is."))
            }
        }
        .onChange(of: query) { _, q in if q.isEmpty { store.clearSearch() } }
    }

    private func search() { Task { await store.search(query) } }
}

// MARK: één paal

struct LaadvrijStationView: View {
    let store: LaadvrijStore
    let hit: LaadvrijHit
    @State private var station: LaadvrijStation?
    @State private var error: String?
    @State private var loading = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let error { LaadvrijErrorCard(text: error) }
                if let s = station {
                    content(s)
                } else if loading {
                    ProgressView().frame(maxWidth: .infinity).padding(.top, 60)
                }
            }
            .padding(16)
            .frame(maxWidth: 900)
            .frame(maxWidth: .infinity)
        }
        .refreshable { await load() }
        .background(Theme.bg)
        .navigationTitle(Text(verbatim: hit.name))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { Task { await load() } } label: { Label("Vernieuwen", systemImage: "arrow.clockwise") }.disabled(loading)
            }
        }
        .task { if station == nil { await load() } }
    }

    private func load() async {
        guard !loading else { return }
        loading = true
        defer { loading = false }
        do {
            station = try await store.station(hit.id)
            error = nil
        } catch is CancellationError {
        } catch { self.error = error.localizedDescription }
    }

    @ViewBuilder private func content(_ s: LaadvrijStation) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: s.name).font(Theme.display(.title3))
            if let a = s.address, a != s.name { Text(verbatim: a).font(.subheadline) }
            if let p = s.provider { Text(verbatim: p).font(.subheadline).foregroundStyle(.secondary) }
            Text(verbatim: s.id).font(.caption.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
            if let n = s.note { Label(n, systemImage: "info.circle").font(.footnote).foregroundStyle(.secondary) }
            if s.active == false {
                Label("Deze paal staat niet meer in de landelijke gegevens.", systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote).foregroundStyle(Theme.bad)
            }
            if let la = s.lat, let lo = s.lon, (-90...90).contains(la), (-180...180).contains(lo), !(la == 0 && lo == 0) {
                let c = CLLocationCoordinate2D(latitude: la, longitude: lo)
                Map(initialPosition: .region(MKCoordinateRegion(center: c, latitudinalMeters: 500, longitudinalMeters: 500))) {
                    Marker(s.name, systemImage: "ev.charger", coordinate: c).tint(LaadvrijPalette.button)
                }
                .frame(height: 200)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .lrCard()

        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
            if let free = s.free {
                BekendrTile(title: "Vrij", value: free, symbol: "bolt.car.fill", color: free > 0 ? Theme.good : Theme.bad,
                            note: s.total.map { "van \($0) plekken" })
            }
            if let v = s.followers { BekendrTile(title: "Volgers", value: v, symbol: "star.fill", color: LaadvrijPalette.brand, note: "Hebben de paal bewaard") }
            if let w = s.waiting { BekendrTile(title: "Wachten nu", value: w, symbol: "bell.fill", color: Theme.build, note: "Tot er een plek vrij is") }
        }

        VStack(alignment: .leading, spacing: 10) {
            Text("Aansluitingen").font(Theme.display(.headline))
            if s.connectors.isEmpty { Text("Geen aansluitingen bekend.").font(.subheadline).foregroundStyle(.secondary) }
            ForEach(s.connectors) { c in
                LaadvrijConnectorRow(connector: c)
                if c.id != s.connectors.last?.id { Divider() }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .lrCard()

        VStack(alignment: .leading, spacing: 10) {
            Text("Status").font(Theme.display(.headline))
            LabeledContent("Laatst gewijzigd") { LaadvrijAgo(date: s.changed) }
            LabeledContent("Laatst opgehaald") { LaadvrijAgo(date: s.fetched) }
        }
        .font(.subheadline)
        .frame(maxWidth: .infinity, alignment: .leading)
        .lrCard()

        VStack(alignment: .leading, spacing: 10) {
            Text("Storingen").font(Theme.display(.headline))
            if s.defects > 0 {
                Label("\(s.defects) defect volgens de aanbieder", systemImage: "wrench.and.screwdriver").font(.subheadline).foregroundStyle(Theme.bad)
            }
            if s.faults.isEmpty && s.defects == 0 { Text("Geen storingen gemeld.").font(.subheadline).foregroundStyle(.secondary) }
            ForEach(s.faults) { f in
                let look = LaadvrijText.fault(f.kind)
                HStack {
                    Label(look.name, systemImage: look.symbol)
                    Spacer()
                    if let d = f.at { LaadvrijAgo(date: d).foregroundStyle(.secondary) }
                }
                .font(.subheadline)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .lrCard()

        LaadvrijBusyCard(busy: s.busy)
    }
}

private struct LaadvrijConnectorRow: View {
    let connector: LaadvrijStation.Connector

    private static func euro(_ v: Double) -> String { v.formatted(.currency(code: "EUR").precision(.fractionLength(2...3))) }

    private var price: String {
        var parts: [String] = []
        if let p = connector.price { parts.append(String(format: String(localized: "%@ per kWh"), Self.euro(p))) }
        if let s = connector.start, s > 0 { parts.append(String(format: String(localized: "%@ start"), Self.euro(s))) }
        if let m = connector.perMinute, m > 0 { parts.append(String(format: String(localized: "%@ per minuut"), Self.euro(m))) }
        return parts.isEmpty ? String(localized: "Prijs onbekend") : parts.joined(separator: " · ")
    }

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(verbatim: LaadvrijText.plug(connector.plug)).font(.subheadline.weight(.semibold))
                    if let kw = connector.kw, kw > 0 {
                        Text(verbatim: "\(kw.formatted(.number.precision(.fractionLength(0...1)))) kW").font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                Text(verbatim: price).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if let f = connector.free, let t = connector.total {
                Text("\(f) van \(t) vrij").font(.subheadline.weight(.semibold)).monospacedDigit()
                    .foregroundStyle(f > 0 ? Theme.good : Theme.bad)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct LaadvrijBusyCard: View {
    let busy: [Double?]

    private struct Hour: Identifiable { let id: Int; let value: Double }

    var body: some View {
        let hours = busy.enumerated().compactMap { i, v in v.map { Hour(id: i, value: $0) } }
        VStack(alignment: .leading, spacing: 10) {
            Text("Drukte per uur").font(Theme.display(.headline))
            if hours.isEmpty {
                Text("Nog te weinig metingen.").font(.subheadline).foregroundStyle(.secondary)
            } else {
                Chart(hours) { h in
                    BarMark(x: .value("Uur", h.id), y: .value("Bezet", h.value), width: .ratio(0.7))
                        .foregroundStyle(LaadvrijPalette.brand)
                        .accessibilityLabel(Text(verbatim: "\(h.id):00"))
                        .accessibilityValue(Text(verbatim: "\(Int(h.value))%"))
                }
                .chartXScale(domain: -0.5...23.5)
                .chartYScale(domain: 0...100)
                .chartXAxis {
                    AxisMarks(values: [0, 6, 12, 18, 23]) { v in
                        AxisGridLine()
                        AxisValueLabel { if let u = v.as(Int.self) { Text(verbatim: "\(u):00") } }
                    }
                }
                .chartYAxis {
                    AxisMarks(values: [0, 50, 100]) { v in
                        AxisGridLine()
                        AxisValueLabel { if let p = v.as(Int.self) { Text(verbatim: "\(p)%") } }
                    }
                }
                .frame(height: 180)
                Text("Hoe druk het vandaag naar verwachting is, van 0 tot 100%. Een leeg uur is nog niet gemeten.").font(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .lrCard()
    }
}
