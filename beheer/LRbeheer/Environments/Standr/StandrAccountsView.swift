import SwiftUI

/// Tab Accounts: de accounts van Standr (Auth van het Standr-project) met e-mail, voornaam en status.
/// Acties per account: wachtwoord-reset sturen (mail met link; het beheer stelt nooit zelf een wachtwoord in),
/// blokkeren/deblokkeren en verwijderen (e-mailadres overtypen ter bevestiging).
struct StandrAccountsView: View {
    @Bindable var store: StandrStore
    @State private var search = ""
    @State private var filter = "all"
    @State private var page = 1
    @State private var selected: StandrAccounts.Account?

    static let filters: [(id: String, name: String)] = [
        ("all", "Alle"), ("unconfirmed", "Onbevestigd"), ("blocked", "Geblokkeerd"), ("active30", "Actief 30 d"),
    ]

    var body: some View {
        Form {
            if let e = store.accountsError {
                Label(e, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Theme.bad)
            }
            if let t = store.accounts?.totals {
                Section("Totaal") {
                    LabeledContent("Accounts", value: t.all.formatted())
                    LabeledContent("Bevestigd", value: t.confirmed.formatted())
                    LabeledContent("Nieuw (7 dagen)", value: t.new7d.formatted())
                    LabeledContent("Geblokkeerd", value: t.blocked.formatted())
                }
            }
            Section {
                Picker("Filter", selection: $filter) {
                    ForEach(Self.filters, id: \.id) { f in Text(LocalizedStringKey(f.name)).tag(f.id) }
                }
                .pickerStyle(.segmented)
            }
            if store.accounts == nil && store.accountsLoading {
                ProgressView().frame(maxWidth: .infinity)
            } else if let a = store.accounts {
                Section {
                    if a.accounts.isEmpty {
                        Text("Geen accounts gevonden.").foregroundStyle(.secondary)
                    }
                    ForEach(a.accounts) { acc in
                        Button { selected = acc } label: { row(acc) }
                            .buttonStyle(.plain)
                    }
                } header: {
                    Text(String(format: String(localized: "%lld accounts"), a.count))
                } footer: {
                    if a.pages > 1 { pager(a) }
                }
            }
        }
        .formStyle(.grouped)
        .searchable(text: $search, prompt: Text("Zoek op e-mail of naam"))
        .onSubmit(of: .search) { page = 1; reload() }
        .onChange(of: search) { _, v in if v.isEmpty { page = 1; reload() } }
        .onChange(of: filter) { _, _ in page = 1; reload() }
        .task { if store.accounts == nil { await store.loadAccounts() } }
        .refreshable { await store.loadAccounts(search: search, filter: filter, page: page) }
        .sheet(item: $selected) { acc in
            StandrAccountDetail(store: store, account: acc) { reload() }
        }
    }

    func reload() {
        Task { await store.loadAccounts(search: search, filter: filter, page: page) }
    }

    private func row(_ a: StandrAccounts.Account) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: a.email).font(.body.weight(.medium)).lineLimit(1).truncationMode(.middle)
                HStack(spacing: 6) {
                    if !a.firstName.isEmpty { Text(verbatim: a.firstName) }
                    if let d = a.created { Text(d, format: .dateTime.day().month(.abbreviated).year()) }
                    Text(verbatim: a.platform)
                }
                .font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 6)
            if a.blocked {
                Label("Geblokkeerd", systemImage: "nosign").labelStyle(.iconOnly).foregroundStyle(Theme.bad)
            } else if !a.confirmed {
                Label("Onbevestigd", systemImage: "envelope.badge").labelStyle(.iconOnly).foregroundStyle(.orange)
            } else {
                Label("Bevestigd", systemImage: "checkmark.seal.fill").labelStyle(.iconOnly).foregroundStyle(.green)
            }
        }
        .contentShape(Rectangle())
    }

    private func pager(_ a: StandrAccounts) -> some View {
        HStack {
            Button { page = max(1, page - 1); reload() } label: { Label("Vorige", systemImage: "chevron.left") }
                .disabled(page <= 1 || store.accountsLoading)
            Spacer()
            Text(String(format: String(localized: "Pagina %lld van %lld"), a.page, a.pages))
            Spacer()
            Button { page = min(a.pages, page + 1); reload() } label: { Label("Volgende", systemImage: "chevron.right") }
                .disabled(page >= a.pages || store.accountsLoading)
        }
        .buttonStyle(.borderless)
    }
}

