import BingrKit
import P2000Kit
import PasrKit
import SwiftUI
import TunrKit

/// De beheeromgevingen, in de vaste volgorde van het overzicht (nieuwe omgevingen achteraan).
enum BeheerEnvironment: String, CaseIterable, Identifiable, Codable {
    case lrvdlinden, pixelforges, bingr, tunr, pasr, p2000, bekendr, noodpakket, pairr, heli112, weekdot, standr, backuptools, laadvrij, routevrij, hectometerpaal, weerzo

    var id: String { rawValue }

    var name: String {
        switch self {
        case .lrvdlinden: "LRvdLinden"
        case .pixelforges: "PixelForges"
        case .bingr: "Bingr"
        case .tunr: "Tunr"
        case .pasr: "Pasr"
        case .p2000: "A-Alerts"
        case .bekendr: "Bekendr"
        case .noodpakket: "Noodpakket"
        case .pairr: "Pairr"
        case .heli112: "112Heli"
        case .weekdot: "Weekdot"
        case .standr: "Standr"
        case .backuptools: "BackupTools"
        case .laadvrij: "Laadvrij"
        case .routevrij: "Routevrij"
        case .hectometerpaal: "Hectometerpaal"
        case .weerzo: "WeerZo"
        }
    }

    /// Korte omschrijving op de kaart in het overzicht.
    var subtitle: LocalizedStringKey {
        switch self {
        case .lrvdlinden: "Apps op lrvdlinden.app, store-check en logboek"
        case .pixelforges: "Website, pakketten, portfolio en reviews"
        case .bingr: "Gebruikers, support, push, nieuwsbrief en omzet"
        case .tunr: "Installaties, statistieken en downloads"
        case .pasr: "Accounts, insights en pushmeldingen"
        case .p2000: "Meldingen, waarschuwingen, push en statistieken"
        case .bekendr: "Downloads op iPhone, iPad, Mac en Android"
        case .noodpakket: "Downloads, Android-builds en berichten aan gebruikers"
        case .pairr: "Downloads, omzet en meldingen"
        case .heli112: "Status, toestellen, meldingen en push"
        case .weekdot: "Downloads, feedback, reviews en update-meldingen"
        case .standr: "Bezoekers, Android-downloads en App Store"
        case .backuptools: "Downloads, reviews en update-meldingen"
        case .laadvrij: "Downloads, bronnen, navigatie en laadpalen"
        case .routevrij: "Downloads, website, navigatie en bronnen"
        case .hectometerpaal: "Paalvinder-app, pushberichten en website"
        case .weerzo: "Weer-apps, alarmen, website en weerbronnen"
        }
    }

    var site: String {
        switch self {
        case .lrvdlinden: "lrvdlinden.app"
        case .pixelforges: "pixelforges.nl"
        case .bingr: "beheer.bingr.online"
        case .tunr: "beheer.tunr.online"
        case .pasr: "beheer.pasr.nl"
        case .p2000: "a-alerts.nl"
        case .bekendr: "bekendr.lrvdlinden.app"
        case .noodpakket: "noodpakket.lrvdlinden.app"
        case .pairr: "pairr.lrvdlinden.app"
        case .heli112: "112heli.lrvdlinden.app"
        case .weekdot: "beheer.weekdot.com"
        case .standr: "standr.lrvdlinden.app"
        case .backuptools: "backuptools.lrvdlinden.app"
        case .laadvrij: "laadvrij.lrvdlinden.app"
        case .routevrij: "routevrij.lrvdlinden.app"
        case .hectometerpaal: "hectometerpaal.lrvdlinden.app"
        case .weerzo: "weerzo.lrvdlinden.app"
        }
    }

    /// Accentkleur van de omgeving (uit de eigen huisstijl van elke app).
    var color: Color {
        switch self {
        case .lrvdlinden: Brand.accent
        case .pixelforges: Color(rgb: 0xD0FB65)
        case .bingr: Color(rgb: 0xE50914)
        case .tunr: Color(rgb: 0xFF5A1F)
        case .pasr: Color(rgb: 0x6A5CFF)
        case .p2000: Color(rgb: 0xDC2626)
        case .bekendr: Color(rgb: 0x2747E8)
        case .noodpakket: Color(light: 0x5A2E85, dark: 0xC9A6F0)
        case .pairr: Color(light: 0x0A8FD6, dark: 0x38C8FF)
        case .heli112: Color(light: 0x2747E8, dark: 0x4C6BFF)
        case .weekdot: Color(rgb: 0xE8352F)
        case .standr: Color(light: 0x3651E8, dark: 0x8A9DFF)
        case .backuptools: Color(light: 0x2747E8, dark: 0x8A9DFF)
        case .laadvrij, .routevrij: Color(light: 0x5B2CC9, dark: 0xB79CF7)
        case .hectometerpaal: Color(light: 0x00703C, dark: 0x4CC98A)
        case .weerzo: Color(light: 0x2E7CF6, dark: 0x5C9BFF)
        }
    }

