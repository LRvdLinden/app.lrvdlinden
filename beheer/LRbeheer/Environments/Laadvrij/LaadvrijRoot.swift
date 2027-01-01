import SwiftUI

/// Beheeromgeving Laadvrij: de statistieken van stats.lrvdlinden.app (net als Weekdot en BackupTools), met daarnaast het
/// eigen beheer van laadvrij.lrvdlinden.app: bronnen en schakelaars, navigatie en een paal opzoeken.
/// Elk deel heeft zijn eigen sessie; Eén inlog regelt beide.
struct LaadvrijRoot: View {
    @State private var store = LaadvrijStore.shared
    @State private var stats = StatsAuth.shared
    @State private var part: LaadvrijStore.Part = .stats

    var body: some View {
        VStack(spacing: 0) {
            Picker("Onderdeel", selection: $part) {
                Text("Statistieken").tag(LaadvrijStore.Part.stats)
                Text("Bronnen").tag(LaadvrijStore.Part.sources)
                Text("Navigatie").tag(LaadvrijStore.Part.navigation)
                Text("Paal").tag(LaadvrijStore.Part.lookup)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16).padding(.vertical, 8)
            .frame(maxWidth: 560)

            Group {
                if part == .stats {
                    StatsSection(env: .laadvrij)
                } else if !store.isSignedIn {
                    LaadvrijLoginView(store: store)
                } else {
                    switch part {
                    case .navigation: LaadvrijNavigationView(store: store)
                    case .lookup: LaadvrijLookupView(store: store)
                    default: LaadvrijSourcesView(store: store)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Theme.bg.ignoresSafeArea())
        .onAppear { takeRequest() }
        .onChange(of: store.requested) { _, _ in takeRequest() }
        .onChange(of: stats.requestedApp) { _, _ in takeRequest() }
    }

    /// Een tik op een melding of een link: bronnen, navigatie, paal of een onderdeel van de statistieken.
    private func takeRequest() {
        if let r = store.requested, store.requestedApp == .laadvrij {
            store.requested = nil
            part = r
        } else if stats.requestedApp == "laadvrij" {
            part = .stats
        }
    }
}

enum LaadvrijPalette {
    static let brand = Color(light: 0x5B2CC9, dark: 0xB79CF7)
    /// Knoppen met witte tekst: in beide weergaven genoeg contrast.
    static let button = Color(rgb: 0x5B2CC9)
    static let bike = Color(light: 0x0E9F6E, dark: 0x34D399)
    static let walk = Color(light: 0xE08A1E, dark: 0xF5B731)
}

/// Vaste opbouw van Bronnen, Navigatie en Paal: titel, vernieuwen, menu, fouten en omlaag trekken.
struct LaadvrijPage<Content: View>: View {
    let title: LocalizedStringKey
    let store: LaadvrijStore
    let state: LaadvrijStore.PageState
    /// Er zijn al gegevens: dan blijven die staan als vernieuwen mislukt.
    let hasData: Bool
    let reload: () async -> Void
    @ViewBuilder let content: Content
    @State private var confirmSignOut = false
    @Environment(\.openURL) private var openURL
    @Environment(\.navigationApp) private var app

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if state.oldServer {
                        ContentUnavailableView("Upload eerst de nieuwe website van Laadvrij", systemImage: "arrow.up.doc",
                                               description: Text("De server kent dit onderdeel nog niet. De statistieken werken gewoon door."))
                    } else {
                        if let e = state.error { LaadvrijErrorCard(text: e) }
                        if app == .routevrij { LaadvrijSharedNote() }
                        if hasData {
                            content
                        } else if state.loading {
                            ProgressView().frame(maxWidth: .infinity).padding(.top, 60)
                        } else {
                            ContentUnavailableView("Nog geen gegevens", systemImage: app == .routevrij ? "map" : "ev.charger",
                                                   description: Text("Trek omlaag om de gegevens op te halen."))
                        }
                    }
                }
                .padding(16)
                .frame(maxWidth: 900)
                .frame(maxWidth: .infinity)
            }
            .refreshable { await reload() }
            .background(Theme.bg)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { Task { await reload() } } label: { Label("Vernieuwen", systemImage: "arrow.clockwise") }
                        .disabled(state.loading)
                }
                ToolbarItem(placement: .secondaryAction) {
                    Menu {
                        Button { openURL(URL(string: "https://\(app.site)/beheer/")!) } label: { Label("Web-beheer openen", systemImage: "safari") }
                        Button { openURL(URL(string: "https://\(app.site)")!) } label: { Label(app.site, systemImage: "globe") }
                        Divider()
                        Button(role: .destructive) { confirmSignOut = true } label: { Label("Uitloggen", systemImage: "rectangle.portrait.and.arrow.right") }
                    } label: { Label("Meer", systemImage: "ellipsis.circle") }
                }
            }
            .confirmationDialog(app == .routevrij ? "Uitloggen bij Routevrij en Laadvrij?" : "Uitloggen bij Laadvrij?", isPresented: $confirmSignOut, titleVisibility: .visible) {
                Button("Uitloggen", role: .destructive) { store.signOut() }
            }
            .navigationDestination(for: LaadvrijHit.self) { LaadvrijStationView(store: store, hit: $0) }
        }
    }
}

