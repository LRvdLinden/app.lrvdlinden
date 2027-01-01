import Charts
import MapKit
import SwiftUI

/// Navigatie: gebruik per dag, fouten, meldingen van gebruikers op de kaart en melders blokkeren.
struct LaadvrijNavigationView: View {
    @Bindable var store: LaadvrijStore
    @State private var asking: Question?
    @Environment(\.navigationApp) private var app

    /// Wat eerst bevestigd moet worden.
    struct Question: Identifiable {
        let action: LaadvrijStore.NavigationAction
        let title: LocalizedStringKey
        let button: LocalizedStringKey
        let note: LocalizedStringKey
        var destructive = true
        var id: String { action.id }

        static func delete(_ mid: String) -> Question {
            Question(action: .delete(mid), title: "Deze melding wissen?", button: "Wissen", note: "De melding verdwijnt meteen bij iedereen. Dit kan niet ongedaan worden gemaakt.")
        }
        static func deleteAll(_ code: String, _ name: String) -> Question {
            Question(action: .deleteReporter(code), title: "Alle meldingen van melder \(name) wissen?", button: "Alles wissen", note: "De meldingen verdwijnen meteen bij iedereen. Dit kan niet ongedaan worden gemaakt.")
        }
        static func block(_ code: String, _ name: String) -> Question {
            Question(action: .block(code), title: "Melder \(name) blokkeren?", button: "Blokkeren", note: "30 dagen lang worden meldingen en stemmen van dit toestel niet meer opgeslagen. De rest van de app blijft daar werken.")
        }
        static func unblock(_ id: String) -> Question {
            Question(action: .unblock(id), title: "Blokkade opheffen?", button: "Deblokkeren", note: "Dit toestel kan daarna weer melden en stemmen.", destructive: false)
        }
    }

    var body: some View {
        LaadvrijPage(title: "Navigatie", store: store, state: store.navigationState, hasData: store.navigation != nil, reload: { await store.loadNavigation() }) {
            if let n = store.navigation {
                Picker("Periode", selection: $store.days) {
                    Text("7 dagen").tag(7)
                    Text("30 dagen").tag(30)
                    Text("90 dagen").tag(90)
                }
                .pickerStyle(.segmented)
                tiles(n)
                LaadvrijDaysCard(navigation: n)
                if !n.errors.isEmpty { errorsCard(n.errors) }
                LaadvrijReportsCard(store: store, reports: n.reports, asking: $asking)
                reportersCard(n)
                blocksCard(n)
                Text(app == .routevrij ? "Alleen dagtotalen: plekken, routes en bestemmingen worden nooit bewaard. Melders hebben alleen een volgnummer."
                     : "Alleen dagtotalen: plekken, routes en bestemmingen worden nooit bewaard. De code van een melder verandert elke dag.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .task { if store.navigationState.isStale { await store.loadNavigation() } }
        .onChange(of: store.days) { _, _ in Task { await store.loadNavigation() } }
        .alert(asking.map { Text($0.title) } ?? Text(verbatim: ""), isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }), presenting: asking) { q in
            Button(q.button, role: q.destructive ? .destructive : nil) { Task { await store.perform(q.action) } }
            Button("Annuleren", role: .cancel) {}
        } message: { Text($0.note) }
    }

    private func tiles(_ n: LaadvrijNavigation) -> some View {
        let active = n.reports.filter(\.active).count
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
            if n.has("routes") {
                BekendrTile(title: "Routes vandaag", value: n.routeDays(in: app).last?.value("routes") ?? 0, symbol: "point.topleft.down.to.point.bottomright.curvepath", color: LaadvrijPalette.brand,
                            note: app == .routevrij ? (n.routevrijDays == nil ? "Routevrij en Laadvrij samen" : "Alleen Routevrij") : nil)
            }
            if n.has("fouten") {
                BekendrTile(title: "Mislukt", value: n.today("fouten"), symbol: "xmark.octagon", color: n.today("fouten") > 0 ? Theme.bad : Color.secondary, note: "Vandaag")
            }
            BekendrTile(title: "Actieve meldingen", value: active, symbol: "exclamationmark.bubble.fill", color: Theme.build, note: "\(n.reports.count) in 24 uur")
        }
    }

