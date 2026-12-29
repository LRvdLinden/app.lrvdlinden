import SwiftUI

/// Een beheeromgeving met daarboven de omgevingskiezer van LRbeheer. De omgeving zelf is de volledige, originele
/// interface (eigen tabbalk/zijbalk, eigen inlog en instellingen); de balk bovenin laat altijd zien welke omgeving
/// actief is en wisselt direct naar een andere, zonder terug te gaan naar het overzicht (zoals profielen in Bingr).
struct EnvironmentHost: View {
    let env: BeheerEnvironment
    @Environment(AppModel.self) private var model

    var body: some View {
        // De balk staat bóven de omgeving, niet eroverheen (geen safeAreaInset): de navigatiebalk van de omgeving zelf
        // (met bv. het menu rechtsboven van Bingr, "Wijzig", de knoppen van Tunr, Pasr en A-Alerts) begint zo direct onder
        // de kiezer en blijft volledig zichtbaar en bruikbaar.
        VStack(spacing: 0) {
            EnvironmentBar(env: env)
            // ligt niet tegen de bovenrand van het scherm: de veilige ruimte bovenin is voor de omgeving 0, dus zijn
            // navigatiebalk staat direct onder de kiezer
            env.rootView
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

struct EnvironmentBar: View {
    let env: BeheerEnvironment
    @Environment(AppModel.self) private var model
    @State private var stats = StatsAuth.shared
    @State private var showStats = false

    var body: some View {
        HStack(spacing: 10) {
            Menu {
                Section("Wissel van omgeving") {
                    ForEach(BeheerEnvironment.allCases) { e in
                        Button { model.switchTo(e) } label: {
                            Label {
                                Text(verbatim: e.name)
                            } icon: {
                                Image(systemName: e == env ? "checkmark.circle.fill" : (e.isSignedIn ? "circle.fill" : "circle"))
                            }
                        }
                    }
                }
                Button { model.switchTo(nil) } label: { Label("Overzicht", systemImage: "square.grid.2x2") }
            } label: {
                HStack(spacing: 8) {
                    EnvironmentIcon(env: env, size: 26)
                    Text(verbatim: env.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                    Image(systemName: "chevron.down").font(.caption2.weight(.bold)).foregroundStyle(.secondary)
                }
                .padding(.leading, 4).padding(.trailing, 10).padding(.vertical, 4)
                .background(.thinMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(env.color.opacity(0.55), lineWidth: 1))
                .contentShape(Capsule())
            }
            .accessibilityLabel(Text("Actieve omgeving: \(env.name). Tik om te wisselen."))
            .sensoryFeedback(.selection, trigger: env)

            Spacer(minLength: 0)

            // Geen rij met alle omgevingsiconen meer: die werd te breed en duwde de hele omgeving buiten het scherm.
            // Wisselen gaat via de kiezer links (en op de Mac via het menu Omgeving met ⌘-toetsen).
            // Statistieken (stats.lrvdlinden.app): App Store, Android, reviews, TestFlight, updates en weekoverzicht.
            // Weekdot is zelf al dat scherm.
            if env.hasStats && env != .weekdot && env != .backuptools && env != .laadvrij {
                Button { showStats = true } label: {
                    Image(systemName: "chart.bar.xaxis").font(.body.weight(.medium)).frame(width: 34, height: 34)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Statistieken")
                .keyboardShortcut("s", modifiers: [.command, .option])
            }

            Button { model.switchTo(nil) } label: {
                Image(systemName: "square.grid.2x2").font(.body.weight(.medium)).frame(width: 34, height: 34)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Overzicht")

            Button { model.showSettings = true } label: {
                Image(systemName: "gearshape").font(.body.weight(.medium)).frame(width: 34, height: 34)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Instellingen van LRbeheer")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity)
        .background(.bar, ignoresSafeAreaEdges: .top)
        .overlay(alignment: .bottom) { Rectangle().fill(env.color.opacity(0.7)).frame(height: 1.5) }
        .sheet(isPresented: $showStats) {
            StatsSection(env: env, onClose: { showStats = false })
                .presentationSizing(.page)
        }
        .onAppear { presentRequestedStats() }
        .onChange(of: stats.requestedApp) { _, _ in presentRequestedStats() }
    }

    /// Een melding of link wil statistieken van een app van deze omgeving openen.
    private func presentRequestedStats() {
        guard env != .weekdot, env != .backuptools, env != .laadvrij, let r = stats.requestedApp, StatsApp.apps(for: env).contains(where: { $0.id == r }) else { return }
        showStats = true
    }
}
