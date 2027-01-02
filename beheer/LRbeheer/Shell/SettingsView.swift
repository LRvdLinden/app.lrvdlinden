import SwiftUI

/// Instellingen van LRbeheer zelf. De instellingen van elke omgeving (inloggen, pushsoorten, vergrendeling, Overal
/// uitloggen, ...) staan ongewijzigd in die omgeving, onder hun eigen Instellingen.
struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @AppStorage("appearance") private var appearance: AppearanceSetting = .system
    @State private var showWhatsNew = false

    var body: some View {
        @Bindable var model = model
        Form {
            Section {
                if AppLock.canLock {
                    Toggle(isOn: $model.lockEnabled) {
                        Label(String(format: String(localized: "Vergrendelen met %@"), AppLock.biometryName), systemImage: AppLock.biometryIcon)
                    }
                }
                NavigationLink { NotificationSettingsView() } label: {
                    Label("Meldingen", systemImage: "bell.badge")
                }
                NavigationLink { SharedLoginForm() } label: {
                    Label("Eén inlog voor alle omgevingen", systemImage: "person.badge.key")
                }
            } header: { Text("LRbeheer") } footer: {
                Text("De vergrendeling geldt voor het overzicht, LRvdLinden en PixelForges. Bingr, Tunr, Pasr en P2000 houden hun eigen vergrendeling, in hun eigen Instellingen.")
            }

            Section("Omgevingen") {
                ForEach(BeheerEnvironment.allCases) { env in
                    Button {
                        dismiss()
                        model.switchTo(env)
                    } label: {
                        HStack(spacing: 12) {
                            EnvironmentIcon(env: env, size: 30)
                            Text(verbatim: env.name).foregroundStyle(.primary)
                            Spacer()
                            Text(env.isSignedIn ? "Ingelogd" : "Niet ingelogd").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }

            Section("Weergave") {
                Picker("Weergave", selection: $appearance) {
                    ForEach(AppearanceSetting.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                Text("Bingr, Tunr en Pasr blijven donker, zoals in de oorspronkelijke apps.")
                    .font(.footnote).foregroundStyle(.secondary)
            }

            Section {
                Link(destination: URL(string: "https://lrvdlinden.app/privacy.html")!) {
                    Label("Privacyverklaring", systemImage: "hand.raised")
                }
                Link(destination: URL(string: "https://lrvdlinden.app")!) {
                    Label("Support / contact", systemImage: "questionmark.circle")
                }
                Button { showWhatsNew = true } label: { Label("Wat is nieuw", systemImage: "sparkles") }
                Link(destination: URL(string: "https://lrvdlinden.app/donate")!) {
                    Label("Doneer", systemImage: "heart")
                }
            }

            Section {
                MoreAppsCard()
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            } header: { Text(MoreAppsText.current.section) }

            Section {
                AppInfoFooter()
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            }
        }
        .navigationTitle("Instellingen")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) { Button("Klaar") { dismiss() } }
        }
        .sheet(isPresented: $showWhatsNew) { WhatsNewView() }
    }
}

struct WhatsNewView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("Nieuw: WeerZo") {
                    Label("Nieuwe omgeving WeerZo met vier onderdelen: Statistieken van de weer-apps, Meldingen, Website en Bronnen. Zelfde inlog", systemImage: "cloud.sun.rain.fill")
                    Label("Meldingen: toestellen, alarmen per soort, een bericht sturen per platform en taal, en alle weeralarmen in één keer stilzetten", systemImage: "bell.badge")
                    Label("Bronnen: de staat van Open-Meteo, Weerlive, KNMI en de radar, en de KNMI-waarschuwingen van nu", systemImage: "antenna.radiowaves.left.and.right")
                }
                Section("Nieuw: Hectometerpaal") {
                    Label("Nieuwe omgeving Hectometerpaal met drie onderdelen: Statistieken van de app Paalvinder, Meldingen en Website. Zelfde inlog", systemImage: "signpost.right.fill")
                    Label("Meldingen: toestellen, gevolgde wegen, een bericht sturen naar iPhone, iPad en Android, en verkeersmeldingen in één keer stilzetten", systemImage: "bell.badge")
                    Label("Website: bezoek, meest bekeken wegen en palen, en de staat van de verkeersbronnen", systemImage: "globe")
                }
                Section("Nieuw: Routevrij") {
                    Label("Nieuwe omgeving Routevrij met drie onderdelen: Statistieken (App Store, Android, website, TestFlight, reviews en weekoverzicht), Navigatie en Bronnen. Zelfde inlog", systemImage: "location.north.fill")
                    Label("Navigatie: routes per dag van alleen Routevrij, meldingen op de kaart wissen en melders blokkeren. Melders krijgen alleen een volgnummer", systemImage: "map")
                    Label("Routevrij en Laadvrij delen één server: schakelaars, wissen en blokkeren gelden voor allebei. Dat staat er steeds bij", systemImage: "arrow.triangle.branch")
                    Label("Website: talen en soort toestel (iPhone, iPad, Android, computer), als anonieme dagtotalen", systemImage: "globe")
                }
                Section("Laadvrij: bronnen, navigatie en paal opzoeken") {
                    Label("Laadvrij heeft bovenin vier onderdelen: Statistieken, Bronnen, Navigatie en Paal. Je logt één keer in; is de ene server niet bereikbaar, dan werkt de andere gewoon door", systemImage: "square.split.2x1")
                    Label("Bronnen: per databron of hij goed, traag of stuk is, de daglimieten, en schakelaars om functies zoals flitspalen, live verkeer en parkeren meteen voor iedereen uit of aan te zetten", systemImage: "switch.2")
                    Label("Pushmelding bij een storing en als het weer werkt, aan of uit bij Bronnen. Een tik op de melding opent Bronnen", systemImage: "bell.badge")
                    Label("Navigatie: grafieken per dag, mislukte verzoeken, de meldingen van gebruikers op de kaart, meldingen wissen en melders 30 dagen blokkeren of deblokkeren", systemImage: "map")
                    Label("Paal: zoek op straat, paalnummer of EVSE-id en zie status, aansluitingen met prijs, aantal volgers, storingen en drukte per uur. Ook in het web-beheer", systemImage: "magnifyingglass")
                }
                Section("Nieuw: Laadvrij") {
                    Label("Nieuwe omgeving Laadvrij: statistieken via stats.lrvdlinden.app, net als Weekdot en BackupTools: App Store, Android (APK van laadvrij.lrvdlinden.app), website, update-meldingen, TestFlight, reviews en weekoverzicht", systemImage: "ev.charger")
                    Label("Hoeveel laadpalen gevolgd worden en welke laadpaalmeldingen verstuurd zijn, staat in het web-beheer: laadvrij.lrvdlinden.app/beheer", systemImage: "safari")
                }
                Section("A-Alerts: geplande pushberichten") {
                    Label("Bij A-Alerts › Push een nieuw blok Gepland: een pushbericht voor iedereen (Apple en Android) inplannen op een vast moment, eenmalig of elk jaar, met een Engelse tekst voor toestellen in een andere taal. {jaar} wordt het jaar van verzending", systemImage: "calendar.badge.clock")
                    Label("De nieuwjaarswens van Team A-Alerts staat er standaard in (elk jaar 1 januari 00:00) en is te wijzigen of te verwijderen. Ook in P2000Beheer en het web-beheer", systemImage: "party.popper")
                }
                Section("Verbeterd") {
                    Label("Statistieken: de app-kiezer toont het icoon weer klein naast de naam in plaats van groot over het scherm", systemImage: "square.grid.2x2")
                }
                Section("Nieuw: BackupTools") {
                    Label("Nieuwe omgeving BackupTools: dezelfde statistieken als Weekdot via stats.lrvdlinden.app: App Store, Android (APK van backuptools.lrvdlinden.app, minimumversie en notities), website, update-meldingen, TestFlight-feedback, reviews, TestFlight en weekoverzicht", systemImage: "externaldrive.badge.timemachine")
                    Label("Update-meldingen naar iPhone/iPad en Mac en het overzicht van de BackupTools-apps staan ook op het web: backuptools.lrvdlinden.app/beheer", systemImage: "safari")
                }
                Section("A-Alerts: databronnen") {
                    Label("Nieuw tab Databronnen bij A-Alerts: alle officiële bronnen van de statistieken en actuele informatie (politie, brandweer, ambulance, helikopters, hulpdienstlocaties en veiligheidsregio's) met status, laatste, geslaagde en volgende synchronisatie, duur, records, gegevensperioden, licentie en bronvermelding", systemImage: "cylinder.split.1x2")
                    Label("Per bron: nu synchroniseren, aan of uit, interval, historische import, verbinding testen, API-response en foutlogs bekijken, functies en onderdelen in de app aan of uit, verbergen in de apps en notificaties", systemImage: "slider.horizontal.3")
                    Label("CSV- en Excel-bestanden importeren met validatie vooraf (fouten, waarschuwingen en voorbeeld) en een importgeschiedenis. 'Wacht op publicatie' telt niet als storing. Ook in het web-beheer", systemImage: "tablecells.badge.ellipsis")
                }
                Section("A-Alerts: alle toestellen") {
                    Label("Nieuw tab Alle toestellen bij A-Alerts, naast Toestel zoeken: elk toestel-ID met platform, OS-versie, model, appversie en build, push en laatst gezien; zoeken op code, model of platform, filter Alleen landelijk en meer laden", systemImage: "ipad.and.iphone")
                    Label("Per toestel de schakelaar Heel Nederland: dat toestel krijgt alle P2000-meldingen van Nederland en kiest in de app het gebied. Code kopiëren met één tik. Ook in P2000Beheer en het web-beheer", systemImage: "map")
                }
                Section("Weekdot: directe Homey-wekker") {
                    Label("Zet een Homey-Flow een afspraak klaar, dan vraagt de Weekdot-app op Homey meteen een stille push naar de iPhone in plaats van te wachten op het uur. Het aantal van vandaag staat bij de Homey-wekker.", systemImage: "bolt.horizontal.circle")
                }
                Section("Berichten: nieuw bericht") {
                    Label("In Berichten van LRvdLinden start je nu zelf een gesprek: Nieuw bericht (⌘N) stuurt een mail vanaf het postvak naar elk adres; antwoorden komen in hetzelfde gesprek. Ook in het web-beheer.", systemImage: "square.and.pencil")
                }
                Section("Statistieken voor al je apps") {
                    Label("Nieuwe knop Statistieken (grafiek-icoon) in de balk bovenin van Bingr, Tunr, Pasr, A-Alerts, Bekendr, Noodpakket, Pairr, 112Heli en Standr, met hetzelfde als Weekdot: App Store-downloads per platform, versie en land, updates en live versie", systemImage: "chart.bar.xaxis")
                    Label("Reviews met sterren per land en antwoorden of verwijderen, TestFlight-feedback en crashlogs, TestFlight-builds, testers en groepen", systemImage: "star.bubble")
                    Label("Android-cijfers en -versie voor apps met een Android-versie (Bekendr, Noodpakket, Standr, Weekdot), update-meldingen en een weekoverzicht met CSV-export", systemImage: "arrow.down.app")
                    Label("Bij LRvdLinden alle apps samen, met een app-kiezer; bij Pasr ook Pasr Zakelijk", systemImage: "square.grid.2x2")
                    Label("Eén inlog en één set meldingen voor alle apps: per soort en per app aan of uit (Meer → Meldingen). Een tik op een melding opent de statistieken van die app", systemImage: "bell.badge")
                    Label("Weekdot gebruikt nu dezelfde server. Ook op het web: stats.lrvdlinden.app", systemImage: "safari")
                }
                Section("Standr: accounts") {
                    Label("Nieuw tab Accounts bij Standr: totalen, zoeken op e-mail of naam, filters (onbevestigd, geblokkeerd, actief 30 dagen) en per account e-mail, voornaam, aangemaakt, bevestigd en laatst ingelogd", systemImage: "person.2")
                    Label("Per account: wachtwoord-reset sturen, blokkeren of deblokkeren en verwijderen (typ het e-mailadres ter bevestiging). Ook op het web", systemImage: "person.crop.circle.badge.xmark")
                    Label("Pushmelding Nieuw Standr-account, aan of uit in Instellingen → Meldingen", systemImage: "bell.badge")
                }
                Section("Standr: tarieven") {
                    Label("Nieuw tab Tarieven bij Standr: de tarieven die de apps ophalen, per voorziening en jaar bekijken en aanpassen, leverancier toevoegen, jaar kopiëren en aan of uit zetten. Ook op het web", systemImage: "eurosign.circle")
                }
                Section("Standr: meldingen") {
                    Label("Nieuw tab Meldingen bij Standr: hoeveel iPhones en iPads meldingen aan hebben, actieve Android-installaties (30 dagen) en de versies in gebruik", systemImage: "bell.badge")
                    Label("Automatische update-melding aan gebruikers zodra een nieuwe versie in de App Store staat (Ready for Distribution) of er een nieuwe APK is, aan/uit per platform, met testmelding", systemImage: "arrow.down.app")
                    Label("Handmatig een bericht sturen aan alle apparaten, iPhone en iPad of Android, met geschiedenis en intrekken. Ook op het web: standr.lrvdlinden.app/beheer", systemImage: "paperplane")
                }
                Section("Standr") {
                    Label("Nieuwe omgeving Standr, met dezelfde beheer-inlog", systemImage: "app.badge")
                    Label("Bezoekers van standr.lrvdlinden.app (vandaag, 7 en 30 dagen), paginaweergaven, APK-downloads en klikken op de App Store-knop, met grafiek per dag (Week, Maand, Kwartaal, Jaar)", systemImage: "chart.bar.xaxis")
                    Label("Populairste pagina's, verwijzende sites en soort apparaat; de site telt anoniem en zonder cookies", systemImage: "list.number")
                    Label("Android: de versie van de APK op de site, en downloads uit App Store Connect zodra Standr in de App Store staat", systemImage: "arrow.down.circle")
                    Label("Ook op het web: standr.lrvdlinden.app/beheer", systemImage: "safari")
                }
                Section("Tunr: advertenties") {
                    Label("Nieuw onderdeel Advertenties bij Tunr: banners in de Tunr-apps op drie plekken met een vast formaat (Ontdek 1200 × 300, Speler 1200 × 200, Bibliotheek 1200 × 300). Upload een PNG, JPEG, GIF (ook bewegend) of WebP (uit Foto's of als bestand) of plak een afbeeldings-URL, plus een link; met voorbeeld en controle van het formaat", systemImage: "rectangle.badge.plus")
                    Label("Per advertentie een looptijd (vanaf, tot en met) en aan/uit. Uploaden tot 10 MB", systemImage: "calendar")
                    Label("Statistieken: kliks en hoe vaak een advertentie getoond is (vandaag, 7 dagen, 30 dagen, totaal) met klikratio, en een grafiek per dag (Week, Maand, Kwartaal, Jaar), per advertentie en voor alle samen. Ook op het web: beheer.tunr.online, tab Advertenties", systemImage: "chart.bar.xaxis")
                }
                Section("Tunr: Wear OS") {
                    Label("Bij Downloads van Tunr twee nieuwe onderdelen: Wear OS (APK van de smartwatch-app) en Wear OS (Google Play) (Android App Bundle voor de Play Console), met dezelfde knoppen als Android (kortgeldige downloadlink, oudere builds)", systemImage: "watch.analog")
                    Label("Statistieken: Wear OS telt mee als platform en als type apparaat, met een eigen horloge-icoon. Ook op het web: beheer.tunr.online", systemImage: "chart.bar")
                }
                Section("Bingr: BingrTV met afbeeldingen") {
                    Label("BingrTV is opnieuw ingedeeld: per serie een kaart met poster (2:3) en cover (16:9), de afleveringen (op seizoen en aflevering) ingesprongen eronder en daarna een blok Losse video's. Ook op het web: beheer.bingr.online, tab BingrTV", systemImage: "photo.on.rectangle")
                }
                Section("Bingr: BingrTV") {
                    Label("Nieuw in BingrTV: series met afleveringen. Maak een serie (titel, beschrijving, cover 16:9, optionele poster 2:3) en plaats video's eronder als aflevering (seizoen en aflevering; leeg = volgende vrije nummer)", systemImage: "rectangle.stack")
                    Label("Per video kies je Waar tonen: Live TV, Series of Beide. Bestaande video's zijn te bewerken en naar een serie te verplaatsen of weer los te maken; de lijst toont serie · S1 E2 en een label. Ook op het web: beheer.bingr.online, tab BingrTV", systemImage: "arrow.left.arrow.right")
                    Label("Nieuw onderdeel BingrTV (Apps en server): eigen video's van Bingr opvoeren (titel, mp4-URL, cover-URL, optioneel een 1080p-URL en een poster-URL (2:3, voor Series), beschrijving, zichtbaar en volgorde), met een knop Controleer links, bewerken, verbergen en verwijderen. De video's verschijnen in de apps bij Live TV en Series", systemImage: "play.tv")
                    Label("Daaronder de bekijkcijfers: kijktijd en sessies per dag, per scherm (Live TV of Series), per platform, per apparaat en per video, voor 7, 30, 90 of 365 dagen of alles. Anoniem, zonder account of IP. Ook op het web: beheer.bingr.online, tab BingrTV", systemImage: "chart.bar")
                }
                Section("Weekdot: feedback, reviews en meer") {
                    Label("Weekdot-updates: de Homey-wekker laat zien hoeveel Apple-apparaten met Homey elk uur een stille push krijgen, zodat gewijzigde afspraken sneller op Homey staan", systemImage: "house")
                    Label("Nieuwe onderdelen bij Weekdot: TestFlight-feedback en crashes (met screenshots en crashlog, af te vinken), reviews met sterren per land en antwoorden vanuit de app, TestFlight (builds met verloopdatum, testers en groepen) en een weekoverzicht met CSV-export", systemImage: "star.bubble")
                    Label("Overzicht: hoeveel actieve apparaten al op de nieuwste versie zitten (iPhone/iPad, Mac en Android), actieve Apple-apparaten per versie, aflevering van update-meldingen en opgeruimde tokens, en paginaweergaven van weekdot.com zonder cookies", systemImage: "chart.bar")
                    Label("Android: minimumversie met dringende melding en eigen notities per build. Meldingen voor jou (Meer → Meldingen) bij nieuwe feedback, reviews, een versie die live gaat, een nieuwe APK, fouten en het weekoverzicht, per soort aan of uit. Ook op het web: beheer.weekdot.com", systemImage: "bell.badge")
                }
                Section("Nieuw: Weekdot") {
                    Label("Nieuwe omgeving Weekdot (beheer.weekdot.com): downloads per platform (iPhone, iPad, Mac, Apple Watch uit App Store Connect en Android-downloadkliks op weekdot.com), per versie, per land en per dag, en actieve Android-installaties per versie", systemImage: "calendar")
                    Label("Huidige Android-versie instellen (melding met downloadlink in de Android-app) en update-meldingen voor iPhone/iPad en Mac apart zodra een nieuwe versie live is in de App Store, met schakelaar, handmatig versturen, testmelding en het antwoord van Apple. Ook op het web: beheer.weekdot.com", systemImage: "bell.badge")
                }
                Section("Pasr: categorie Legitimatie en zorg") {
                    Label("Nieuwe categorie Legitimatie en zorg bij Winkels, voor passen zoals de Veteranenpas en de Autipas. Te kiezen bij het aanmaken en bewerken van een winkel. Ook op het web: beheer.pasr.nl", systemImage: "person.text.rectangle")
                }
                Section("Bingr: BingrTrack bij Downloads") {
                    Label("Nieuw platform BingrTrack (Android) bij Downloads van Bingr: de nieuwste APK van BingrTrack met dezelfde knoppen als Android (kortgeldige downloadlink, notities, oudere builds) en een openbare testlink zonder inloggen om te kopiëren of te delen", systemImage: "tv")
                    Label("De APK staat los van de Bingr-apps en gaat niet mee in de automatische releasemelding. Ook op het web: beheer.bingr.online, tab Downloads", systemImage: "safari")
                }
                Section("Bingr: automatische releasemelding") {
                    Label("Nieuwe kaart Automatische releasemelding bij Downloads: zodra een nieuwe versie klaar staat, gaat er vanzelf een pushmelding naar gebruikers met een oudere build, met een link naar de App Store of de APK. Apple pas als iOS én tvOS allebei Ready for Distribution zijn voor dezelfde versie en hetzelfde buildnummer; Android zodra er een nieuwere APK bij Downloads staat", systemImage: "bell.badge")
                    Label("De kaart toont de status per platform (iOS, tvOS, Android), wanneer en welke build voor het laatst is gemeld, en heeft een schakelaar om de automatische melding uit of aan te zetten. Tussen 22:00 en 08:00 wacht de melding tot de ochtend. Ook op het web: beheer.bingr.online, tab Downloads", systemImage: "switch.2")
                }
                Section("Bingr: App Store") {
                    Label("Nieuw onderdeel App Store (Apps en server): alleen lezen uit App Store Connect. Versies en reviewstatus per platform (iPhone en iPad, Apple TV, Mac), de nieuwste builds, TestFlight (testers, crashes en feedback), klantreviews met gemiddelde en verdeling, en de producten (abonnementen en Lifetime) met hun status", systemImage: "star.bubble")
                    Label("Een onderdeel dat Apple niet geeft (bijvoorbeeld door een ontbrekend recht van de sleutel) laat de rest gewoon staan. Ook op het web: beheer.bingr.online, tab App Store", systemImage: "safari")
                }
                Section("Bingr: bedragen in euro") {
                    Label("Aankopen per account (Omzet en het account zelf): bedragen in een andere valuta, zoals Apple-aankopen buiten de eurozone, worden omgerekend naar euro met de vaste koersen van Omzet Apple, met het origineel erbij. Zonder koers staat het bedrag in de eigen valuta, nooit als euro", systemImage: "eurosign.circle")
                }
                Section("Bingr: aankopen en abonnement kloppen weer") {
                    Label("Omzet, Aankopen in deze periode: een Lifetime-aankoop via Apple stond ten onrechte als Website (Stripe) en als echte betaling. Nu staat hij bij Apple, en een Apple-sandboxaankoop (TestFlight, geen echte betaling) alleen in de modus Test", systemImage: "checkmark.seal")
                    Label("Account, abonnement: Lifetime heet nu Lifetime (gekocht) of Lifetime (Apple-sandbox, niet betaald) in plaats van altijd gratis gegeven", systemImage: "crown")
                }
                Section("Bingr: aankopen per account") {
                    Label("Omzet: nieuw blok Aankopen in deze periode met per aankoop het account (gemaskeerd e-mailadres), de soort (maand-, halfjaar-, jaarabonnement of Lifetime), de aanbieder (Stripe of Apple), de status en het bedrag; tik op een rij om het account te openen. Volgt de gekozen periode en modus. Ook op het web: beheer.bingr.online, tab Omzet", systemImage: "person.crop.rectangle.stack")
                }
                Section("Bingr: nieuwe indeling") {
                    Label("Overzicht los bovenaan, daarna de groepen Klanten (Gebruikers, Zonder plan met teller, Support), Abonnementen en geld (Abonnementen, Omzet, Betalingen), Berichten (Pushmeldingen, Nieuwsbrief, Verzonden) en Apps en server (Status, Crashes, Server, App-update, Downloads), onderaan Instellingen en Uitloggen", systemImage: "square.grid.2x2")
                    Label("Insights zit nu in Overzicht (keuze Dashboard of Insights); Premium en Lifetime-only zitten samen in Abonnementen; Zonder plan en App-update zijn eigen onderdelen en Betalingen staat niet meer onderaan Omzet", systemImage: "crown")
                    Label("iPhone: vijf tabs (Overzicht, Gebruikers, Support, Status, Meer) met de gegroepeerde lijst onder Meer; iPad en Mac: zijbalk met kopjes. Oude koppelingen (bingrbeheer://insights, premium, lifetime) openen de nieuwe plek", systemImage: "sidebar.left")
                }
                Section("Bingr: App-update") {
                    Label("Nieuw onderdeel App-update (Instellingen van Bingr): verplichte update per groep Apple en Android met een schakelaar, een minimum build (knop Nieuwste) en een optionele link; aanzetten vraagt een bevestiging", systemImage: "arrow.down.app")
                    Label("Pushmelding naar oude builds met een link naar de App Store of de APK, voor apps zonder de popup. Ook op het web: beheer.bingr.online, tab App-update", systemImage: "bell.badge")
                }
                Section("Bingr: Zonder plan") {
                    Label("Nieuw onderdeel Zonder plan (Instellingen van Bingr): aantallen per stap (wacht op mail 1, mail 1 en 2 verstuurd, verwijderklaar, verwijderd) en de recente verzendingen, alleen stage en tijd", systemImage: "clock.badge.exclamationmark")
                    Label("Schakelaar Verwijderen na 48 uur: standaard uit (dry-run), met bevestiging bij aanzetten omdat het onomkeerbaar is; elke wijziging komt in het logboek. Ook op het web: beheer.bingr.online, tab Zonder plan", systemImage: "switch.2")
                }
                Section("Bingr: Geen plan en Gratis apart") {
                    Label("Gebruikers: een account dat een plan nodig heeft maar niets heeft (geen proef, Lifetime of abonnement) staat nu als Geen plan (oranje, betaalmuur); Gratis is alleen nog een oud account met gratis toegang, met de einddatum erbij", systemImage: "exclamationmark.circle")
                    Label("Filter en tegels Geen plan en Gratis apart; het oude filter Gratis heet nu Zonder Lifetime. Ook op het web: beheer.bingr.online", systemImage: "safari")
                }
                Section("Pasr: namens een ondernemer werken") {
                    Label("Ondernemers › zaak › Open als ondernemer: opent het Pasr Zakelijk-dashboard van de zaak namens de eigenaar (eenmalige sleutel, geen wachtwoord), in een eigen tabblad met een balk Je werkt namens; stoppen wist de sessie en het staat in het logboek van de zaak. Ook op het web: beheer.pasr.nl", systemImage: "person.badge.key")
                }
                Section("Pasr: nieuwe indeling van het beheer") {
                    Label("Vandaag, Gebruikers, Ondernemers, Winkelcatalogus, Postvak Support, Pushberichten, Postvak Ondernemers, Inzichten en Instellingen; op de iPhone vijf tabs (Vandaag, Mensen, Berichten, Cijfers, Meer), op iPad en Mac een zijbalk met kopjes", systemImage: "square.grid.2x2")
                    Label("Vandaag begint met Aandacht nodig: ondernemers die op goedkeuring wachten en ongelezen mail per postvak; de verdelingen (bots, landen, delen, platformen) staan nu onder Inzichten", systemImage: "exclamationmark.circle")
                    Label("Twee aparte postvakken: Support (support@pasr.nl, gebruikers, Team Pasr) en Ondernemers (zakelijk@pasr.nl, Pasr Zakelijk), elk met eigen Inbox, Verzonden, Nieuwe mail en Nieuwsbrief en een eigen teller; de merkkeuze is vervallen, het postvak bepaalt het merk", systemImage: "tray.2")
                    Label("Ook op het web: beheer.pasr.nl met dezelfde zijbalk en indeling", systemImage: "safari")
                }
                Section("Pasr: handtekening onder elke mail") {
                    Label("Mail › Nieuwe mail, Antwoord en Nieuwsbrief: schakelaar Handtekening Team Pasr (of Team Pasr Zakelijk) toevoegen, standaard aan; de naam volgt het gekozen merk", systemImage: "signature")
                    Label("De handtekening staat als afbeelding onder de tekst en boven de afmeldregel, en als regel \"Team Pasr\" met de site in de platte tekst; het voorbeeld, de testmail en de bevestiging tonen hem ook", systemImage: "photo")
                    Label("Ook op het web: beheer.pasr.nl, tab Mail (Nieuwe mail, Antwoord en Nieuwsbrief)", systemImage: "safari")
                }
                Section("Bingr: abonnement per account") {
                    Label("Gebruikers: bij elk account staat precies wat het heeft: Gratis, Oude Lifetime, Lifetime (gekocht), Gratis Lifetime gegeven, Maand, Halfjaar of Jaar, met proefperiode, test, einddatum en Stripe of Apple erbij", systemImage: "creditcard")
                    Label("Gebruikers: filter Abonnement op die soorten (ook alle Premium-abonnementen samen) met aantallen", systemImage: "line.3.horizontal.decrease.circle")
                }
                Section("Pasr: ondernemer verwijderen") {
                    Label("Ondernemers › Details › Gevaarlijke zone › Verwijderen…: een zaak en alles eraan definitief weghalen (stempelkaarten en leden, medewerkers, events en tickets, klantenkaarten, bonnen en codes, gezamenlijke acties, log), naast Blokkeren", systemImage: "trash")
                    Label("Eerst zie je met aantallen wat er verdwijnt; daarna een vinkje en de naam van de zaak overtypen. De server controleert de naam nog eens", systemImage: "checkmark.shield")
                    Label("Mails in Pasr Zakelijk: de eigenaar hoort dat de zaak is verwijderd (schakelaar Stuur de eigenaar een mail, standaard aan); de eigenaren van deelnemende en uitgenodigde zaken krijgen \"De gezamenlijke actie is geannuleerd\"; een organisator hoort dat een deelnemer is weggevallen. Mislukte mails zie je meteen in het venster", systemImage: "envelope")
                    Label("Klanten zien de stempelkaart van de zaak verdwijnen bij het volgende verversen in Pasr; eigen kaarten van klanten blijven. Ook op het web: beheer.pasr.nl", systemImage: "safari")
                }
                Section("Bingr: sandbox-aankopen en betaaltrechter") {
                    Label("Gebruikers: filter Sandbox en een label Sandbox bij accounts met toegang via een Apple-testaankoop (niet betaald); intrekken bij Abonnement van het account", systemImage: "testtube.2")
                    Label("Omzet › Betalingen controleren: tegel met het aantal accounts met Lifetime via sandbox (tik opent die accounts), actief in 7 dagen en tijdelijke toegang", systemImage: "checkmark.shield")
                    Label("Betaaltrechter per dag voor Apple, Android en web: betaalscherm getoond, koop gestart, gelukt, mislukt en geannuleerd, met de meest voorkomende fouten", systemImage: "chart.bar.doc.horizontal")
                }
                Section("Pasr: Mail verzonden, 20 MB en melding") {
                    Label("Mail › Verzonden: naast Inbox de lijst met verzonden mails (aan, aantal in cc en bcc, bijlagen) en het verzonden bericht met Aan en CC; van BCC zie je alleen het aantal", systemImage: "paperplane")
                    Label("Bijlagen mogen samen 20 MB zijn (was 10 MB)", systemImage: "paperclip")
                    Label("Instellingen › Pushmeldingen: schakelaar Nieuwe mail voor een nieuw ticket of een antwoord van een klant; een tik opent Mail", systemImage: "bell.badge")
                    Label("In de Inbox zie je welke mails al zijn beantwoord", systemImage: "arrowshape.turn.up.left")
                }
                Section("Pasr: Mail") {
                    Label("Nieuw tabblad Mail › Inbox: mails als tickets met filter, zoeken, ongelezen-stip, gesprek met antwoord, interne notitie, status en prioriteit; bijlagen openen en delen; Nu ophalen en de status van de inbox", systemImage: "envelope")
                    Label("Mail › Nieuwe mail: Aan, CC en BCC altijd zichtbaar, elk met meerdere geplakte adressen, teller en markering van ongeldige adressen; merk Pasr of Pasr Zakelijk, onderwerp, Markdown met werkbalk, bijlagen (samen 20 MB), live voorbeeld en testmail", systemImage: "square.and.pencil")
                    Label("Mail › Nieuwsbrief naar Gebruikers of Ondernemers (met aantal), merk, voorbeeld, testmail, versturen met bevestiging en het overzicht van eerdere nieuwsbrieven met voortgang en annuleren", systemImage: "newspaper")
                    Label("Ook op het web: beheer.pasr.nl, tab Mail", systemImage: "safari")
                }
                Section("Pasr: tickets en klantenkaarten") {
                    Label("Ondernemers › Details › Tickets en klantenkaarten: per zaak de gratis events met aangemeld, binnen, wachtlijst en afgemeld", systemImage: "ticket")
                    Label("De klantenkaarten met barcode van de zaak: soort barcode, aantal leden, bezoeken in 30 dagen en de doelen", systemImage: "creditcard")
                    Label("Een event afgelasten (iedereen krijgt een mail en een pushmelding) of een klantenkaart archiveren", systemImage: "xmark.circle")
                    Label("Ook op het web: beheer.pasr.nl, Ondernemers › Details", systemImage: "safari")
                }
                Section("Pasr: Voeg toe aan Pasr") {
                    Label("Ondernemers › stempelkaart en Winkels › winkel: de link pasr.nl/add/… en een voorbeeld van de knop Voeg toe aan Pasr (zwart, wit, nachtblauw), met Kopieer link en Open", systemImage: "plus.rectangle.on.rectangle")
                    Label("Met Pasr opent de link Toevoegen aan Pasr? in de app, anders pasr.nl met de downloadknoppen", systemImage: "link")
                    Label("Ook op het web: beheer.pasr.nl, bij de stempelkaart en in de winkel-editor", systemImage: "safari")
                }
                Section("Pasr: gezamenlijke acties op uitnodiging") {
                    Label("Ondernemers › Details › Acties: bij een gezamenlijke actie Uitnodigingen en deelnemers, met de status (wacht op deelnemers of actief), het minimum en of de actie open is voor de eigen plaats", systemImage: "person.2")
                    Label("Per uitgenodigde zaak de status: uitgenodigd, doet mee, geweigerd of ingetrokken; ook uitnodigingen per e-mail of link", systemImage: "envelope.badge")
                    Label("Een openstaande uitnodiging intrekken of een deelnemer verwijderen; de zaak krijgt een mail en een pushmelding in Pasr Zakelijk", systemImage: "person.crop.circle.badge.minus")
                    Label("Ook op het web: beheer.pasr.nl, Ondernemers › Details", systemImage: "safari")
                }
                Section("Bingr: Betalingen controleren") {
                    Label("Omzet › Betalingen controleren: controleert of er betalingen zijn misgelopen, Apple (verkocht tegenover gekoppelde abonnementen en Lifetime per dag, notificaties, nog niet gekoppeld) en Stripe (betaald in Stripe tegenover wat wij hebben vastgelegd)", systemImage: "checkmark.shield")
                    Label("Uitslag Alles in orde of Aandacht nodig, met de lijst van problemen en de misgelopen betalingen (soort, kort kenmerk, bedrag en tijd)", systemImage: "list.bullet.clipboard")
                    Label("Alleen aantallen en korte kenmerken, nooit e-mailadressen of account-id's", systemImage: "lock")
                    Label("Ook op het web: beheer.bingr.online, tab Omzet", systemImage: "safari")
                }
                Section("Bingr: Verzonden mails") {
                    Label("Nieuw onderdeel Verzonden: welke mails de server heeft verstuurd, met ontvanger, onderwerp, bron, tijd en of de mailserver de mail aannam", systemImage: "paperplane")
                    Label("Filter op resultaat en bron, zoeken op ontvanger of onderwerp en de totalen van 7 dagen", systemImage: "line.3.horizontal.decrease.circle")
                    Label("Alleen ontvanger en onderwerp, nooit de inhoud; nieuwsbrief en mailings staan er niet in", systemImage: "lock")
                    Label("Ook op het web: beheer.bingr.online, tab Verzonden", systemImage: "safari")
                }
                Section("Pasr: tickets als echte eventtickets") {
                    Label("Winkels › ticket: nieuw blok Evenement met titel, merk, soort ticket, toelichting, datum(s), toegangstijden, locatie, plaats, adres, infopagina en tekst-/labelkleur, zoals op beheer.pasr.nl", systemImage: "ticket")
                    Label("Pasr toont tickets daarmee als Apple Wallet-eventticket, en tickets van hetzelfde evenement en dezelfde dag als één groep om door te vegen", systemImage: "rectangle.stack")
                }
                Section("Pasr: acties per zaak en de nieuwe stempel") {
                    Label("Ondernemers › Details: nieuw blok Acties met kortingsbonnen, actiecodes, gezamenlijke acties en vestigingen van de zaak, met aantallen (geen klantgegevens)", systemImage: "tag")
                    Label("Uitzetten vanuit het beheer: kortingsbon uitzetten, actiecode pauzeren, gezamenlijke actie annuleren; de historie blijft bewaard", systemImage: "hand.raised")
                    Label("Stempelkaart-voorbeeld met de officiële Pasr-stempel in de merkkleur van de kaart, zoals in de apps en op pasr.nl", systemImage: "seal")
                }
                Section("Pasr: bericht aan iedereen, met link") {
                    Label("Bericht sturen: nieuwe doelgroep Iedereen met meldingen aan (Pasr, Pasr Zakelijk of beide), ook zonder opt-in voor nieuws; alleen voor belangrijke berichten, geen reclame", systemImage: "megaphone")
                    Label("Kies Alles, Apple of Android, voor elke doelgroep", systemImage: "iphone.gen3")
                    Label("Link (optioneel, alleen https): een tik op de melding opent de link; voorbeeld met de link eronder en de link in de geschiedenis", systemImage: "link")
                    Label("Ook op het web: beheer.pasr.nl, Berichten", systemImage: "safari")
                }
                Section("Pasr: pushmeldingen op Android") {
                    Label("Bericht sturen telt de ontvangers per platform: iOS en Android apart, ook na het versturen", systemImage: "megaphone")
                    Label("Inzichten: Push aan per platform (iOS, Android en Pasr Zakelijk) en of Android-push is ingericht", systemImage: "bell.badge")
                }
                Section("Pasr: iOS en Android") {
                    Label("Overzicht van Pasr: kaart iOS en Android met actieve toestellen per dag per platform (Pasr of Pasr Zakelijk), nieuwe installaties en de versies die in gebruik zijn", systemImage: "iphone.and.arrow.forward")
                    Label("Google Wallet-passen naast Apple Wallet-passen, per dag en totaal", systemImage: "wallet.pass")
                    Label("Accounts per platform: aangemaakt op iOS, Android of het web", systemImage: "person.2")
                    Label("Ook op het web: beheer.pasr.nl, Overzicht en Insights", systemImage: "safari")
                }
                Section("Pasr: ondernemers en stempelkaarten aanmaken") {
                    Label("Ondernemers › Nieuwe ondernemer: zaak meteen goedgekeurd; met een Pasr-account wordt dat eigenaar, anders een eigenaarslink (mailen, kopiëren of opnieuw versturen); zonder e-mail beheer jij de zaak", systemImage: "storefront")
                    Label("Per zaak Bewerken en Nieuwe stempelkaart: live voorbeeld zoals op pasr.nl/zakelijk, Huisstijl ophalen van de website, QR-code, link en flyer, publiceren of offline halen", systemImage: "rectangle.stack.badge.plus")
                    Label("Testklant maken per stempelkaart voor de App Review van Pasr Zakelijk: klantcode als tekst en grote QR-code (PNG of afdrukken), resetten of verwijderen", systemImage: "person.crop.circle.badge.checkmark")
                    Label("Alles wat het beheer doet staat in de log van de zaak (actor beheer); ook op beheer.pasr.nl", systemImage: "list.bullet.rectangle")
                    Label("Accounts: E-mail bevestigen voor accounts zonder bevestigd e-mailadres (bijvoorbeeld review@pasr.nl); bij Nieuwe ondernemer een onbevestigd account bevestigen en eigenaar maken. Wachtwoorden blijven van de gebruiker", systemImage: "checkmark.seal")
                }
                Section("Pasr: ondernemers in detail") {
                    Label("Ondernemers › zaak: instellingen (afkoeltijd, max stempels per scan, vindbaar in Pasr, adres)", systemImage: "slider.horizontal.3")
                    Label("Stempels per dag (30 dagen), medewerkers van de zaak met intrekken, en de log met wie wanneer welke stempel gaf", systemImage: "list.bullet.rectangle")
                    Label("Een zaak uit de lijst in Pasr halen: Vindbaar in Pasr uit", systemImage: "eye.slash")
                    Label("Ook op het web: beheer.pasr.nl, Ondernemers › Details", systemImage: "safari")
                }
                Section("Pasr: berichten en ondernemers") {
                    Label("Nieuw onderdeel Berichten: pushbericht aan iedereen met Nieuws over mijn kaarten, met doelgroep (iedereen, heeft kaart van een winkel, nieuwe gebruikers, inactief 30 dagen), voorbeeld, aantal ontvangers en geschiedenis", systemImage: "megaphone")
                    Label("Nieuw onderdeel Ondernemers: zaken van pasr.nl/zakelijk goedkeuren of blokkeren, met hun stempelkaarten, leden en stempels", systemImage: "rectangle.stack.badge.person.crop")
                    Label("Pushmelding bij een nieuwe ondernemer (schakelaar Winkel aangevraagd of nieuwe ondernemer)", systemImage: "bell.badge")
                    Label("Gids: verjaardagsvoordeel per winkel", systemImage: "gift")
                    Label("Ook op het web: beheer.pasr.nl, tabs Berichten en Ondernemers", systemImage: "safari")
                }
                Section("Pasr: gids en kaartontwerp") {
                    Label("Winkels › winkel: gids bewerken, cadeaubon-gids bij cadeaukaarten en programmagids bij klantenkaarten", systemImage: "book.pages")
                    Label("Kaartontwerp van een cadeaukaart: foto of bestand kiezen, automatisch bijgesneden tot kaartverhouding", systemImage: "photo.on.rectangle")
                    Label("Winkellijst: zoeken op naam, website, categorie of alias, met telling klantenkaarten en cadeaukaarten", systemImage: "magnifyingglass")
                    Label("Vlot met honderden winkels: logo's en kaartontwerpen laden pas als ze in beeld komen", systemImage: "bolt.fill")
                }
                Section("A-Alerts: eigen server") {
                    Label("Het A-Alerts-beheer praat nu met api.a-alerts.nl; wijzigingen gaan tot de overstap ook naar de oude Worker", systemImage: "server.rack")
                    Label("Nieuw tabblad Bronnen: elke bron van de server met staat en laatste ophaalronde, de database en hoe compleet de P2000-meldingen zijn (capcodes, prioriteit, dienst, plaats, regio, straat, opschaling)", systemImage: "antenna.radiowaves.left.and.right")
                    Label("Dashboard: P2000 komt van de Koyeb-stream; de oude melding HTTP 403 van p2000.page is weg", systemImage: "checkmark.seal")
                }
                Section("Bingr: Premium") {
                    Label("Nieuw onderdeel Premium (Instellingen van Bingr): stand en overzicht met MRR, proeven, opzeggingen, Apple en Stripe apart", systemImage: "crown")
                    Label("Schakelaars met uitleg en bevestiging, prijzen, Stripe-producten aanmaken (droog en echt) en testaccounts", systemImage: "switch.2")
                    Label("Premium testen in de details van een account, en het blok Abonnementen op de omzetpagina", systemImage: "person.crop.circle.badge.checkmark")
                    Label("Concept-mailing voor bestaande gratis accounts: in Eigen mailing zetten, niets wordt verstuurd", systemImage: "envelope")
                    Label("Ook op het web: beheer.bingr.online, tab Premium", systemImage: "safari")
                }
                Section("Bingr: Crashes") {
                    Label("Nieuw onderdeel Crashes: eigen crashrapporten van de Bingr-apps en de webspeler, gegroepeerd met aantal, platforms, builds en eerst en laatst gezien", systemImage: "exclamationmark.triangle")
                    Label("Filter op status, platform en build; details met de stacks", systemImage: "line.3.horizontal.decrease.circle")
                    Label("Markeer een crash als opgelost in build N; komt hij daarna terug, dan staat hij op Teruggekomen", systemImage: "checkmark.seal")
                    Label("Pushmelding bij een nieuwe of teruggekomen crash, aan of uit in de Instellingen van Bingr", systemImage: "bell.badge")
                    Label("Ook op het web: beheer.bingr.online, tab Crashes", systemImage: "safari")
                }
                Section("Openen") {
                    Label("LRbeheer start altijd in het overzicht: kies zelf waar je heen gaat (de laatstgebruikte omgeving is gemarkeerd)", systemImage: "square.grid.2x2")
                }
                Section("LRvdLinden") {
                    Label("LRvdLinden: Berichten van het contactformulier op lrvdlinden.app/contact en het postvak, met antwoorden en een pushmelding bij een nieuw bericht", systemImage: "envelope")
                    Label("LRvdLinden: download-links voor Android, Windows en een web-app per app (knoppen met OS-icoon op de site)", systemImage: "arrow.down.app")
                    Label("Publiceren voegt nu per veld samen: wat de automatische check intussen bijwerkte (versies, beoordelingen, datum toegevoegd) blijft behouden", systemImage: "arrow.triangle.merge")
                    Label("LRvdLinden opent altijd in het overzicht van lrvdlinden.app, niet meteen in een app", systemImage: "rectangle.grid.1x2")
                    Label("Bij een nieuwe app kies je meteen of hij alleen Nederlands is: dan worden er geen Engelse teksten gemaakt", systemImage: "character.bubble")
                    Label("Promo-banners voor Nieuw en onderweg komen automatisch uit de content-repo (marketingbeeld), tenzij je zelf een banner uploadt", systemImage: "photo.on.rectangle")
                    Label("Nieuwe app toevoegen vanaf een link: App Store, Homey App Store, TestFlight of een website. Naam, icoon, teksten in NL en EN en (bij een store-app) versies en beoordelingen worden automatisch ingevuld", systemImage: "link.badge.plus")
                    Label("Nieuwe apps krijgen meteen een eigen pagina op lrvdlinden.app (/app/… en /homey/…, ook in het Engels onder /en/)", systemImage: "doc.richtext")
                    Label("Nieuw vinkje Alleen Nederlands per app: die app staat dan niet op de Engelse versie van lrvdlinden.app (NL-label in de lijst)", systemImage: "globe.europe.africa")
                }
                Section("112Heli") {
                    Label("Nieuwe omgeving 112Heli, met dezelfde beheer-inlog", systemImage: "app.badge")
                    Label("Overzicht: toestellen in de lucht, vluchten per dag, grote inzetten, apparaten, zones en de status van de server", systemImage: "gauge.with.dots.needle.67percent")
                    Label("Alle toestellen met laatst gezien en vluchten van 30 dagen, met zoeken", systemImage: "airplane")
                    Label("Meldingen uit de app (toestel klopt niet of ontbreekt): opgelost, bekeken of verwijderen", systemImage: "exclamationmark.bubble")
                    Label("Eigen pushbericht naar alle gebruikers of per soort toestel, met bereik en geschiedenis", systemImage: "paperplane")
                    Label("Pushlog: elke pushmelding van de laatste 7 dagen met het antwoord van Apple (aangenomen of geweigerd)", systemImage: "list.bullet.rectangle")
                    Label("Ook op het web: 112heli.lrvdlinden.app/beheer", systemImage: "safari")
                    Label("Mac: vanaf de tiende omgeving wissel je met ⌥⌘1, ⌥⌘2 …", systemImage: "command")
                    Label("Downloads van 112Heli uit App Store Connect: per apparaat (ook Mac en Apple TV) en per dag", systemImage: "arrow.down.circle")
                }
                Section("Pairr") {
                    Label("Nieuwe omgeving Pairr, met dezelfde beheer-inlog", systemImage: "app.badge")
                    Label("Downloads op iPhone, iPad en Mac uit App Store Connect, met grafiek per dag", systemImage: "arrow.down.circle")
                    Label("Omzet van Pairr: opbrengst na Apple per dag en per valuta, omgerekend naar euro", systemImage: "eurosign.circle")
                    Label("Open meldingen van gebruikers (GitHub Issues), tik om ze te openen", systemImage: "exclamationmark.bubble")
                    Label("Ook op het web: pairr.lrvdlinden.app/beheer", systemImage: "safari")
                }
                Section("Noodpakket") {
                    Label("Nieuwe omgeving Noodpakket, met dezelfde beheer-inlog", systemImage: "app.badge")
                    Label("Downloads: iPhone en iPad uit App Store Connect, Android uit GitHub Releases, met grafiek per dag", systemImage: "arrow.down.circle")
                    Label("Android-builds: status van de laatste builds en de nieuwste release", systemImage: "hammer")
                    Label("Berichten aan gebruikers: pushmelding op iPhone en iPad, Android haalt ze zelf op", systemImage: "paperplane")
                    Label("Kies apparaten en taal, bekijk het voorbeeld en stuur eerst een test naar LRbeheer", systemImage: "iphone.radiowaves.left.and.right")
                    Label("Verstuurde berichten met bereik; intrekken of opnieuw gebruiken", systemImage: "arrow.uturn.backward")
                    Label("Ook op het web: noodpakket.lrvdlinden.app/beheer", systemImage: "safari")
                    Label("Accounts en gezinnen van Noodpakket: aantallen, gedeelde gezinnen en uitnodigingen", systemImage: "person.2")
                }
                Section("A-Alerts: Widgets") {
                    Label("Nieuw onderdeel Widgets: kopieer de scriptcode van de live kaart en Verkeer nu voor andere websites, zie op welke sites ze staan met het aantal weergaven, en blokkeer een site", systemImage: "puzzlepiece.extension")
                    Label("Alleen nog de scriptcode: die past zich vanzelf aan en websites kunnen de widget niet aanpassen", systemImage: "chevron.left.forwardslash.chevron.right")
                    Label("Nieuwe widget Weerwaarschuwing, en elke widget een eigen script (kaart.js, verkeer.js, weer.js) met een eigen kopieerknop", systemImage: "cloud.sun.rain")
                }
                Section("A-Alerts: Verkeer") {
                    Label("Bij A-Alerts-bronnen staat nu ook Verkeer (NDW, Koyeb): je ziet of de verkeersservice werkt en krijgt een pushmelding als hij langer dan 30 minuten geen gegevens geeft", systemImage: "car.side")
                }
                Section("A-Alerts: Nieuws") {
                    Label("Zet per weerartikel, Burgernet, AMBER Alert, NL-Alert en Vermist Kind zelf aan of het een liveblog is: dan staat er \"Liveblog\" bij en LIVEBLOG op de afbeelding (standaard uit). NL-Alert krijgt nu ook een artikel", systemImage: "dot.radiowaves.left.and.right")
                    Label("Nieuw tabblad Nieuws: politieberichten over Apeldoorn en omgeving, weerartikelen en liveblogs bij Burgernet, AMBER Alert en Vermist Kind Alert", systemImage: "newspaper")
                    Label("Vul een liveblog aan met tekst, foto en link, met een pushmelding naar wie die bron volgt; wijzig of verwijder eigen berichten", systemImage: "plus.bubble")
                    Label("Verberg een bericht, kies een eigen afbeelding, en stel per onderwerp de standaardafbeelding voor politieberichten in", systemImage: "photo.on.rectangle")
                    Label("Ook artikelen van 112 Nieuws per plaats (titel en intro met link), met eigen filter", systemImage: "light.beacon.max")
                }
                Section("A-Alerts: AMBER Alert en Vermist Kind Alert") {
                    Label("Twee nieuwe soorten waarschuwingen (vermiste kinderen, van de politie via Burgernet) in de lijst, het filter en de cijfers per bron", systemImage: "figure.child")
                    Label("Status van de nieuwe bron en hoeveel toestellen ze willen ontvangen; verbergen of beëindigen werkt zoals bij de andere waarschuwingen", systemImage: "antenna.radiowaves.left.and.right")
                }
                Section("A-Alerts: toestel zoeken") {
                    Label("Zoek een gebruiker op met het toestel-ID uit de app (Instellingen, onder Disclaimer): toestel, appversie en pushinstellingen", systemImage: "magnifyingglass")
                    Label("Stuur dat toestel meteen een testmelding", systemImage: "bell.badge")
                }
                Section("A-Alerts: gemelde fouten") {
                    Label("Gemelde fouten: meldingen die gebruikers als onjuist aangeven, met reden, toelichting en de juiste plek", systemImage: "exclamationmark.bubble")
                    Label("Afhandelen, heropenen of de melding meteen bewerken; een pushmelding bij elke nieuwe melding", systemImage: "checkmark.circle")
                }
                Section("A-Alerts: hulp in de app") {
                    Label("Teksten › Hulp en veelgestelde vragen: de hulppagina van de app en a-alerts.nl/hulp aanpassen", systemImage: "questionmark.circle")
                }
                Section("Pasr: pushmeldingen") {
                    Label("Meldingen van Pasr (nieuwe accounts, winkelaanvragen) komen nu ook in LRbeheer aan", systemImage: "bell.badge.fill")
                }
                Section("Pasr: saldo-pagina's") {
                    Label("Winkels › Saldo: per winkel de pagina waar je het tegoed van een cadeaukaart nakijkt", systemImage: "eurosign.circle")
                    Label("Alle cadeaukaarten uit de app staan klaar: alleen het adres invullen, met een zoekknop", systemImage: "list.bullet.rectangle")
                    Label("Werkt ook voor winkels die al in de app zitten, zonder app-update", systemImage: "arrow.down.app")
                }
                Section("Pasr: review-account") {
                    Label("Accounts › Review-account maken: bevestigd account voor Apple App Review met voorbeeldkaarten en een gedeelde Pasr", systemImage: "person.badge.key")
                    Label("Zelf een wachtwoord kiezen of een sterk wachtwoord laten maken; de server bewaart het niet", systemImage: "key.fill")
                }
                Section("Pasr: winkels zonder update") {
                    Label("Tabblad Winkels: aanvragen uit de app, gebundeld per winkel, ook cadeaukaarten en vouchers", systemImage: "storefront")
                    Label("Website opzoeken: logo en merkkleuren automatisch, of zelf een logo kiezen", systemImage: "wand.and.stars")
                    Label("Publiceren zonder app-update; aanvragen worden gesloten en de aanvragers krijgen een pushmelding", systemImage: "paperplane")
                    Label("Pushmelding bij een nieuwe winkelaanvraag (schakelaar Winkel aangevraagd)", systemImage: "bell.badge")
                }
                Section("Pasr: delen") {
                    Label("Kerncijfers Gedeelde Pasrs (met personen en kaarten) en Tijdelijk gedeeld (nu geldig)", systemImage: "person.2.fill")
                    Label("Kaart Delen: uitnodigingen, gedeelde kaarten, keren geopend en eerder gestopt", systemImage: "clock.badge.checkmark")
                    Label("Insights: reeksen Gedeelde Pasrs en Tijdelijk gedeeld; per account het aantal gedeelde Pasrs", systemImage: "chart.bar.xaxis")
                }
                Section("Bingr: omzet van Apple") {
                    Label("Omzet: website (Stripe) en Apple (App Store) apart, met bruto, inhouding, netto opbrengst, aantal en terugbetaald", systemImage: "chart.bar.doc.horizontal")
                    Label("Apple-cijfers uit App Store Connect, met Apple bijgewerkt t/m en gekoppelde aankopen", systemImage: "apple.logo")
                    Label("Reeksen Website en Apple in de grafiek en de knop Apple-omzet bijwerken", systemImage: "arrow.clockwise")
                    Label("Apple-commissie en vaste koersen instellen", systemImage: "eurosign.circle")
                }
                Section("Bingr: nieuwe accounts eerst kopen") {
                    Label("Lifetime-only: Nieuwe accounts eerst kopen, apart voor web en Android en voor de Apple-apps, met bevestiging", systemImage: "cart.badge.plus")
                    Label("Waarschuwing als de datum voor de Apple-apps staat terwijl de Apple-koopknop uit staat", systemImage: "exclamationmark.triangle")
                }
                Section("Bekendr") {
                    Label("Nieuwe omgeving Bekendr, met dezelfde beheer-inlog", systemImage: "app.badge")
                    Label("Downloads per apparaat: iPhone, iPad en Mac uit App Store Connect", systemImage: "iphone")
                    Label("Android: downloads van de APK, totaal en per versie", systemImage: "arrow.down.circle")
                    Label("Grafiek met downloads per dag over 30 dagen", systemImage: "chart.bar.xaxis")
                    Label("Ook op het web: bekendr.lrvdlinden.app/beheer", systemImage: "safari")
                    Label("Feedback uit de app: wat er niet klopt aan een bekendmaking, met reden en toelichting", systemImage: "exclamationmark.bubble")
                    Label("Feedback afhandelen of verwijderen; ook op bekendr.lrvdlinden.app/beheer", systemImage: "checkmark.circle")
                }
                Section("Bingr: Lifetime-only") {
                    Label("Instellingen → Lifetime-only: aankondiging, overgangsdatum, korting, proefperiode, Apple-koopknop en EU-link, met bevestiging", systemImage: "star.circle")
                    Label("Kortingscodes genereren (droog en echt) met de totalen", systemImage: "ticket")
                    Label("Mail Bingr wordt Lifetime testen en versturen, en de herinnering", systemImage: "envelope")
                    Label("Niet geclaimde aankopen, en een aankoop handmatig aan een account koppelen", systemImage: "link")
                    Label("Gebruikers: kortingscode en status bij het account", systemImage: "person.text.rectangle")
                    Label("Omzet: per aanbieder (website via Stripe en Apple)", systemImage: "eurosign.circle")
                }
                Section("A-Alerts: status") {
                    Label("Nieuw tabblad Status: alle onderdelen van a-alerts.nl/status met uptime en foutmelding", systemImage: "waveform.path.ecg")
                    Label("Storing of gepland onderhoud melden, bijwerken en afronden; staat direct op de statuspagina en in de apps", systemImage: "exclamationmark.bubble")
                    Label("Pushmelding zodra iets afwijkt van normaal en weer als het hersteld is (schakelaar Storingen en afwijkingen)", systemImage: "bell.badge")
                }
                Section("A-Alerts") {
                    Label("P2000 Apeldoorn heet nu A-Alerts, met het nieuwe icoon", systemImage: "app.badge")
                    Label("Waarschuwingen: NL-Alert, Burgernet en KNMI bekijken, verbergen of handmatig beëindigen", systemImage: "exclamationmark.triangle")
                    Label("Dashboard: status van de bronnen en helikopters in de lucht", systemImage: "antenna.radiowaves.left.and.right")
                    Label("Dashboard: gebruik van de notificatieprofielen", systemImage: "person.2.badge.gearshape")
                    Label("Pushmelding bij een storing van NL-Alert, Burgernet of KNMI (met schakelaar)", systemImage: "bell.badge")
                    Label("A-Alerts gebruikt dezelfde iconen als de app", systemImage: "app.badge.checkmark")
                    Label("A-Alerts: nieuwe tekst Cookies bewerken, links naar a-alerts.nl", systemImage: "checkmark.shield")
                    Label("A-Alerts: nieuwe iconen voor NL-Alert en KNMI, net als in de app", systemImage: "photo")
                    Label("A-Alerts: downloads van de Android-app (totaal, 30 dagen, per dag en per versie)", systemImage: "arrow.down.circle")
                    Label("A-Alerts: Android-installaties, push-toestellen en status van Firebase", systemImage: "iphone.gen3.radiowaves.left.and.right")
                }
                Section(String(format: String(localized: "Versie %@"), Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")) {
                    Label("Eén app voor LRvdLinden, PixelForges, Bingr, Tunr, Pasr en P2000 Apeldoorn", systemImage: "square.grid.2x2")
                    Label("Direct wisselen tussen omgevingen bovenin het scherm", systemImage: "arrow.left.arrow.right")
                    Label("Alle functies van BingrBeheer, BeheerTunr, PasrBeheer en P2000Beheer", systemImage: "checkmark.seal")
                    Label("Native beheer van lrvdlinden.app en pixelforges.nl", systemImage: "globe")
                    Label("Echte Mac-app met menubalk (⌘1…⌘7 wisselt van omgeving)", systemImage: "macbook")
                    Label("Pushmeldingen van alle omgevingen; een tik opent de juiste omgeving", systemImage: "bell.badge")
                }
            }
            .navigationTitle("Wat is nieuw")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Klaar") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}

/// Meldingen per omgeving: één systeemtoestemming, daarna per omgeving waar de schakelaars staan.
struct NotificationSettingsView: View {
    @State private var central = CentralPush.shared
    @State private var testing = false
    @State private var testResult: String?

    var body: some View {
        Form {
            Section {
                switch central.permission {
                case .allowed:
                    Label("Meldingen staan aan", systemImage: "checkmark.circle.fill").foregroundStyle(Theme.good)
                case .denied:
                    Label("Meldingen staan uit in de systeeminstellingen", systemImage: "bell.slash")
                    Button("Open Instellingen") { Task { await central.requestPermission() } }
                default:
                    Button { Task { await central.requestPermission() } } label: { Label("Meldingen aanzetten", systemImage: "bell") }
                }
            } footer: {
                Text("Meldingen komen van alle omgevingen binnen, welke omgeving er ook open is. Een tik opent de juiste omgeving en het juiste onderdeel.")
            }

            Section {
                envRow(.bingr, "Eigen pushsysteem van BingrBeheer: tickets, antwoorden, builds en status. Per soort in Bingr → Instellingen.")
                envRow(.pasr, "Eigen pushsysteem van PasrBeheer. Per soort in Pasr → Instellingen.")
                envRow(.p2000, "Eigen pushsysteem van P2000Beheer: storingen van de feed en tests. Aan/uit in P2000 → Instellingen.")
                envRow(.laadvrij, "Storingen van databronnen en bijna volle daglimieten, van laadvrij.lrvdlinden.app, ook voor Routevrij. Aan/uit in Laadvrij of Routevrij → Bronnen.")
            } header: { Text("Bestaande meldingen") }

            Section {
                if !central.canRegister {
                    Label("Log in bij Tunr om deze meldingen aan te zetten (het centrale pushsysteem gebruikt de beheer-inlog van Tunr).",
                          systemImage: "info.circle")
                        .font(.footnote)
                } else {
                    HStack {
                        Text("Status")
                        Spacer()
                        Text(central.registered ? "Aangemeld" : "Niet aangemeld").foregroundStyle(.secondary)
                    }
                    if let e = central.lastError { Text(e).font(.footnote).foregroundStyle(Theme.bad) }
                }
                @Bindable var c = central
                Group {
                    Toggle(isOn: $c.prefs.lrvdlindenStore) { envLabel(.lrvdlinden, "Store-check: nieuwe apps en updates") }
                    Toggle(isOn: $c.prefs.lrvdlindenDeploy) { envLabel(.lrvdlinden, "Site gepubliceerd of deploy mislukt") }
                    Toggle(isOn: $c.prefs.lrvdlindenContact) { envLabel(.lrvdlinden, "Nieuw bericht via het contactformulier") }
                    Toggle(isOn: $c.prefs.pixelforgesDeploy) { envLabel(.pixelforges, "Site gepubliceerd of deploy mislukt") }
                    Toggle(isOn: $c.prefs.pixelforgesContent) { envLabel(.pixelforges, "Inhoud gewijzigd") }
                    Toggle(isOn: $c.prefs.pixelforgesContact) { envLabel(.pixelforges, "Nieuwe aanvraag via het contactformulier") }
                    Toggle(isOn: $c.prefs.tunrInstalls) { envLabel(.tunr, "Nieuwe installaties (dagelijks overzicht)") }
                    Toggle(isOn: $c.prefs.tunrPresskit) { envLabel(.tunr, "Perskit gedownload") }
                    Toggle(isOn: $c.prefs.standrAccount) { envLabel(.standr, "Nieuw Standr-account") }
                }
                .disabled(!central.canRegister || central.permission != .allowed)
                Button {
                    testing = true
                    Task {
                        defer { testing = false }
                        do { try await central.sendTest(); testResult = String(localized: "Testmelding verstuurd") }
                        catch { testResult = error.localizedDescription }
                    }
                } label: { Label(testing ? "Bezig…" : "Stuur een testmelding", systemImage: "paperplane") }
                .disabled(!central.canRegister || central.permission != .allowed || testing)
                if let t = testResult { Text(t).font(.footnote).foregroundStyle(.secondary) }
            } header: { Text("Nieuwe meldingen (centraal)") } footer: {
                Text("LRvdLinden, PixelForges en Tunr via de centrale pushfunctie van LRbeheer. De schakelaars gelden voor dit apparaat.")
            }
        }
        .navigationTitle("Meldingen")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await central.refresh()
            central.sync(force: false)
        }
    }

    private func envRow(_ env: BeheerEnvironment, _ text: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: 12) {
            EnvironmentIcon(env: env, size: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: env.name).font(.body.weight(.semibold))
                Text(text).font(.footnote).foregroundStyle(.secondary)
                if !env.isSignedIn { Text("Log in bij deze omgeving om meldingen te krijgen.").font(.caption).foregroundStyle(Theme.build) }
            }
        }
    }

    private func envLabel(_ env: BeheerEnvironment, _ text: LocalizedStringKey) -> some View {
        HStack(spacing: 10) {
            EnvironmentIcon(env: env, size: 24)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: env.name).font(.caption).foregroundStyle(.secondary)
                Text(text)
            }
        }
    }
}
