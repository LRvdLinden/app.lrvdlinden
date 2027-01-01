import SwiftUI

/// Beheeromgeving Routevrij: de statistieken van stats.lrvdlinden.app, met daarnaast navigatie en bronnen.
///
/// Routevrij heeft geen eigen server: navigatie, meldingen en bronnen komen van laadvrij.lrvdlinden.app. Daarom gebruikt
/// deze omgeving de schermen, de sessie en de store van Laadvrij, met `navigationApp` op `.routevrij`. Die tonen dan
/// alleen wat bij Routevrij hoort, geen codes van melders, en zeggen erbij dat een wijziging voor beide apps geldt.
struct RoutevrijRoot: View {
    @State private var store = LaadvrijStore.shared
    @State private var stats = StatsAuth.shared
    @State private var part: LaadvrijStore.Part = .stats

    var body: some View {
        VStack(spacing: 0) {
            Picker("Onderdeel", selection: $part) {
                Text("Statistieken").tag(LaadvrijStore.Part.stats)
                Text("Navigatie").tag(LaadvrijStore.Part.navigation)
                Text("Bronnen").tag(LaadvrijStore.Part.sources)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16).padding(.vertical, 8)
            .frame(maxWidth: 480)

            Group {
                if part == .stats {
                    StatsSection(env: .routevrij)
                } else if !store.isSignedIn {
                    LaadvrijLoginView(store: store)
                } else if part == .sources {
                    LaadvrijSourcesView(store: store)
                } else {
                    LaadvrijNavigationView(store: store)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .environment(\.navigationApp, .routevrij)
        .background(Theme.bg.ignoresSafeArea())
        .onAppear { takeRequest() }
        .onChange(of: store.requested) { _, _ in takeRequest() }
        .onChange(of: stats.requestedApp) { _, _ in takeRequest() }
    }

    /// Een link naar navigatie of bronnen, of een onderdeel van de statistieken.
    private func takeRequest() {
        if let r = store.requested, store.requestedApp == .routevrij {
            store.requested = nil
            part = r == .lookup ? .stats : r
        } else if stats.requestedApp == "routevrij" {
            part = .stats
        }
    }
}