extension EnvironmentValues {
    /// Voor welke app de gedeelde schermen van de Laadvrij-server worden getoond.
    @Entry var navigationApp: BeheerEnvironment = .laadvrij
}

/// Routevrij en Laadvrij delen één server; een wijziging raakt dus altijd beide apps.
struct LaadvrijSharedNote: View {
    var body: some View {
        Label("Routevrij en Laadvrij delen deze server. Wat je hier wijzigt, geldt voor allebei.", systemImage: "arrow.triangle.branch")
            .font(.footnote).foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct LaadvrijErrorCard: View {
    let text: String
    var body: some View {
        Label(text, systemImage: "exclamationmark.triangle.fill")
            .font(.footnote).foregroundStyle(Theme.bad)
            .frame(maxWidth: .infinity, alignment: .leading)
            .lrCard()
    }
}

/// Tijd geleden ("5 minuten geleden"), of "Nooit".
struct LaadvrijAgo: View {
    let date: Date?
    var body: some View {
        if let date { Text(date, format: .relative(presentation: .named)) } else { Text("Nooit") }
    }
}

// MARK: inloggen

struct LaadvrijLoginView: View {
    let store: LaadvrijStore
    @Environment(\.navigationApp) private var app
    @State private var user = ""
    @State private var password = ""
    @State private var busy = false
    @State private var error: String?
    @FocusState private var focus: Field?
    private enum Field { case user, password }

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                Image(app.iconAsset)
                    .resizable().scaledToFill()
                    .frame(width: 84, height: 84)
                    .clipShape(RoundedRectangle(cornerRadius: 84 * 0.2237, style: .continuous))
                    .padding(.top, 40)
                    .accessibilityHidden(true)
                VStack(spacing: 6) {
                    Text(app == .routevrij ? "Routevrij beheer" : "Laadvrij beheer").font(Theme.display(.title2))
                    Text(verbatim: app.site + "/beheer").font(.subheadline).foregroundStyle(.secondary)
                }
                VStack(spacing: 12) {
                    TextField("Gebruikersnaam", text: $user)
                        .textContentType(.username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focus, equals: .user)
                        .submitLabel(.next)
                        .onSubmit { focus = .password }
                    SecureField("Wachtwoord", text: $password)
                        .textContentType(.password)
                        .focused($focus, equals: .password)
                        .submitLabel(.go)
                        .onSubmit(signIn)
                }
                .textFieldStyle(.roundedBorder)
                if let error {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote).foregroundStyle(Theme.bad)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                Button(action: signIn) {
                    HStack {
                        if busy { ProgressView().tint(.white) }
                        Text("Inloggen").bold()
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .tint(LaadvrijPalette.button)
                .disabled(busy || user.isEmpty || password.isEmpty)
                Text("De gedeelde beheer-inlog. Je sessie (30 dagen) wordt alleen op dit apparaat bewaard, in de sleutelhanger.")
                    .font(.footnote).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(24)
            .frame(maxWidth: 440)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .sensoryFeedback(.error, trigger: error)
    }

    private func signIn() {
        guard !busy, !user.isEmpty, !password.isEmpty else { return }
        busy = true
        error = nil
        Task {
            defer { busy = false }
            let u = user.trimmingCharacters(in: .whitespaces), p = password
            do {
                try await store.signIn(user: u, password: p)
                password = ""
                // Zelfde inlog: de statistieken meteen ook, als dat nog niet gebeurd is.
                if !StatsAuth.shared.isSignedIn { Task { try? await StatsAuth.shared.signIn(user: u, password: p) } }
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}
