import SwiftUI

/// Tab Tarieven: de tarievencatalogus van Standr (tabel standr_catalog in het Standr-project) bekijken en aanpassen.
/// Apps halen deze tarieven op; eigen tarieven van gebruikers blijven altijd staan.
struct StandrCatalogView: View {
    @Bindable var store: StandrStore
    @State private var utility = "stroom"
    @State private var year: Int?
    @State private var editing: StandrCatalog.Row?
    @State private var copying = false
    @State private var failure: String?

    static let utilities: [(id: String, name: String, unit: String)] = [
        ("stroom", "Stroom", "kWh"), ("gas", "Gas", "m³"), ("water", "Water", "m³"), ("warmte", "Warmte", "GJ"),
    ]

    private var rows: [StandrCatalog.Row] { store.catalog?.rows.filter { $0.utility == utility } ?? [] }
    private var years: [Int] { Array(Set(rows.map(\.year))).sorted() }
    private var shownYear: Int? { year.flatMap { years.contains($0) ? $0 : nil } ?? years.last }
    private var shown: [StandrCatalog.Row] {
        rows.filter { $0.year == shownYear }.sorted { ($0.sort, $0.name) < ($1.sort, $1.name) }
    }

    var body: some View {
        Form {
            if let e = store.catalogError {
                Label(e, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Theme.bad)
            }
            Section {
                Picker("Voorziening", selection: $utility) {
                    ForEach(Self.utilities, id: \.id) { u in Text(u.name).tag(u.id) }
                }
                .pickerStyle(.segmented)
                if !years.isEmpty {
                    Picker("Jaar", selection: Binding(get: { shownYear ?? 0 }, set: { year = $0 })) {
                        ForEach(years, id: \.self) { y in Text(verbatim: String(y)).tag(y) }
                    }
                }
            } footer: {
                Text("Wijzigingen gelden voor nieuwe keuzes en voor gebruikers die het tarief nooit zelf aanpasten; eigen tarieven van gebruikers blijven altijd staan.")
            }

            if store.catalog == nil && store.catalogLoading {
                ProgressView().frame(maxWidth: .infinity)
            } else if store.catalog != nil {
                Section {
                    if shown.isEmpty {
                        Text("Nog geen tarieven voor deze voorziening.").foregroundStyle(.secondary)
                    }
                    ForEach(shown) { r in
                        Button { editing = r } label: { row(r) }
                            .buttonStyle(.plain)
                            .swipeActions {
                                Button(r.active ? "Uitzetten" : "Aanzetten") { Task { await toggle(r) } }
                                    .tint(r.active ? .orange : .green)
                            }
                    }
                } header: {
                    Text(verbatim: shownYear.map { "\(name(utility)) \($0)" } ?? name(utility))
                }

                Section {
                    Button { editing = StandrCatalog.Row(utility: utility, year: shownYear ?? Calendar.current.component(.year, from: .now)) } label: {
                        Label("Leverancier toevoegen", systemImage: "plus.circle")
                    }
                    Button { copying = true } label: { Label("Jaar kopiëren", systemImage: "doc.on.doc") }
                        .disabled(years.isEmpty)
                }

                Section("Catalogus") {
                    LabeledContent("Versie", value: store.catalog?.version.map { String($0) } ?? "–")
                    LabeledContent("Laatste wijziging", value: store.catalog?.lastChange?.formatted(date: .abbreviated, time: .shortened) ?? "–")
                    LabeledContent("Tarieven", value: (store.catalog?.rows.count ?? 0).formatted())
                }
            }
        }
        .formStyle(.grouped)
        .task { if store.catalog == nil { await store.loadCatalog() } }
        .refreshable { await store.loadCatalog() }
        .sheet(item: $editing) { r in
            StandrCatalogEditor(store: store, original: r, unit: unit(r.utility))
        }
        .sheet(isPresented: $copying) {
            StandrCatalogCopySheet(store: store, years: years, utility: utility)
        }
        .alert("Lukt niet", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(failure ?? "") }
    }