    /// Icoon in de asset-catalogus (Env/<naam>): het app-icoon of logo van de omgeving.
    var iconAsset: String { "Env/\(rawValue)" }

    /// URL-schema's/hosts die bij deze omgeving horen (deeplinks en pushmeldingen).
    @MainActor func owns(_ url: URL) -> Bool {
        if url.scheme?.lowercased() == "lrbeheer" { return url.host?.lowercased() == rawValue }
        switch self {
        case .lrvdlinden: return url.host?.lowercased() == "lrvdlinden.app"
        case .pixelforges: return url.host?.lowercased() == "pixelforges.nl"
        case .bingr: return BingrEnvironment.owns(url)
        case .tunr: return TunrEnvironment.owns(url)
        case .pasr: return PasrEnvironment.owns(url)
        case .p2000: return P2000Environment.owns(url)
        case .bekendr: return url.host?.lowercased() == "bekendr.lrvdlinden.app"
        case .noodpakket: return url.host?.lowercased() == "noodpakket.lrvdlinden.app"
        case .pairr: return url.host?.lowercased() == "pairr.lrvdlinden.app"
        case .heli112: return url.host?.lowercased() == "112heli.lrvdlinden.app"
        case .weekdot: return ["beheer.weekdot.com", "weekdot.com"].contains(url.host?.lowercased() ?? "")
            || (url.host?.lowercased() == "stats.lrvdlinden.app" && (url.fragment ?? "").hasPrefix("weekdot"))
        case .standr: return url.host?.lowercased() == "standr.lrvdlinden.app"
        case .backuptools: return url.host?.lowercased() == "backuptools.lrvdlinden.app"
            || (url.host?.lowercased() == "stats.lrvdlinden.app" && (url.fragment ?? "").hasPrefix("backuptools"))
        case .laadvrij: return url.host?.lowercased() == "laadvrij.lrvdlinden.app"
            || (url.host?.lowercased() == "stats.lrvdlinden.app" && (url.fragment ?? "").hasPrefix("laadvrij"))
        case .routevrij: return url.host?.lowercased() == "routevrij.lrvdlinden.app"
            || (url.host?.lowercased() == "stats.lrvdlinden.app" && (url.fragment ?? "").hasPrefix("routevrij"))
        case .hectometerpaal: return url.host?.lowercased() == "hectometerpaal.lrvdlinden.app"
            || (url.host?.lowercased() == "stats.lrvdlinden.app" && (url.fragment ?? "").hasPrefix("hectometerpaal"))
        case .weerzo: return url.host?.lowercased() == "weerzo.lrvdlinden.app"
            || (url.host?.lowercased() == "stats.lrvdlinden.app" && (url.fragment ?? "").hasPrefix("weerzo"))
        }
    }

    @MainActor var isSignedIn: Bool {
        switch self {
        case .lrvdlinden: LRvdLindenStore.shared.account.isSignedIn
        case .pixelforges: PixelForgesStore.shared.account.isSignedIn
        case .bingr: BingrEnvironment.isSignedIn
        case .tunr: TunrEnvironment.isSignedIn
        case .pasr: PasrEnvironment.isSignedIn
        case .p2000: P2000Environment.isSignedIn
        case .bekendr: BekendrStore.shared.isSignedIn
        case .noodpakket: NoodpakketStore.shared.isSignedIn
        case .pairr: PairrStore.shared.isSignedIn
        case .heli112: Heli112Store.shared.isSignedIn
        case .weekdot: StatsAuth.shared.isSignedIn
        case .standr: StandrStore.shared.isSignedIn
        case .backuptools: StatsAuth.shared.isSignedIn
        // statistieken en eigen beheer: Eén inlog vult aan wat ontbreekt
        // Routevrij deelt de server van Laadvrij, dus ook die sessie
        case .laadvrij, .routevrij: StatsAuth.shared.isSignedIn && LaadvrijStore.shared.isSignedIn
        case .hectometerpaal: StatsAuth.shared.isSignedIn && HectometerpaalStore.shared.isSignedIn
        case .weerzo: StatsAuth.shared.isSignedIn && WeerzoStore.shared.isSignedIn
        }
    }

