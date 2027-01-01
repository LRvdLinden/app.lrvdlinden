import SwiftUI

/// Bronnen: status van elke databron, daglimieten, schakelaars en de waarschuwing op dit apparaat.
struct LaadvrijSourcesView: View {
    let store: LaadvrijStore
    @State private var push = CentralPush.shared
    @State private var testing = false
    @State private var testResult: String?
    @State private var turningOff: LaadvrijSwitch?
    @Environment(\.navigationApp) private var app

    var body: some View {
        LaadvrijPage(title: "Bronnen", store: store, state: store.sourcesState, hasData: store.sources != nil, reload: { await store.loadSources() }) {
            if let s = store.sources?.shown(in: app) {
                if s.failing > 0 {
                    Label("\(s.failing) bronnen met een storing", systemImage: "xmark.octagon.fill")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.bad)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .lrCard()
                }
                sourcesCard(s)
                if !s.limits.isEmpty { limitsCard(s.limits) }
                if !store.switches.isEmpty { switchesCard }
                if let on = s.warnings { warningsCard(on) }
            }
        }
        .task { if store.sourcesState.isStale { await store.loadSources() } }
        .confirmationDialog(turningOff.map { String(format: String(localized: "%@ uitzetten?"), $0.name) } ?? "",
                            isPresented: Binding(get: { turningOff != nil }, set: { if !$0 { turningOff = nil } }),
                            titleVisibility: .visible, presenting: turningOff) { s in
            Button("Uitzetten", role: .destructive) { Task { await store.setSwitch(s.id, false) } }
        } message: { _ in
            Text(app == .routevrij ? "Dit geldt meteen voor iedereen met Routevrij én Laadvrij, zonder app-update. Je kunt het altijd weer aanzetten."
                 : "Dit geldt meteen voor iedereen met de app, zonder app-update. Je kunt het altijd weer aanzetten.")
        }
    }

    private func sourcesCard(_ s: LaadvrijSources) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Databronnen").font(Theme.display(.headline))
            if s.sources.isEmpty { Text("Nog geen gegevens").font(.subheadline).foregroundStyle(.secondary) }
            ForEach(s.sources) { b in
                LaadvrijSourceRow(source: b)
                if b.id != s.sources.last?.id { Divider() }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .lrCard()
    }

    private func limitsCard(_ limits: [LaadvrijSources.Limit]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Daglimieten").font(Theme.display(.headline))
            ForEach(limits) { g in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(verbatim: g.name)
                        Spacer()
                        Text("\(g.now) van \(g.max)").monospacedDigit().foregroundStyle(.secondary)
                    }
                    .font(.subheadline)
                    ProgressView(value: g.share)
                        .tint(g.share >= 1 ? Theme.bad : g.share >= 0.8 ? Theme.build : LaadvrijPalette.brand)
                        .accessibilityHidden(true)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .lrCard()
    }

    private var switchesCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Schakelaars").font(Theme.display(.headline))
            Text("Zet een functie voor iedereen uit of aan, zonder app-update.").font(.caption).foregroundStyle(.secondary)
            ForEach(store.switches) { s in
                Toggle(isOn: Binding(get: { s.on }, set: { on in
                    if on { Task { await store.setSwitch(s.id, true) } } else { turningOff = s }
                })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: s.name).font(.subheadline.weight(.semibold))
                        if let n = s.note { Text(verbatim: n).font(.caption).foregroundStyle(.secondary) }
                        if let at = s.at {
                            Text("Gewijzigd: \(at.formatted(date: .abbreviated, time: .shortened))").font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
                .tint(LaadvrijPalette.button)
                .disabled(store.busy != nil)
                if s.id != store.switches.last?.id { Divider() }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .lrCard()
    }

    private func warningsCard(_ on: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle(isOn: Binding(get: { on }, set: { v in Task { await store.setWarnings(v) } })) {
                Label("Waarschuw mij bij een storing", systemImage: "bell.badge").font(.subheadline.weight(.semibold))
            }
            .tint(LaadvrijPalette.button)
            .disabled(store.busy != nil)
            Text("Een pushmelding als een bron 10 minuten stuk is, de controle van de palen stilstaat of de daglimiet van routes bijna op is. Eén keer per storing en hooguit 6 per dag. Geldt voor al je beheer-apparaten.")
                .font(.caption).foregroundStyle(.secondary)
            if on, push.permission == .denied || push.permission == .notDetermined {
                Button { Task { await push.requestPermission() } } label: { Label("Meldingen op dit apparaat aanzetten", systemImage: "bell") }
                    .font(.subheadline)
                    .tint(LaadvrijPalette.brand)
            } else if on {
                Button {
                    testing = true
                    Task { testResult = await store.testPush(); testing = false }
                } label: { Label("Stuur een testmelding", systemImage: "paperplane") }
                    .font(.subheadline)
                    .tint(LaadvrijPalette.brand)
                    .disabled(testing)
                if let testResult { Text(verbatim: testResult).font(.caption).foregroundStyle(.secondary) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .lrCard()
    }
}

private struct LaadvrijSourceRow: View {
    let source: LaadvrijSources.Source

    private var look: (text: LocalizedStringKey, symbol: String, color: Color) {
        switch source.status {
        case .good: ("Goed", "checkmark.circle.fill", Theme.good)
        case .slow: ("Traag", "tortoise.fill", Theme.build)
        case .failed: ("Storing", "xmark.octagon.fill", Theme.bad)
        case .unknown: ("Onbekend", "questionmark.circle", Color.secondary)
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: look.symbol).foregroundStyle(look.color).frame(width: 22).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline) {
                    Text(verbatim: source.name).font(.subheadline.weight(.semibold))
                    Spacer()
                    Text(look.text).font(.caption.weight(.semibold)).foregroundStyle(look.color)
                }
                HStack(spacing: 6) {
                    if source.seen != nil { LaadvrijAgo(date: source.seen) } else { Text("Vandaag nog niet gebruikt") }
                    if let ms = source.ms, ms > 0 { Text(verbatim: "· \(ms.formatted()) ms") }
                }
                .font(.caption).foregroundStyle(.secondary)
                if let g = source.goodToday, let f = source.failedToday, g + f > 0 {
                    Text("Vandaag: \(g) goed, \(f) fout").font(.caption).foregroundStyle(.secondary)
                }
                if source.status == .failed {
                    if let e = source.error { Text(verbatim: e).font(.caption).foregroundStyle(look.color) }
                    if let d = source.goodAt {
                        Text("Laatst goed: \(d.formatted(date: .abbreviated, time: .shortened))").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}