    private func row(_ r: StandrCatalog.Row) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(r.name).font(.body.weight(.semibold))
                    if r.isDynamic { tag("dynamisch") }
                    if !r.active { tag("uit") }
                }
                Text(verbatim: summary(r)).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text(verbatim: "\(Self.euro(r.unitPrice, digits: 4)) / \(unit(r.utility))")
                .font(.subheadline).monospacedDigit()
        }
        .opacity(r.active ? 1 : 0.5)
        .contentShape(Rectangle())
    }

    private func tag(_ t: LocalizedStringKey) -> some View {
        Text(t).font(.caption2.weight(.semibold)).padding(.horizontal, 6).padding(.vertical, 2)
            .background(.quaternary, in: Capsule())
    }

    private func summary(_ r: StandrCatalog.Row) -> String {
        var parts: [String] = []
        let fixed = r.fixedPerYear + r.gridPerYear + r.meterPerYear + r.rentPerYear
        if fixed > 0 { parts.append(String(format: String(localized: "vast %@ p/j"), Self.euro(fixed, digits: 2))) }
        if r.reductionPerYear > 0 { parts.append(String(format: String(localized: "vermindering %@"), Self.euro(r.reductionPerYear, digits: 2))) }
        if r.isDynamic { parts.append(String(format: String(localized: "opslag %@"), Self.euro(r.dynamicMarkup, digits: 4))) }
        return parts.joined(separator: " · ")
    }

    private func toggle(_ r: StandrCatalog.Row) async {
        do { try await store.setCatalogActive(r, !r.active) } catch { failure = error.localizedDescription }
    }

    private func name(_ u: String) -> String { Self.utilities.first { $0.id == u }?.name ?? u }
    private func unit(_ u: String) -> String { Self.utilities.first { $0.id == u }?.unit ?? "" }

    static func euro(_ v: Double, digits: Int) -> String {
        v.formatted(.currency(code: "EUR").precision(.fractionLength(2...digits)).locale(Locale(identifier: "nl_NL")))
    }
}

/// Tarief bewerken of toevoegen.
struct StandrCatalogEditor: View {
    @Bindable var store: StandrStore
    let original: StandrCatalog.Row
    let unit: String
    @State private var row: StandrCatalog.Row
    @State private var saving = false
    @State private var failure: String?
    @Environment(\.dismiss) private var dismiss

    init(store: StandrStore, original: StandrCatalog.Row, unit: String) {
        self.store = store
        self.original = original
        self.unit = unit
        _row = State(initialValue: original)
    }