    private func errorsCard(_ errors: [LaadvrijNavigation.ErrorKind]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Mislukte verzoeken").font(Theme.display(.headline))
            ForEach(errors) { e in
                LabeledContent {
                    Text("\(e.today) vandaag · \(e.week) in 7 dagen").monospacedDigit()
                } label: { Text(verbatim: LaadvrijText.server(e.id)) }
                .font(.subheadline)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .lrCard()
    }

    private func reportersCard(_ n: LaadvrijNavigation) -> some View {
        let reporters = n.reporters
        return VStack(alignment: .leading, spacing: 10) {
            Text("Melders").font(Theme.display(.headline))
            if reporters.isEmpty { Text("Geen melders in de laatste 24 uur.").font(.subheadline).foregroundStyle(.secondary) }
            ForEach(reporters) { r in
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(verbatim: n.label(r.id, in: app)).font(.subheadline.monospaced().weight(.semibold))
                            if r.blocked { StatusPill(text: "Geblokkeerd", fg: Theme.bad, bg: Theme.bad.opacity(0.12)) }
                        }
                        Text("\(r.count) meldingen · \(r.denied) keer ontkend · \(r.deleted) gewist").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Menu {
                        if !r.blocked {
                            Button { asking = .block(r.id, n.label(r.id, in: app)) } label: { Label("Blokkeren", systemImage: "nosign") }
                        }
                        Button(role: .destructive) { asking = .deleteAll(r.id, n.label(r.id, in: app)) } label: { Label("Alle meldingen wissen", systemImage: "trash") }
                    } label: {
                        Image(systemName: "ellipsis.circle").font(.title3).frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .tint(LaadvrijPalette.brand)
                    .disabled(store.busy != nil)
                    .accessibilityLabel("Acties voor melder \(n.label(r.id, in: app))")
                }
                if r.id != reporters.last?.id { Divider() }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .lrCard()
    }

    @ViewBuilder private func blocksCard(_ n: LaadvrijNavigation) -> some View {
        let blocks = n.blocks
        if !blocks.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("Geblokkeerd").font(Theme.display(.headline))
                ForEach(blocks) { b in
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(verbatim: b.reporter.map { n.label($0, in: app) } ?? String(localized: "Code van een eerdere dag")).font(.subheadline.weight(.semibold))
                            if let s = b.since { Text("Sinds \(s.formatted(date: .abbreviated, time: .shortened))").font(.caption).foregroundStyle(.secondary) }
                            if let t = b.until { Text("Tot \(t.formatted(date: .abbreviated, time: .omitted))").font(.caption).foregroundStyle(.secondary) }
                        }
                        Spacer()
                        Button("Deblokkeren") { asking = .unblock(b.id) }
                            .buttonStyle(.bordered)
                            .tint(LaadvrijPalette.brand)
                            .disabled(store.busy != nil)
                    }
                    if b.id != blocks.last?.id { Divider() }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .lrCard()
        }
    }
}

// MARK: grafiek per dag

private struct LaadvrijDaysCard: View {
    let navigation: LaadvrijNavigation
    @State private var metric = "routes"
    @Environment(\.navigationApp) private var app

    private static let metrics = ["routes", "fouten", "ms", "meldingen", "stemmen", "parkeren", "langs", "rond"]

    private static func title(_ m: String) -> LocalizedStringKey {
        switch m {
        case "fouten": "Mislukte verzoeken"
        case "ms": "Wachttijd op een route (ms)"
        case "meldingen": "Meldingen van gebruikers"
        case "stemmen": "Stemmen op meldingen"
        case "parkeren": "Parkeren gezocht"
        case "langs": "Gezocht langs de route"
        case "rond": "Verkeer zonder route"
        default: "Routes"
        }
    }

    private struct Point: Identifiable {
        let id: String
        let date: Date
        let mode: String
        let value: Int
    }

    private var modes: [(key: String, name: String)] {
        [("auto", String(localized: "Auto")), ("fiets", String(localized: "Fiets")), ("lopen", String(localized: "Lopen"))]
    }

    private var hasModes: Bool { app != .routevrij && modes.contains { navigation.has($0.key) } }

    private var points: [Point] {
        navigation.days.flatMap { d in modes.map { Point(id: d.id + $0.key, date: d.date, mode: $0.name, value: d.value($0.key)) } }
    }

    var body: some View {
        let available = Self.metrics.filter { navigation.has($0) }
        let m = available.contains(metric) ? metric : available.first ?? "routes"
        let days = m == "routes" ? navigation.routeDays(in: app) : navigation.days
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Per dag").font(Theme.display(.headline))
                Spacer()
                Picker("Wat de grafiek toont", selection: Binding(get: { m }, set: { metric = $0 })) {
                    ForEach(available, id: \.self) { Text(Self.title($0)).tag($0) }
                }
                .labelsHidden()
                .tint(LaadvrijPalette.brand)
            }
            if days.allSatisfy({ $0.value(m) == 0 }) {
                Text("Nog niets in deze periode.").font(.footnote).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 100)
            } else if m == "routes" && hasModes {
                Chart(points) { p in
                    BarMark(x: .value("Dag", p.date, unit: .day), y: .value("Aantal", p.value))
                        .foregroundStyle(by: .value("Soort", p.mode))
                }
                .chartForegroundStyleScale(domain: modes.map(\.name), range: [LaadvrijPalette.brand, LaadvrijPalette.bike, LaadvrijPalette.walk])
                .chartLegend(position: .bottom)
                .chartXAxis { axis }
                .frame(height: 220)
            } else {
                Chart(days) { d in
                    BarMark(x: .value("Dag", d.date, unit: .day), y: .value("Aantal", d.value(m)))
                        .foregroundStyle(m == "fouten" ? Theme.bad : LaadvrijPalette.brand)
                }
                .chartXAxis { axis }
                .frame(height: 220)
            }
            if m != "ms" {
                Text("Totaal in deze periode: \(days.reduce(0) { $0 + $1.value(m) })").font(.caption).foregroundStyle(.secondary)
            }
            if app == .routevrij {
                Text(m == "routes" && navigation.routevrijDays != nil ? "Alleen Routevrij" : "Routevrij en Laadvrij samen").font(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .lrCard()
    }

    private var axis: some AxisContent {
        AxisMarks(values: .automatic(desiredCount: 5)) { _ in
            AxisGridLine()
            AxisValueLabel(format: .dateTime.day().month(.abbreviated))
        }
    }
}