    /// Weergave die de oorspronkelijke app afdwong (Bingr, Tunr en Pasr waren altijd donker).
    @MainActor var forcedScheme: ColorScheme? {
        switch self {
        case .lrvdlinden, .pixelforges, .bekendr, .noodpakket, .pairr, .heli112, .weekdot, .standr, .backuptools, .laadvrij, .routevrij, .hectometerpaal, .weerzo: nil
        case .bingr: BingrEnvironment.colorScheme
        case .tunr: TunrEnvironment.colorScheme
        case .pasr: PasrEnvironment.colorScheme
        case .p2000: P2000Environment.colorScheme
        }
    }

    /// De volledige interface van de omgeving.
    @MainActor @ViewBuilder var rootView: some View {
        switch self {
        case .lrvdlinden: LRvdLindenRoot()
        case .pixelforges: PixelForgesRoot()
        case .bingr: BingrEnvironment.rootView()
        case .tunr: TunrEnvironment.rootView()
        case .pasr: PasrEnvironment.rootView()
        case .p2000: P2000Environment.rootView()
        case .bekendr: BekendrRoot()
        case .noodpakket: NoodpakketRoot()
        case .pairr: PairrRoot()
        case .heli112: Heli112Root()
        case .weekdot: WeekdotRoot()
        case .standr: StandrRoot()
        case .backuptools: BackupToolsRoot()
        case .laadvrij: LaadvrijRoot()
        case .routevrij: RoutevrijRoot()
        case .hectometerpaal: HectometerpaalRoot()
        case .weerzo: WeerzoRoot()
        }
    }

    /// Deeplink openen binnen de omgeving (nadat LRbeheer naar de omgeving is gewisseld).
    @MainActor func open(_ url: URL) {
        switch self {
        case .lrvdlinden:
            // lrbeheer://lrvdlinden/inbox (pushmelding van het contactformulier) of lrvdlinden.app/beheer?berichten
            if url.path.contains("inbox") || url.query?.contains("berichten") == true { LRInboxStore.shared.openRequested = true }
        case .standr:
            // lrbeheer://standr/accounts (pushmelding bij een nieuw Standr-account)
            if url.path.contains("accounts") || url.host == "accounts" { StandrStore.shared.openAccounts = true }
        case .pixelforges, .bekendr, .noodpakket, .pairr, .heli112: break
        case .weekdot, .backuptools: StatsAuth.shared.openLink(url)
        // laadvrij.lrvdlinden.app/beheer/#bronnen (pushmelding) of lrbeheer://laadvrij/bronnen
        case .laadvrij: LaadvrijStore.shared.openLink(url)
        // routevrij.lrvdlinden.app/beheer/#navigatie of lrbeheer://routevrij/bronnen
        case .routevrij: LaadvrijStore.shared.openLink(url, app: .routevrij)
        // hectometerpaal.lrvdlinden.app/beheer/#push of lrbeheer://hectometerpaal/push
        case .hectometerpaal: HectometerpaalStore.shared.openLink(url)
        // weerzo.lrvdlinden.app/beheer/#push of lrbeheer://weerzo/push
        case .weerzo: WeerzoStore.shared.openLink(url)
        case .bingr: BingrEnvironment.open(url)
        case .tunr: TunrEnvironment.open(url)
        case .pasr: PasrEnvironment.open(url)
        case .p2000: P2000Environment.open(url)
        }
    }
}

/// Logo of app-icoon van een omgeving (afgeronde tegel).
struct EnvironmentIcon: View {
    let env: BeheerEnvironment
    var size: CGFloat = 44

    var body: some View {
        Group {
            if env == .lrvdlinden {
                LRLogo(size: size)
            } else {
                Image(env.iconAsset)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size, height: size)
                    .clipShape(RoundedRectangle(cornerRadius: size * 0.2237, style: .continuous))
            }
        }
        .overlay(RoundedRectangle(cornerRadius: size * 0.2237, style: .continuous).strokeBorder(.primary.opacity(0.08), lineWidth: 0.5))
        .accessibilityHidden(true)
    }
}