    private var isNew: Bool { original.id.isEmpty }
    private var valid: Bool {
        let n = row.name.trimmingCharacters(in: .whitespaces)
        return (1...60).contains(n.count) && (2020...2100).contains(row.year)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Naam", text: $row.name)
                        .disabled(!isNew)
                    Stepper(value: $row.year, in: 2020...2100) {
                        LabeledContent("Jaar", value: String(row.year))
                    }
                    .disabled(!isNew)
                    Toggle("Dynamisch contract", isOn: $row.isDynamic)
                    if row.utility == "stroom" { Toggle("Werkt met Tibber", isOn: $row.supportsTibber) }
                    Toggle("Aan (zichtbaar bij nieuwe keuzes)", isOn: $row.active)
                } footer: {
                    if !isNew { Text("Naam en jaar liggen vast; voor een ander jaar gebruik je Jaar kopiëren.") }
                }
                Section {
                    money(row.isDynamic ? "Marktprijs (reserve) per \(unit)" : "Prijs per \(unit)", $row.unitPrice, digits: 4)
                    if row.isDynamic {
                        money("Opslag per \(unit)", $row.dynamicMarkup, digits: 4)
                        money("Energiebelasting per \(unit)", $row.energyTaxPerUnit, digits: 4)
                    }
                    money(row.utility == "water" ? "Belasting op leidingwater per \(unit)" : "Extra belasting per \(unit)", $row.extraTaxPerUnit, digits: 4)
                } header: { Text("Per eenheid (incl. btw)") }
                Section {
                    money(row.utility == "water" ? "Vastrecht" : "Vaste leveringskosten", $row.fixedPerYear, digits: 2)
                    money("Netbeheerkosten", $row.gridPerYear, digits: 2)
                    money("Meetkosten", $row.meterPerYear, digits: 2)
                    money(row.utility == "warmte" ? "Huur afleverset" : "Huur", $row.rentPerYear, digits: 2)
                    money("Vermindering energiebelasting", $row.reductionPerYear, digits: 2)
                } header: { Text("Per jaar (incl. btw)") }
                Section {
                    TextField("Opmerking voor gebruikers", text: $row.note, axis: .vertical).lineLimit(2...6)
                    Stepper(value: $row.sort, in: 0...10000) { LabeledContent("Volgorde", value: String(row.sort)) }
                }
                if let failure {
                    Section { Label(failure, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Theme.bad) }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(isNew ? "Leverancier toevoegen" : row.name)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuleren") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Bewaar") { Task { await save() } }.disabled(!valid || saving || row == original)
                }
            }
        }
    }

    private func money(_ title: String, _ value: Binding<Double>, digits: Int) -> some View {
        LabeledContent {
            TextField(title, value: value, format: .number.precision(.fractionLength(0...digits)).locale(Locale(identifier: "nl_NL")))
                .multilineTextAlignment(.trailing)
                #if os(iOS)
                .keyboardType(.decimalPad)
                #endif
                .monospacedDigit()
                .frame(maxWidth: 140)
        } label: {
            Text(verbatim: title)
        }
    }

    private func save() async {
        saving = true
        defer { saving = false }
        var r = row
        r.name = r.name.trimmingCharacters(in: .whitespaces)
        do {
            try await store.saveCatalog(r)
            dismiss()
        } catch {
            failure = error.localizedDescription
        }
    }
}

/// Alle tarieven van een jaar naar een nieuw jaar kopiëren (bestaande worden overgeslagen).
struct StandrCatalogCopySheet: View {
    @Bindable var store: StandrStore
    let years: [Int]
    let utility: String
    @State private var from: Int
    @State private var to: Int
    @State private var onlyThis = true
    @State private var busy = false
    @State private var result: String?
    @Environment(\.dismiss) private var dismiss

    init(store: StandrStore, years: [Int], utility: String) {
        self.store = store
        self.years = years
        self.utility = utility
        let last = years.last ?? Calendar.current.component(.year, from: .now)
        _from = State(initialValue: last)
        _to = State(initialValue: last + 1)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Van", selection: $from) { ForEach(years, id: \.self) { Text(verbatim: String($0)).tag($0) } }
                    Stepper(value: $to, in: 2020...2100) { LabeledContent("Naar", value: String(to)) }
                    Toggle("Alleen deze voorziening", isOn: $onlyThis)
                } footer: {
                    Text("Kopieert de tarieven met dezelfde bedragen; pas ze daarna aan. Tarieven die in het nieuwe jaar al bestaan, blijven zoals ze zijn.")
                }
                if let result { Section { Text(result) } }
            }
            .formStyle(.grouped)
            .navigationTitle("Jaar kopiëren")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Sluiten") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Kopieer") {
                        Task {
                            busy = true
                            defer { busy = false }
                            do {
                                let n = try await store.copyCatalogYear(from: from, to: to, utility: onlyThis ? utility : nil)
                                result = String(format: String(localized: "%lld tarieven gekopieerd naar %@."), n, String(to))
                            } catch {
                                result = error.localizedDescription
                            }
                        }
                    }
                    .disabled(busy || from == to)
                }
            }
        }
    }
}