// MARK: meldingen op de kaart

private struct LaadvrijReportsCard: View {
    let store: LaadvrijStore
    let reports: [LaadvrijNavigation.Report]
    @Binding var asking: LaadvrijNavigationView.Question?
    @State private var selected: String?
    @State private var camera: MapCameraPosition = .automatic
    @State private var showAll = false
    @Environment(\.navigationApp) private var app

    private func name(_ code: String) -> String { store.navigation?.label(code, in: app) ?? code }

    var body: some View {
        let onMap = reports.filter(\.hasPlace)
        VStack(alignment: .leading, spacing: 10) {
            Text("Meldingen van gebruikers").font(Theme.display(.headline))
            if reports.isEmpty {
                Text("Geen meldingen in de laatste 24 uur.").font(.subheadline).foregroundStyle(.secondary)
            }
            if !onMap.isEmpty {
                Map(position: $camera, selection: $selected) {
                    ForEach(onMap) { r in
                        let look = LaadvrijText.report(r.kind)
                        Marker(look.name, systemImage: look.symbol, coordinate: CLLocationCoordinate2D(latitude: r.lat, longitude: r.lon))
                            .tint(r.active ? LaadvrijPalette.button : Color.gray)
                            .tag(r.id)
                    }
                }
                .mapControls { MapCompass(); MapScaleView() }
                .frame(height: 340)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                Text("Grijs is verlopen of weggestemd. Tik op een melding voor de knoppen.").font(.caption).foregroundStyle(.secondary)
            }
            if let r = reports.first(where: { $0.id == selected }) {
                row(r)
                    .padding(10)
                    .background(LaadvrijPalette.brand.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            let rest = reports.filter { $0.id != selected }
            let shown = showAll ? rest : Array(rest.prefix(8))
            ForEach(shown) { r in
                row(r)
                if r.id != shown.last?.id { Divider() }
            }
            if rest.count > 8 {
                Button(showAll ? "Minder tonen" : "Alle \(rest.count) tonen") { showAll.toggle() }
                    .font(.subheadline).tint(LaadvrijPalette.brand)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .lrCard()
    }

    private func row(_ r: LaadvrijNavigation.Report) -> some View {
        let look = LaadvrijText.report(r.kind)
        return HStack(spacing: 10) {
            Button {
                selected = r.id
                if r.hasPlace {
                    withAnimation {
                        camera = .region(MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: r.lat, longitude: r.lon),
                                                            latitudinalMeters: 3000, longitudinalMeters: 3000))
                    }
                }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: look.symbol).foregroundStyle(r.active ? LaadvrijPalette.brand : Color.secondary).frame(width: 24)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(verbatim: look.name).font(.subheadline.weight(.semibold)).foregroundStyle(Color.primary)
                            if !r.active { StatusPill(text: "Verlopen", fg: .secondary, bg: Color.secondary.opacity(0.14)) }
                            if r.blocked { StatusPill(text: "Geblokkeerd", fg: Theme.bad, bg: Theme.bad.opacity(0.12)) }
                        }
                        HStack(spacing: 6) {
                            LaadvrijAgo(date: r.at)
                            Text("\(r.confirmed) keer bevestigd, \(r.denied) keer ontkend")
                        }
                        .font(.caption).foregroundStyle(.secondary)
                        if let m = r.reporter { Text("Melder \(name(m))").font(.caption).foregroundStyle(.secondary) }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Toont de melding op de kaart")
            Menu {
                Button(role: .destructive) { asking = .delete(r.id) } label: { Label("Melding wissen", systemImage: "trash") }
                if let m = r.reporter {
                    if !r.blocked { Button { asking = .block(m, name(m)) } label: { Label("Melder blokkeren", systemImage: "nosign") } }
                    Button(role: .destructive) { asking = .deleteAll(m, name(m)) } label: { Label("Alles van deze melder wissen", systemImage: "trash.slash") }
                }
            } label: {
                Image(systemName: "ellipsis.circle").font(.title3).frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .tint(LaadvrijPalette.brand)
            .disabled(store.busy != nil)
            .accessibilityLabel("Acties voor \(look.name)")
        }
    }
}