/// Details en acties van één account.
struct StandrAccountDetail: View {
    @Bindable var store: StandrStore
    let account: StandrAccounts.Account
    var changed: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var busy = false
    @State private var message: String?
    @State private var failure: String?
    @State private var confirmReset = false
    @State private var confirmBlock = false
    @State private var deleting = false
    @State private var typed = ""

    private var a: StandrAccounts.Account { account }

    var body: some View {
        NavigationStack {
            Form {
                Section("Account") {
                    LabeledContent("E-mail") { Text(verbatim: a.email).textSelection(.enabled) }
                    LabeledContent("Voornaam") { Text(verbatim: a.firstName.isEmpty ? "–" : a.firstName) }
                    LabeledContent("Aangemaakt", value: a.created?.formatted(date: .abbreviated, time: .shortened) ?? "–")
                    LabeledContent("Bevestigd") { Text(a.confirmed ? "Ja" : "Nee") }
                    LabeledContent("Laatst ingelogd", value: a.lastSignIn?.formatted(date: .abbreviated, time: .shortened) ?? "–")
                    LabeledContent("Geblokkeerd") { Text(a.blocked ? "Ja" : "Nee") }
                    LabeledContent("Aangemaakt via", value: a.platform)
                    if let r = a.readings { LabeledContent("Meterstanden", value: r.formatted()) }
                }
                if let m = message {
                    Label(m, systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                }
                if let f = failure {
                    Label(f, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Theme.bad)
                }
                Section {
                    Button { confirmReset = true } label: { Label("Wachtwoord-reset sturen", systemImage: "key") }
                    Button { confirmBlock = true } label: {
                        Label(a.blocked ? "Deblokkeren" : "Blokkeren", systemImage: a.blocked ? "lock.open" : "nosign")
                    }
                } footer: {
                    Text("Een reset stuurt een mail met een link waarmee de gebruiker zelf een nieuw wachtwoord kiest. Na blokkeren kan het account niet meer inloggen; een al open sessie stopt binnen een uur.")
                }
                Section {
                    Button(role: .destructive) { typed = ""; deleting = true } label: { Label("Verwijderen", systemImage: "trash") }
                } footer: {
                    Text("Verwijdert het account en alle gegevens (woningen, meterstanden, kosten). Dit kan niet ongedaan worden.")
                }
            }
            .formStyle(.grouped)
            .disabled(busy)
            .navigationTitle(a.firstName.isEmpty ? String(localized: "Account") : a.firstName)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Klaar") { dismiss() } }
            }
            .confirmationDialog("Wachtwoord-reset sturen?", isPresented: $confirmReset, titleVisibility: .visible) {
                Button("Mail sturen") { run { try await store.sendReset(a); return String(localized: "Resetmail verstuurd.") } }
            } message: {
                Text(verbatim: a.email)
            }
            .confirmationDialog(a.blocked ? "Account deblokkeren?" : "Account blokkeren?", isPresented: $confirmBlock, titleVisibility: .visible) {
                Button(a.blocked ? "Deblokkeren" : "Blokkeren", role: a.blocked ? nil : .destructive) {
                    let to = !a.blocked
                    run(close: true) {
                        try await store.setBlocked(a, to)
                        return to ? String(localized: "Account geblokkeerd.") : String(localized: "Account gedeblokkeerd.")
                    }
                }
            }
            .alert("Account verwijderen?", isPresented: $deleting) {
                TextField("E-mailadres", text: $typed)
                    .autocorrectionDisabled()
                    #if os(iOS)
                    .textContentType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.emailAddress)
                    #endif
                Button("Verwijderen", role: .destructive) {
                    let confirm = typed
                    guard confirm.trimmingCharacters(in: .whitespaces).lowercased() == a.email.lowercased() else {
                        failure = String(localized: "Het e-mailadres klopt niet; het account is niet verwijderd.")
                        return
                    }
                    run(close: true) { try await store.deleteAccount(a, confirm: confirm); return String(localized: "Account verwijderd.") }
                }
                Button("Annuleren", role: .cancel) {}
            } message: {
                Text(String(format: String(localized: "Typ %@ om te bevestigen. Alle gegevens van dit account worden verwijderd."), a.email))
            }
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 520)
        #endif
    }

    private func run(close: Bool = false, _ work: @escaping () async throws -> String) {
        busy = true
        failure = nil
        message = nil
        Task {
            defer { busy = false }
            do {
                message = try await work()
                changed()
                if close { dismiss() }
            } catch {
                failure = error.localizedDescription
            }
        }
    }
}
