# LRbeheer

Eén iOS-/iPadOS-app waarmee je al je platformen beheert: **LRvdLinden, PixelForges, Bingr, Tunr, Pasr en P2000 Apeldoorn**.
Elke omgeving is de volledige beheerapp of het volledige webbeheer, niet een vereenvoudigde versie.

| | |
| --- | --- |
| Appnaam | LRbeheer |
| Bundle-id | `app.lrvdlinden.lrbeheer` (widgets: `app.lrvdlinden.lrbeheer.widget`) |
| Versie / build | 1.0.0 (1) |
| Platform | iPhone en iPad (iOS/iPadOS 18+; P2000Beheer vroeg al iOS 18) en een echte Mac-app via Mac Catalyst (macOS 15+), met menubalk, zelfde bundle-id (universal purchase) |
| Team | EU3UY476T6, automatisch ondertekenen |
| URL-schema | `lrbeheer://<omgeving>/…` |

## Openen en bouwen

1. Open `LRbeheer.xcodeproj` in **Xcode 16 of nieuwer** (het project gebruikt gesynchroniseerde mappen).
2. Kies het scheme **LRbeheer** en een iPhone, iPad, simulator of **My Mac (Mac Catalyst)**. Team en signing staan al ingevuld.
3. Eerste keer op een echt toestel: Xcode maakt de App ID `app.lrvdlinden.lrbeheer` met de capabilities
   *Push Notifications* en *Keychain Sharing* (staat in `Config/LRbeheer.entitlements`). Bij *Signing & Capabilities*
   staat dan niets rood.
4. Build & run.

> **Niet gebouwd in deze omgeving.** Het project is gemaakt op een Linux-machine zonder Xcode. De Swift-bestanden zijn
> wel op syntaxis gecontroleerd, het Xcode-project op geldige verwijzingen en de serverlogica met tests, maar de eerste
> echte compilatie gebeurt bij jou. Krijg je compileerfouten, stuur ze door; het zijn dan kleine, lokale correcties.

## Opbouw

```
beheer/
├── LRbeheer.xcodeproj           gegenereerd door tools/make_project.py
├── LRbeheer/                    de app zelf
│   ├── App/                     @main, AppModel (actieve omgeving, deeplinks, push-routing), alle omgevingen
│   ├── Shell/                   splash, overzicht, omgevingskiezer, vergrendeling, instellingen, meldingen
│   ├── Push/                    één AppDelegate voor alle omgevingen + centraal pushsysteem
│   ├── Environments/
│   │   ├── LRvdLinden/          native beheer van lrvdlinden.app (alles van site/beheer.html)
│   │   ├── PixelForges/         native beheer van pixelforges.nl (alles van site/beheer.html)
│   │   └── Shared/              site-client, geordende JSON, concepten, inloggen, afbeeldingen
│   ├── Core/                    huisstijl, MoreAppsCard, AppInfoFooter, review-prompt, Keychain
│   └── Resources/               Assets (icoon, omgevingen), Bingr/Tunr/Pasr/P2000.xcassets, teksten nl+en, privacy
├── Modules/                     de vier bestaande beheerapps, elk als framework
│   ├── BingrKit/   Sources/ = ios/BingrBeheer + ios/Shared van bingr-beheer     Bridge/ = koppeling met LRbeheer
│   ├── TunrKit/    Sources/ = apple/Shared van tunr-beheer
│   ├── PasrKit/    Sources/ = beheer/apple/PasrBeheer van app.lrvdlinden.pasr
│   └── P2000Kit/   Sources/ = beheer/P2000Beheer van p2000-apeldoorn
├── Widgets/BingrWidgets/        de widgets van BingrBeheer (status, support, overzicht)
├── Config/                      Info.plist, entitlements
├── server/                      centrale pushfunctie + patches voor de bestaande backends (zie server/README.md)
├── Design/                      app-icoon (SVG/PNG)
└── tools/                       import_modules.py, make_project.py, make_icon.py, make_strings.py
```

### Waarom frameworks

Elke bestaande beheerapp heeft typen met dezelfde naam (`Session`, `AdminAPI`, `RootView`, `LoginView`, `Keychain`, …).
Door elke app een eigen framework (eigen Swift-module) te geven, blijft hun code **vrijwel letterlijk** hetzelfde en
botst er niets. Alleen een klein, openbaar `…Environment`-type per module (`Modules/*/Bridge`) doet wat vroeger de
`@main`-app deed: één sessie, de root-view, pushregistratie en deeplinks.

**Bron van waarheid.** Sinds 6 november 2026 wordt het beheer van alle apps **hier** bijgewerkt, in
`Modules/<App>Kit/Sources/`. Zolang de losse beheerapps (bingr-beheer/ios, tunr-beheer/apple,
app.lrvdlinden.pasr/beheer/apple, p2000-apeldoorn/beheer, app.lrvdlinden.standr/beheer/apple) nog in gebruik zijn, krijgen die dezelfde wijziging met de
hand. Het web-beheer van elke omgeving blijft bestaan en wordt bij elke nieuwe functie ook bijgewerkt; alleen de
app is verhuisd. Werkafspraken: `CLAUDE.md` en de skill `/beheer`. De serverkant (API's, Edge Functions, worker)
blijft in die repo's; LRbeheer gebruikt die direct.

`tools/import_modules.py` was voor de eerste overname en staat nu op slot: het zou wijzigingen hier overschrijven. Alleen
met `--overwrite` draait het nog. `Modules/IMPORT.json` toont welke bestanden oorspronkelijk zijn overgenomen.

### Wat er aan de bestaande code is aangepast (en waarom)

Alleen wat nodig is om vier apps in één app te laten draaien; het script doet het automatisch en stopt als een
vervanging niet meer past.

| Aanpassing | Waar | Waarom |
| --- | --- | --- |
| `@main` weg | de vier App-structs | een app heeft één ingang; de structs blijven als code staan |
| `UserDefaults.standard` → `UserDefaults.module`, `@AppStorage(…, store: .module)` | alle vier | eigen suite per omgeving; anders botsen sleutels als `push.device_id`, `push.registration` en `lockEnabled` tussen Bingr en Pasr |
| widget-sleutelhangergroep `…bingr.beheer.shared` → `app.lrvdlinden.lrbeheer.shared` | `Shared/WidgetShared.swift` | de groep hoort bij de app-id |
| `L()` leest tabel `Tunr` | Tunr `Core/Localization.swift` | LRbeheer heeft zelf `Localizable.xcstrings`; Tunr houdt zijn nl/en-teksten (`Tunr.strings`) |
| P2000 zet de delegate van het meldingencentrum niet meer zelf | `PushRegistrar.start()` | LRbeheer verdeelt tikken op meldingen over alle omgevingen |

Al het andere (schermen, API-koppelingen, inloggen, sessies, vergrendeling, pushregistratie, instellingen) is de
originele code.

## Gebruik

- **Splash** (±1 s, geen netwerk) → **vergrendeling** met Face ID (Instellingen → *Vergrendelen met Face ID*) →
  **overzicht** met de omgevingen in vaste volgorde: LRvdLinden, PixelForges, Bingr, Tunr, Pasr, P2000 Apeldoorn, Bekendr,
  Noodpakket, Pairr, 112Heli, Weekdot, Standr, BackupTools, Laadvrij, Routevrij, Hectometerpaal, WeerZo, elk met eigen logo, of je ingelogd bent en welke het laatst gebruikt is.
- **Wisselen**: bovenin elke omgeving staat de omgevingskiezer (logo + naam + ⌄, en op brede schermen de andere logo's).
  Eén tik wisselt direct, zonder terug naar het overzicht. De actieve omgeving is altijd zichtbaar (naam, logo en een
  lijn in de kleur van de omgeving).
- **Openen**: LRbeheer start altijd in het overzicht, zodat je zelf kiest waar je heen gaat; de laatstgebruikte omgeving
  is daar gemarkeerd. Een tik op een pushmelding of een deeplink opent wel direct de juiste omgeving.
- **Eén inlog**: overzicht → sleutel-icoon, of Instellingen → *Eén inlog voor alle omgevingen*. Eén keer gebruikersnaam
  en wachtwoord (`BEHEER_APP_USER` / `BEHEER_APP_PASSWORD` uit app.lrvdlinden.secrets, op de servers gezet met de workflow
  *Beheer-inlog verdelen*, zie `server/README.md`). LRbeheer logt daarmee in bij alle omgevingen en logt stil opnieuw in als een
  sessie verloopt. De inlog staat alleen in de sleutelhanger van het toestel.
- **Inloggen per omgeving** blijft ook kunnen, met de bestaande inlogschermen: Bingr/Tunr/Pasr/P2000 met hun eigen beheer-inlog (zelfde
  functies en tokens als de losse apps), LRvdLinden en PixelForges met dezelfde gebruikersnaam en hetzelfde wachtwoord als
  hun `beheer.html` (opgeslagen in de sleutelhanger). Wisselen logt nergens uit.
- **Vergrendeling**: Bingr, Tunr, Pasr en P2000 houden hun eigen Face ID-vergrendeling en schakelaar; LRbeheer zelf
  vergrendelt het overzicht, LRvdLinden en PixelForges.

## Pushmeldingen

- Eén keer toestemming (Instellingen → Meldingen, of de eigen vraag van Bingr/Pasr/P2000 na het inloggen).
- LRbeheer geeft het APNs-token aan **elke** omgeving met een eigen pushsysteem (Bingr, Pasr, P2000; elk registreert alleen
  als je daar bent ingelogd, met de bestaande registratie-acties) en aan het **centrale** systeem (LRvdLinden,
  PixelForges, Tunr).
- Meldingen komen binnen van alle omgevingen, ook als een andere omgeving open is of de app op de achtergrond draait
  (`remote-notification`), en worden ook getoond als de app open is.
- Een tik opent de juiste omgeving en het juiste onderdeel: Bingr en Pasr via hun eigen links (`bingrbeheer://support/1001`,
  `pasrbeheer://overview`), de rest via `lrenv`/`lrbeheer://…`.
- Instellingen per omgeving: Bingr en Pasr per soort in hun eigen Instellingen (ongewijzigd), P2000 aan/uit in zijn
  Instellingen, LRvdLinden/PixelForges/Tunr per soort in LRbeheer → Instellingen → Meldingen.
- **Nodig op de server** (zie `server/README.md`): de centrale functie `lrbeheer` deployen in het Tunr-project en de vier
  kleine patches toepassen, zodat Bingr, Pasr en P2000 ook naar de bundle-id van LRbeheer kunnen sturen. Zonder die stap
  werkt alles behalve het ontvangen van meldingen.

## Functievergelijking per oorspronkelijke app

### BingrBeheer → Bingr

| Onderdeel | In LRbeheer |
| --- | --- |
| Inloggen, token 12 uur, Overal uitloggen, Face ID-vergrendeling | ✓ originele code |
| Overzicht: instelbaar widget-dashboard (S/M/L, slepen, galerij), Nu kijken | ✓ |
| Insights (grafieken, crosshair, CSV) | ✓ |
| Omzet (Stripe, btw, kosten, CSV, live/test) | ✓ |
| **Aankopen per account** (Bingr, ook in BingrBeheer build 62 en het web-beheer; Apple-sandboxaankopen staan alleen in de modus Test): op Omzet het blok Aankopen in deze periode met per aankoop het account (gemaskeerd, opent het account), soort, aanbieder, status en bedrag | ✓ (Omzet) |
| Gebruikers: zoeken, naam wijzigen, e-mail tonen, blokkeren/opheffen, verwijderen, nieuwsbrief per account | ✓ |
| Support: tickets, gesprek, antwoorden, diagnose, badge | ✓ |
| Pushmeldingen versturen, pushabonnees, geschiedenis, releasemelding per build | ✓ |
| Nieuwsbrief, welkomstmail, eigen mailing (opstellen, voorbeeld, test, versturen, annuleren) | ✓ |
| Server, Status (monitors, meldingen, onderhoud), Downloads (builds, notities, releases) | ✓ |
| Beheer-pushmeldingen (tickets, antwoorden, builds, status) + schakelaars + testmelding | ✓ originele registratie; ontvangen na `server/patches` |
| Widgets: servicestatus, support, overzicht | ✓ widget-extensie van LRbeheer |
| Deeplinks `bingrbeheer://…` uit widgets en meldingen | ✓ |
| Mac (Catalyst) met menubalk | ✓ Mac-app van LRbeheer (Catalyst), menu Omgeving met ⌘1…⌘7 |
| **Lifetime-only** (build 167 van de server, ook in BingrBeheer build 47 en het web-beheer): instellingen met bevestiging, kortingscodes (genereren, totalen), mail en herinnering, niet geclaimde aankopen en Aankoop koppelen, code per account, omzet per aanbieder (Stripe en Apple) | ✓ (Abonnementen → Lifetime-only) |
| **Omzet: Apple (App Store Connect)** (ook in BingrBeheer build 49 en het web-beheer): Website (Stripe) en Apple (App Store) apart met bruto, inhouding, netto opbrengst, aantal en terugbetaald, en het totaal; Apple bijgewerkt t/m, gekoppelde Apple-aankopen, reeksen Website en Apple, Apple-omzet bijwerken (bereik) en commissie en vaste koersen | ✓ (Omzet) |
| **Nieuwe accounts eerst kopen** (build 168 van de server, ook in BingrBeheer build 48 en het web-beheer): twee datums in Lifetime-only, web en Android (`new_paid_from`) en Apple-apps (`new_paid_from_apple`), met bevestiging en een waarschuwing als de Apple-koopknop uit staat | ✓ (Abonnementen → Lifetime-only) |
| **Crashes** (build 171 van de server, ook in BingrBeheer build 50 en het web-beheer): eigen crashrapporten van de apps en de webspeler, gegroepeerd op handtekening met aantal, platforms, builds en eerst/laatst gezien; filter op status, platform en build; details met stacks; markeren als opgelost in build N (teruggekomen bij een nieuwere build); pushmelding bij een nieuwe of teruggekomen crash (schakelaar in Instellingen) | ✓ (Crashes, `bingrbeheer://crashes`) |
| **Verzonden mails** (server-build 188, ook in BingrBeheer build 52 en het web-beheer): verzendlogboek van de mails die de server verstuurt (ontvanger, onderwerp, bron, tijd, aangenomen of mislukt, nooit de inhoud); filter op resultaat en bron, zoeken, totalen van 7 dagen | ✓ (Verzonden, `bingrbeheer://mail`) |
| **Automatische releasemelding** (server build 219, ook in BingrBeheer build 65 en het web-beheer): elke 15 minuten controleert de server of er een nieuwere versie klaar staat (Apple: iOS én tvOS Ready for Distribution voor dezelfde versie en build; Android: nieuwere APK bij Downloads) en stuurt dan één pushmelding met link naar de oude builds; kaart bij Downloads met status per platform, laatst gemeld en een schakelaar (`release_auto`, `release_auto_set`; cron `release_watch`) | ✓ (Apps en server → Downloads) |
| **BingrTV** (build 226 van Bingr, series en plaatsing vanaf build 228, ook in BingrBeheer en het web-beheer; acties `bingrtv_list`, `bingrtv_save`, `bingrtv_delete`, `bingrtv_check`, `bingrtv_stats`, `bingrtv_series_save`, `bingrtv_series_delete` van de functie admin): eigen video's van Bingr (mp4 + cover op bingrtv.bingr.online) opvoeren met titel, mp4-URL, cover-URL, optioneel 1080p-URL en poster-URL (2:3, voor Series), beschrijving, zichtbaar en volgorde; knop Controleer links; bewerken, verbergen, verwijderen; blok Series (lijst, opvoeren, bewerken, verwijderen; de video's blijven dan los) en per video Waar tonen (Live TV, Series of Beide), Serie, Seizoen en Aflevering, ook om bestaande video's te verplaatsen; de lijst toont serie · S1 E2 en een label; onder de lijst de bekijkcijfers (kijktijd, sessies, per dag, per scherm Live TV/Series, per platform, per apparaat en per video; 7/30/90/365 dagen of alles; anoniem) | ✓ (Apps en server → BingrTV, `bingrbeheer://bingrtv`) |
| **App Store** (alleen lezen uit App Store Connect, ook in BingrBeheer build 64 en het web-beheer): versies en reviewstatus per platform, nieuwste builds, TestFlight (testers, crashes, feedback), klantreviews met gemiddelde en verdeling, producten (abonnementen en Lifetime) met status; per onderdeel een eigen foutmelding, nooit namen of e-mailadressen (functie admin actie `appstore` via apple-sales `connect`) | ✓ (Apps en server → App Store, `bingrbeheer://appstore`) |
| **Betalingen controleren** (server, ook in BingrBeheer en het web-beheer): in Betalingen (eerder een blok op Omzet) een controle of of er betalingen zijn misgelopen, Apple (verkocht tegenover gekoppelde abonnementen en Lifetime per dag, notificaties, nog niet gekoppeld) en Stripe (betaald in Stripe tegenover vastgelegd); alleen aantallen en korte kenmerken | ✓ (Betalingen, `bingrbeheer://payments`) |
| **Abonnement per account** (ook in BingrBeheer en het web-beheer): Gebruikers toont precies wat een account heeft (Gratis, Oude Lifetime, Lifetime gekocht, Gratis Lifetime gegeven, Maand, Halfjaar, Jaar; met proef, test, einddatum, Stripe of Apple en een abonnement naast Lifetime) en filtert erop met aantallen (`access`, `access_totals`; sinds build 83 `no_plan` = Geen plan, plan nodig maar niets, apart van `free` = oud account dat nog gratis is, met tegels Geen plan en Gratis en het filter Zonder Lifetime; een oudere server: het oude Gratis/Lifetime-label en een lege lijst bij het filter) | ✓ (Gebruikers) |
| **Sandbox-aankopen en betaaltrechter** (server, ook in BingrBeheer en het web-beheer): Gebruikers met filter en label Sandbox (toegang via een Apple-testaankoop, niet betaald); op Omzet de tegel Lifetime via sandbox (opent die accounts) en de betaaltrechter per dag en groep (getoond, gestart, gelukt, mislukt, geannuleerd) met de meest voorkomende fouten | ✓ (Gebruikers en Omzet) |
| **Premium** (build 181 van de server, ook in BingrBeheer build 51 en het web-beheer): stand en overzicht (MRR, proeven, opzeggingen, Apple en Stripe apart), schakelaars met uitleg en bevestiging (`premium_settings`), Stripe-producten aanmaken droog en echt (`premium_setup`), testaccounts, concept-mailing naar Eigen mailing (`premium_mailing`); Premium testen in de details van een account (`premium_test`) en het blok Abonnementen op de omzetpagina (`premium_stats`) | ✓ (Abonnementen → Premium) |
| **Zonder plan** (build 200 van de server, ook in BingrBeheer build 58 en het web-beheer): aantallen per stap (wacht op mail 1, mail 1 en 2 verstuurd, verwijderklaar, verwijderd), recente verzendingen (alleen stage en tijd) en de schakelaar Verwijderen na 48 uur (standaard uit = dry-run, bevestiging bij aanzetten, logboek) (`no_plan_overview`, `no_plan_set_deletion`) | ✓ (Klanten → Zonder plan, `bingrbeheer://noplan`) |
| **App-update** (verplichte update, server build 201, ook in BingrBeheer build 59 en het web-beheer): per groep Apple en Android een schakelaar, minimum build (knop Nieuwste uit de versies bij Downloads) en optionele https-link, bevestiging bij aanzetten, logboek; plus een pushmelding naar oude builds met een link naar de App Store of de APK (`app_update`, `app_update_set`, `app_update_old_push`) | ✓ (Apps en server → App-update, `bingrbeheer://appupdate`) |
| **Nieuwe indeling van het beheer** (ook in BingrBeheer build 60 en het web-beheer): Overzicht los bovenaan (met Insights als keuze Dashboard of Insights); Klanten (Gebruikers, Zonder plan met teller, Support); Abonnementen en geld (Abonnementen = Premium met Lifetime-only als keuze, Omzet, Betalingen); Berichten (Pushmeldingen, Nieuwsbrief, Verzonden); Apps en server (Status, Crashes, Server, App-update, App Store, Downloads, BingrTV); onderaan Instellingen en Uitloggen. iPhone: tabs Overzicht, Gebruikers, Support, Status en Meer (gegroepeerde lijst); iPad en Mac: zijbalk met kopjes. Oude koppelingen (`insights`, `premium`, `lifetime`) openen de nieuwe plek | ✓ (alle onderdelen) |

### BeheerTunr → Tunr

| Onderdeel | In LRbeheer |
| --- | --- |
| "Nog niet ingericht", inloggen, Overal uitloggen, vergrendeling na 5 min | ✓ originele code |
| Overzicht (statistieken per periode, Insights-grafiek, perskit) | ✓ |
| Downloads (builds, kortgeldige links; Bingr ook BingrTrack (Android, platform `track`) met openbare testlink `dl.php?app=track`) | ✓ |
| **Wear OS** (LRbeheer build 102, ook in BeheerTunr build 7 en het web-beheer): Downloads met de platforms `wear` (APK, Wear OS) en `wearplay` (AAB, Wear OS (Google Play)), volgorde Apple, Android, Google Play, Wear OS, Wear OS (Google Play), Windows, BeheerTunr; statistieken met platform `wearos` (Wear OS, ook als type apparaat, symbool `watch.analog`) | ✓ (Downloads en Overzicht) |
| **Advertenties** (LRbeheer build 103–104, ook in BeheerTunr build 8–9 en het web-beheer; statistieken met weergaven en kliks per dag via `ad_stats`, upload tot 10 MB): plekken `discover` (1200 × 300), `player` (1200 × 200) en `library` (1200 × 300) met formaat; per advertentie een geüploade afbeelding (PNG/JPEG/GIF/WebP, `ad_upload`) of afbeeldings-URL, link, titel, looptijd, aan/uit, kliks (totaal en 30 dagen); nieuw, bewerken (met voorbeeld en formaatcontrole), verwijderen (`ads_list`, `ad_save`, `ad_delete`) | ✓ (Advertenties, ⌘2) |
| Instellingen (nl/en-teksten) | ✓ (`Tunr.strings`) |
| Pushmeldingen | **nieuw**: installaties en perskit via de centrale functie |
| Mac (native) met menubalk | Mac-app van LRbeheer (Catalyst) met eigen menubalk; de Tunr-specifieke menu-items (⌘R) niet |

### PasrBeheer → Pasr

| Onderdeel | In LRbeheer |
| --- | --- |
| Inloggen, Overal uitloggen, vergrendeling | ✓ originele code |
| Overzicht, Insights (bronnen, periode), Accounts | ✓ |
| Delen: Gedeelde Pasrs en Tijdelijk gedeeld (kerncijfers, kaart Delen, Insights-reeksen, per account) | ✓ (ook in web-beheer en PasrBeheer build 4) |
| iOS en Android: actieve toestellen per platform, installaties, versies, accounts per platform, Google en Apple Wallet-passen (actie `platforms`) | ✓ (build 60; ook in web-beheer en PasrBeheer build 14) |
| Android-push: Bericht sturen met ontvangers per platform (iOS/Android), Push aan per platform in de inzichten | ✓ (build 61; ook in web-beheer en PasrBeheer build 15) |
| Bericht sturen aan iedereen met meldingen aan (Pasr, Pasr Zakelijk of beide), Alles/Apple/Android en optionele https-link | ✓ (build 62; ook in web-beheer en PasrBeheer build 16) |
| Pasr: link en QR-code van een stempelkaart in de vorm `https://pasr.nl/zakelijk/kaart/<id>/` (eigen pagina met de kaart als OG-afbeelding; oude `#<id>` blijft werken) | ✓ (build 63; ook in web-beheer en PasrBeheer build 17) |
| Winkels: aanvragen, website opzoeken, kaart maken, publiceren zonder update met push, afwijzen, offline halen | ✓ (ook in web-beheer en PasrBeheer build 5) |
| Nieuwe indeling: Vandaag (aandacht nodig), Mensen, twee postvakken (Support en Ondernemers), Cijfers, Meer; zijbalk op iPad/Mac, vijf tabs op iPhone | ✓ (build 81; ook in web-beheer en PasrBeheer build 30) |
| Open als ondernemer: het Zakelijk-dashboard van een zaak openen namens de eigenaar (eenmalige sleutel, logboek) | ✓ (build 82; ook in web-beheer en PasrBeheer build 31; vraagt de server-actie `business_impersonate`) |
| Review-account voor Apple App Review maken (voorbeeldkaarten en gedeelde Pasr, wachtwoord niet bewaard) | ✓ (ook in web-beheer en PasrBeheer build 6) |
| Saldo-pagina's per winkel voor de knop Saldo checken (ook winkels in de app) | ✓ (ook in web-beheer en PasrBeheer build 7) |
| Gids per winkel bewerken (cadeaubon-gids bij cadeaukaarten, programmagids bij klantenkaarten) | ✓ (ook in web-beheer en PasrBeheer build 10) |
| Kaartontwerp van cadeaukaarten (foto of bestand, bijsnijden tot 640 x 404, Geen ontwerp) | ✓ (ook in web-beheer en PasrBeheer build 10) |
| Winkellijst met 400+ winkels: zoeken, telling klantenkaarten/cadeaukaarten, cover-miniatuur, logo's pas laden in beeld | ✓ (ook in web-beheer en PasrBeheer build 10) |
| Berichten: gericht pushbericht aan gebruikers met de opt-in Nieuws over mijn kaarten (doelgroep, voorbeeld, ontvangers, geschiedenis) | ✓ (ook in web-beheer en PasrBeheer build 11) |
| Ondernemers (pasr.nl/zakelijk): goedkeuren, blokkeren, stempelkaarten met leden en stempels; push bij nieuwe ondernemer | ✓ (ook in web-beheer en PasrBeheer build 11) |
| Ondernemers › details: instellingen (afkoeltijd, max per scan, vindbaar in Pasr, adres), stats per dag, medewerkers intrekken, log | ✓ (ook in web-beheer en PasrBeheer build 12) |
| Ondernemers aanmaken en bewerken (eigenaar via account of eigenaarslink, of zonder eigenaar), stempelkaarten aanmaken/bewerken/publiceren/verwijderen met live voorbeeld, Huisstijl ophalen, QR, link en flyer, testklant voor de App Review | ✓ (ook in web-beheer en PasrBeheer build 13) |
| Accounts: E-mail bevestigen (onbevestigd account, bijv. review-adres); bij Nieuwe ondernemer onbevestigd account bevestigen en eigenaar maken | ✓ (ook in web-beheer en PasrBeheer build 13) |
| Ondernemers › Acties › gezamenlijke actie: Uitnodigingen en deelnemers (status, minimum, open voor de eigen plaats), uitnodiging intrekken, deelnemer verwijderen; mail en push naar de zaak (acties `community_detail`, `community_revoke`, `community_remove`) | ✓ (build 69; ook in web-beheer en PasrBeheer build 22) |
| Ondernemers › Details › Tickets en klantenkaarten: gratis events met aangemeld/binnen/wachtlijst/afgemeld, event afgelasten (mail en push naar elke aanmelding), klantenkaart met barcode archiveren (acties `tk_business`, `event_cancel`, `member_card_archive`) | ✓ (build 72; ook in web-beheer en PasrBeheer build 24) |
| Mail: handtekening Team Pasr / Team Pasr Zakelijk onder elke mail (Nieuwe mail, Antwoord, Nieuwsbrief): schakelaar standaard aan, naam volgt het merk, voorbeeld en bevestiging tonen hem (veld `signature` bij `mail_compose`, `mail_thread_reply`, `mail_test`, `mail_preview`, `mail_campaign_send`) | ✓ (build 79; ook in web-beheer en PasrBeheer build 28) |
| Ondernemers › Details › Gevaarlijke zone › Verwijderen…: zaak en alles eraan definitief weghalen na een vinkje en het overtypen van de zaaknaam, met aantallen vooraf; mails in Pasr Zakelijk aan de eigenaar (schakelaar) en aan de deelnemers van geannuleerde gezamenlijke acties, mislukte mails direct zichtbaar; klanten zien de stempelkaart bij het volgende verversen verdwijnen (acties `business_delete_preview`, `business_delete`) | ✓ (build 79; ook in web-beheer en PasrBeheer build 28) |
| **Mail** (nieuw tabblad, acties `mail_*`; ook in PasrBeheer build 25 en het web-beheer): Inbox met mails als tickets (filter, zoeken, ongelezen, gesprek, antwoord met CC/BCC, bijlagen, interne notitie, status en prioriteit, Nu ophalen), Nieuwe mail (Aan, CC en BCC altijd zichtbaar met meerdere adressen, teller en controle; merk Pasr of Pasr Zakelijk; Markdown met werkbalk; bijlagen tot 20 MB; live voorbeeld; testmail) en Nieuwsbrief naar gebruikers of ondernemers (aantal, voorbeeld, testmail, bevestiging, overzicht, annuleren); badge met ongelezen mails | ✓ (build 73; vergt de server met `mail_*`) |
| **Mail: Verzonden, 20 MB en pushmelding** (server `thread_list` met `box`, ook in PasrBeheer build 26 en het web-beheer): Verzonden naast Inbox met aan, aantal cc/bcc, bijlagen en het verzonden bericht (BCC alleen als aantal); beantwoord-markering in de Inbox; bijlagen samen 20 MB; schakelaar Nieuwe mail in Instellingen › Pushmeldingen (soort `mail_ticket`, voorkeur `mail`), een tik opent Pasr › Mail | ✓ (build 76; de server moet voorkeur `mail` kennen vóór de apps) |
| Gids: verjaardagsvoordeel per winkel | ✓ (ook in web-beheer en PasrBeheer build 11) |
| Beheer-pushmeldingen (soorten, testmelding, uitleg na inloggen) | ✓ originele registratie; ontvangen na `server/patches` |
| Instellingen met MoreAppsCard | ✓ |
| Deeplinks `pasrbeheer://…` | ✓ |
| Mac (native) | Mac-app van LRbeheer (Catalyst) |

### P2000Beheer → A-Alerts (P2000 Apeldoorn)

| Onderdeel | In LRbeheer |
| --- | --- |
| Inloggen, Face ID-vergrendeling | ✓ originele code |
| Dashboard (status, Apple-login, bezoekers, actief, platforms, versies, meldingen, top) | ✓ |
| Meldingen, Push (versturen per plaats, geschiedenis), Teksten (app- en webteksten, changelog) | ✓ |
| Instellingen, pushmeldingen van de feed (storing/hersteld, test) | ✓ originele registratie; ontvangen na `server/patches` |
| **A-Alerts** (nieuw, ook in P2000Beheer en het web-beheer): omgeving heet A-Alerts met het nieuwe icoon | ✓ |
| Waarschuwingen: NL-Alert, Burgernet en KNMI zoeken/filteren, verbergen, handmatig beëindigen | ✓ (`/v1/beheer/waarschuwingen`) |
| Dashboard: status van NL-Alert, Burgernet, KNMI en adsb.lol; helikopters in de lucht | ✓ |
| Dashboard: notificatieprofielen (toestellen, verdeling, tijden, waarschuwingen, populairste plaatsen) | ✓ |
| Pushmelding bij afwijkingen (schakelaar *Storingen en afwijkingen*): elk onderdeel van de statuspagina dat 3 minuten afwijkt, push-wachtrij die achterloopt, lange stilte zonder meldingen, en weer als het normaal is (vervangt de feed- en bronmeldingen) | ✓ (ook P2000Beheer; na deploy van de worker) |
| **Status** (nieuw tabblad): onderdelen van a-alerts.nl/status met uptime en ruwe fout, afwijkingen, storingen en gepland onderhoud plaatsen/bijwerken/afronden/verwijderen | ✓ (ook P2000Beheer en web-beheer; `/v1/beheer/status`) |
| **Bronnen** (nieuw tabblad, api.a-alerts.nl): elke bron van de eigen server met staat en laatste ophaalronde, de MySQL-database met tabellen, en de dekking van de P2000-velden van de laatste 24 uur (capcodes, prioriteit, dienst, plaats, regio, straat, plek, opschaling) plus meldingen per uur; dashboard toont P2000 via de Koyeb-stream | ✓ (ook P2000Beheer en web-beheer; `GET /v1/beheer/bronnen`) |
| Teksten: cookieverklaring (nieuw, naast privacy, voorwaarden, disclaimer en changelog); links naar a-alerts.nl | ✓ (ook P2000Beheer en web-beheer) |
| Teksten: **Hulp en veelgestelde vragen** (nieuw): hulppagina in de apps (Instellingen) | ✓ (ook P2000Beheer en web-beheer; `/v1/content/hulp`) |
| **Gemelde fouten** (nieuw): meldingen die gebruikers via "Klopt deze melding niet?" als onjuist aangeven (reden, toelichting, juiste plek); afhandelen, heropenen, verwijderen of de melding bewerken; beheer-push bij een nieuwe melding | ✓ (ook P2000Beheer en web-beheer; `/v1/beheer/feedback`) |
| **Toestel zoeken** (nieuw): een gebruiker opzoeken met het toestel-ID uit de app (Instellingen, onder Disclaimer): toestel, appversie, pushregistratie en -instellingen; testmelding naar dat toestel | ✓ (ook P2000Beheer en web-beheer; `/v1/beheer/toestel/:code`) |
| A-Alerts: **AMBER Alert en Vermist Kind Alert** (nieuw): eigen bronnen in de waarschuwingenlijst, filter en cijfers per bron; status van de Burgernet-bron; aantal toestellen dat ze wil ontvangen | ✓ (ook P2000Beheer en web-beheer) |
| A-Alerts: **Geplande pushberichten** (nieuw, Push › Gepland): een pushbericht voor iedereen (Apple en Android) op een vast moment, eenmalig of elk jaar, met Engelse tekst en `{jaar}`; de nieuwjaarswens (1 januari 00:00) staat er standaard in | ✓ (ook P2000Beheer en web-beheer; `/v1/beheer/push/gepland`) |
| A-Alerts: **Nieuws** (nieuw): politieberichten, weerartikelen en liveblogs; verbergen, eigen afbeelding, liveblog aanvullen met tekst, foto en link (met pushmelding), eigen berichten wijzigen of verwijderen, standaardafbeeldingen per onderwerp voor politieberichten; bij de bronnen ook **Verkeer (NDW, Koyeb)** met storingsmelding; **Widgets**: iframe- en scriptcode van de live kaart en Verkeer nu kopiëren, ingesloten sites met weergaven, site blokkeren; per weerartikel, Burgernet, AMBER Alert, NL-Alert en Vermist Kind de schakelaar **Liveblog** (standaard uit: label en LIVEBLOG op de afbeelding) | ✓ (ook P2000Beheer en web-beheer; `/v1/beheer/nieuws`) |
| **Alle toestellen** (nieuw, LRbeheer build 118, ook in P2000Beheer build 22 en het web-beheer): lijst van alle toestel-ID's met platform (symbool), OS-versie, model, appversie en build, push aan/uit en laatst gezien; zoeken op code, model of platform, filter *Alleen landelijk*, meer laden, code kopiëren; per toestel de schakelaar **Heel Nederland** (landelijke toegang tot alle P2000-meldingen, optimistisch met foutmelding) | ✓ (ook P2000Beheer en web-beheer; `GET /v1/beheer/toestellen`, `POST /v1/beheer/toestellen/landelijk`) |
| Dashboard: **Android-app** – APK-downloads van a-alerts.nl (totaal, 30 dagen, vandaag, per dag, per versie), Android-installaties en push-toestellen; status Firebase-push | ✓ (ook P2000Beheer en web-beheer; `/v1/beheer/downloads`) |
| **Databronnen** (nieuw, LRbeheer build 119, A-Alerts 2.1.1, ook in het web-beheer): alle officiële bronnen van statistieken en actuele informatie per categorie (P2000, politie, brandweer, ambulance, helikopters, hulpdienstlocaties, veiligheidsregio's) met naam, icoon, URL, type koppeling, actief, status, laatste/geslaagde/volgende synchronisatie, duur, records geïmporteerd/gewijzigd, nieuwste/oudste periode, fouten, licentie en bronvermelding; per bron nu synchroniseren, aan/uit, interval, historische import, verbinding testen, API-response en foutlogs bekijken, functies en app-onderdelen aan/uit, verbergen in de apps, notificaties; CSV/Excel-import met validatie vooraf (bestandskiezer, resultaat met fouten, waarschuwingen en voorbeeld, daarna importeren) en importgeschiedenis; "wacht op publicatie" is geen storing | ✓ (web-beheer ook; `/v1/admin/sources`, `/v1/admin/import`, `/v1/admin/imports`; nog niet in de losse P2000Beheer-app) |
| Mac (native) | Mac-app van LRbeheer (Catalyst) |

### lrvdlinden.app/beheer → LRvdLinden (nieuw, native)

Alles van `site/beheer.html`, met dezelfde endpoints (`apps.json`, `publish.php`, `store-refresh.php`, `store-log.php`,
`translate.php`) en dezelfde inlog:

- **Nieuwe app**: handmatig, of automatisch vanaf een App Store-, Homey App Store-, TestFlight- of website-link
  (store-refresh.php met modus *toevoegen*; de store-check vult naam, icoon, teksten NL+EN, versies en beoordelingen in),
  met de keuze *Alleen Nederlands* (dan geen Engelse teksten);
- promo-banners komen automatisch uit de content-repo (Content-sync), behalve als je zelf een banner uploadt;
- lijst per sectie (iOS & andere platformen / Homey) met icoon, ★ voor *Nieuw en onderweg*, NL voor *Alleen Nederlands*
  en status; zoeken;
- bewerken: naam, ID, sectie, categorie (24), status, *Tonen in Nieuw en onderweg*, *Alleen Nederlands* (niet op de
  Engelse versie van de site), platformen (+ eigen apparaat), icoon
  (pad of uploaden), ondertitel/omschrijving/label NL+EN, promo-banner per taal (uploaden/verwijderen, bovenregel, titel,
  tekst), links (App Store, TestFlight, Android, Windows, web-app, website, Homey), bundle-id, beoordeling, reviews, grootte, talen,
  versiegeschiedenis (toevoegen bovenaan, bewerken, verwijderen), hoger/lager, verwijderen, JSON van de app;
- **Vertaal NL → EN** (met *overschrijven*), **Publiceren** (direct live + commit, zelfde commitbericht),
  **Nieuwe apps ophalen** / **Apps bijwerken** (workflow starten, voortgang, daarna samenvoegen met je concept),
  **Logboek** (filters, runs per dag, wijzigingen, gecontroleerde apps, lopende/mislukte runs),
  **Berichten** (contactformulier van lrvdlinden.app/contact en het postvak via `inbox.php`: gesprekken met filter,
  lezen, antwoorden via SMTP, **nieuw bericht** aan elk adres (eigen gesprek, ⌘N; ook in het web-beheer), afhandelen/heropenen;
  pushmelding bij een nieuw formulierbericht),
  **Bestand openen**, **Kopieer JSON**, **Download apps.json**, **Wijzigingen weggooien**;
- concept blijft bewaard tot je publiceert, en wordt net als in de browser samengevoegd als de site intussen wijzigde.

De volgorde van velden en onbekende velden in `apps.json` blijven precies staan.

### pixelforges.nl/beheer → PixelForges (nieuw, native)

Alles van `site/beheer.html`, met dezelfde endpoints (`content.json`, `publish.php`, `fetch-meta.php`):

- **Algemeen**: contact & bedrijf, cijfers, hero, over ons (alinea's), cookies;
- **Pakketten, Werkwijze, Portfolio, Reviews, Waarden, Vragen**: toevoegen, bewerken (alle velden van het schema, ook
  lijsten, labels, aan/uit en afbeeldingen), omhoog/omlaag/slepen, dupliceren, verwijderen;
- **Nieuw project van een website** en **Opnieuw ophalen** (naam, omschrijving en afbeelding automatisch);
- **Publiceren** met commitbericht en controle (id's, namen, e-mailadres), **Download content.json**,
  **Server-versie laden**, concept dat bewaard blijft (*Toch mijn concept gebruiken* als de site intussen wijzigde).

Afbeeldingen worden op het toestel verkleind en als JPEG geüpload (iOS kan geen WebP schrijven; `publish.php` accepteert
webp, png en jpg).

### bekendr.lrvdlinden.app/beheer → Bekendr (nieuw, native)

Bekendr heeft geen eigen server. App en web-beheer (`website/beheer/` in LRvdLinden/app.lrvdlinden.bekendr) praten met
de centrale functie `lrbeheer` (acties `bekendr_login` en `bekendr_stats`; zie `server/README.md`).

| Onderdeel | In LRbeheer | Web-beheer |
| --- | --- | --- |
| Inloggen met de gedeelde beheer-inlog (token 12 uur), doet mee met *Eén inlog* | ✓ (sleutelhanger) | ✓ (alleen dit tabblad) |
| Downloads totaal en per apparaat: iPhone, iPad, Mac (App Store Connect, verkoopoverzichten) | ✓ | ✓ |
| Apple: eerste downloads, opnieuw gedownload, updates, laatste dag | ✓ | ✓ |
| Android: APK-downloads totaal en per release (GitHub Releases) | ✓ | ✓ |
| Grafiek downloads per dag (30 dagen), per platform gestapeld | ✓ (Swift Charts) | ✓ (SVG) |
| Feedback uit de app (reden: locatie, categorie, gemeente, link of anders, met toelichting): lijst, alleen nieuwe, afhandelen, heropenen, verwijderen, publicatie openen | ✓ (Downloads / Feedback) | ✓ |
| Pushmelding | nog niet (voorstel: melding bij nieuwe feedback en dagelijks overzicht van nieuwe downloads) | – |

### noodpakket.lrvdlinden.app/beheer → Noodpakket (nieuw, native)

App en web-beheer (`web/beheer/` in LRvdLinden/app.lrvdlinden.noodkoffer, door Léon zelf geüpload naar zijn hosting)
praten met de centrale functie `lrbeheer` (acties `noodpakket_*`; zie `server/README.md`) voor downloads en berichten.
De optionele accounts en gezinnen staan op de eigen Noodpakket-API (Cloudflare Worker in `server/` van die repo,
`https://noodpakket-api.noodpakket.workers.dev`); het beheer logt daar met dezelfde beheer-inlog in via `/admin/login`
en leest `/admin/stats`.

| Onderdeel | In LRbeheer | Web-beheer |
| --- | --- | --- |
| Inloggen met de gedeelde beheer-inlog (token 12 uur), doet mee met *Eén inlog* | ✓ (sleutelhanger) | ✓ (alleen dit tabblad) |
| Downloads totaal en per apparaat: iPhone, iPad (App Store Connect) en Android (APK in GitHub Releases, elke build op main) | ✓ | ✓ |
| Grafiek downloads per dag (30 dagen), per platform gestapeld | ✓ (Swift Charts) | ✓ (SVG) |
| Android: releases met downloads, nieuwste release gemarkeerd | ✓ | ✓ |
| Android-builds: status van de laatste runs van `android.yml` (wachtrij, bezig, gelukt, mislukt), met link | ✓ | ✓ |
| Ontvangers van berichten: iPhone/iPad, Android (actief 30 dagen), per taal | ✓ | ✓ |
| Bericht aan gebruikers: titel, tekst, link, apparaten (alle, iPhone/iPad, Android) en taal, met voorbeeld | ✓ | ✓ |
| Testbericht naar de eigen LRbeheer-apparaten | ✓ | ✓ |
| Verstuurde berichten met bereik (afgeleverd, mislukt, opgehaald door Android), intrekken, opnieuw gebruiken | ✓ | ✓ (intrekken) |
| Accounts en gezinnen: bevestigd/niet bevestigd, actief (30 dagen), gedeelde gezinnen en leden, open uitnodigingen, aanmeldingen, bots en APK-downloads via de site (30 dagen) | ✓ | ✓ |
| Pushmelding naar LRbeheer | nog niet (voorstel: melding bij een mislukte Android-build en bij een nieuwe release) | – |

### pairr.lrvdlinden.app/beheer → Pairr (nieuw, native)

Pairr heeft geen eigen server en geen Android-versie. App en web-beheer (`web/beheer/` in LRvdLinden/app.lrvdlinden.pairr,
door Léon zelf geüpload naar zijn hosting) praten met de centrale functie `lrbeheer` (acties `pairr_login` en
`pairr_stats`; zie `server/README.md`).

| Onderdeel | In LRbeheer | Web-beheer |
| --- | --- | --- |
| Inloggen met de gedeelde beheer-inlog (token 12 uur), doet mee met *Eén inlog* | ✓ (sleutelhanger) | ✓ (alleen dit tabblad) |
| Downloads totaal en per apparaat: iPhone, iPad, Mac (App Store Connect, verkoopoverzichten) | ✓ | ✓ |
| Apple: eerste downloads, opnieuw gedownload, updates, laatste dag | ✓ | ✓ |
| Grafiek downloads per dag (30 dagen), per apparaat gestapeld | ✓ (Swift Charts) | ✓ (SVG) |
| Omzet: opbrengst na Apple (totaal, deze maand, verkochte exemplaren, per valuta) en grafiek per dag, omgerekend naar euro met de ECB-koers | ✓ | ✓ |
| Open meldingen van gebruikers (GitHub Issues): aantal, titel, datum, reacties, labels, openen op GitHub | ✓ | ✓ |
| Pushmelding naar LRbeheer | nog niet (voorstel: melding bij een nieuwe melding op GitHub en dagelijks overzicht van nieuwe downloads) | – |

### standr.lrvdlinden.app/beheer → Standr (nieuw, native)

Standr heeft geen eigen server. App en web-beheer (`web/beheer/` van de website, door Léon zelf geüpload naar zijn
hosting) praten met de centrale functie `lrbeheer` (acties `standr_login`, `standr_stats`, `standr_push_*`/`standr_send`, `standr_catalog_*` en `standr_account*`; de
website telt zelf met `standr_hit`; de Standr-apps melden zich met `standr_register` / `standr_messages`; zie `server/README.md`).

Daarnaast is er de losse app **StandrBeheer** (iPhone, iPad en Mac, bundle-id `app.lrvdlinden.standr.beheer`) in
`app.lrvdlinden.standr/beheer/apple/`, met dezelfde tabs Overzicht, Meldingen, Tarieven en Accounts, plus een eigen pushmelding bij een nieuw account: `StandrStore.swift` en `StandrViews.swift`
zijn overgenomen uit `LRbeheer/Environments/Standr/`. Een wijziging aan het Standr-beheer gaat in beide apps (en het web-beheer).

| Onderdeel | In LRbeheer | Web-beheer |
| --- | --- | --- |
| Inloggen met de gedeelde beheer-inlog (token 12 uur), doet mee met *Eén inlog* | ✓ (sleutelhanger) | ✓ (alleen dit tabblad) |
| Kerncijfers: bezoekers vandaag, 7, 30 en 365 dagen, paginaweergaven, APK-downloads, App Store (klikken of downloads) | ✓ | ✓ |
| Grafiek per dag in Homey Insights-stijl: bezoekers, weergaven, APK, App Store; Week, Maand, Kwartaal, Jaar; selectie | ✓ (Swift Charts) | ✓ (SVG) |
| Populairste pagina's en verwijzende sites (30 dagen) | ✓ | ✓ |
| Apparaten: telefoon, tablet, computer (unieke bezoekers, 30 dagen) | ✓ (ring) | ✓ |
| Android: versie, buildnummer, datum en grootte van de APK op de site (standr.json), downloads vandaag/7/30/365 | ✓ | ✓ |
| App Store Connect: downloads per apparaat en per dag (zodra Standr in de App Store staat) | ✓ | ✓ |
| Meldingen: iPhone/iPad met meldingen, actieve Android-installaties (30 d), versies in gebruik | ✓ (tab Meldingen) | ✓ (tab Meldingen) |
| Automatische update-melding aan gebruikers bij een nieuwe App Store-versie (Ready for Distribution) of een nieuwe APK, aan/uit per platform | ✓ | ✓ |
| Testmelding naar LRbeheer, handmatig bericht (alle apparaten, iPhone en iPad of Android), geschiedenis met ontvangers, intrekken | ✓ | ✓ |
| Tarieven: catalogus van het Standr-project (`standr_catalog`) per voorziening en jaar, tarief bewerken, leverancier toevoegen, jaar kopiëren, aan/uit (nooit verwijderen); eigen tarieven van gebruikers blijven staan | ✓ (tab Tarieven) | ✓ (tab Tarieven) |
| Accounts: totalen (alle, bevestigd, nieuw 7 d, geblokkeerd), zoeken op e-mail of voornaam, filter (alle, onbevestigd, geblokkeerd, actief 30 d), lijst met e-mail, voornaam, aangemaakt, bevestigd, laatst ingelogd, geblokkeerd en aantal meterstanden | ✓ (tab Accounts) | ✓ (tab Accounts) |
| Account: wachtwoord-reset sturen (mail met link; het beheer stelt nooit een wachtwoord in), blokkeren/deblokkeren (ban; open sessie stopt binnen een uur), verwijderen met het e-mailadres als bevestiging (alle gegevens gaan mee) | ✓ | ✓ |
| Pushmelding naar LRbeheer: *Nieuw Standr-account* (binnen ±5 minuten, zonder e-mailadres; schakelaar in Instellingen → Meldingen) | ✓ | – |

### 112heli.lrvdlinden.app/beheer → 112Heli (nieuw, native)

112Heli heeft een eigen Cloudflare-worker (`112heli-api.112heli.workers.dev`, map `worker/` in LRvdLinden/app.lrvdlinden.112heli).
App en web-beheer (`website/web/beheer/`, door Léon zelf geüpload) gebruiken dezelfde endpoints `/v1/beheer/*` met de
gedeelde beheer-inlog (`BEHEER_APP_USER` / `BEHEER_APP_PASSWORD`, door de worker-workflow op de worker gezet).

| Onderdeel | In LRbeheer | Web-beheer |
| --- | --- | --- |
| Inloggen met de gedeelde beheer-inlog (token 30 dagen), doet mee met *Eén inlog* | ✓ (sleutelhanger) | ✓ (alleen deze browser) |
| Overzicht: nu in de lucht, gezien in 24 uur, vluchten vandaag en 7 dagen, grote inzetten (en nu actief), apparaten met meldingen, eigen zones, Live Activities, bekende toestellen, open meldingen | ✓ | ✓ |
| Grafiek vluchten per dag (14 dagen) en nieuwe apparaten | ✓ (Swift Charts) | ✓ |
| Server: ophalen posities (goed/storing, laatste keer), APNs, Apple Kaarten, weerbeperking | ✓ | ✓ |
| Vluchten per soort (7 dagen), apparaten per platform en per versie | ✓ | ✓ |
| Toestellen: alle bekende toestellen met soort, type, registratie, roepnaam, laatst gezien, in de lucht en vluchten (30 dagen), zoeken, openen op de site | ✓ | ✓ |
| Meldingen uit de app (toestel klopt niet / ontbreekt): opgelost, bekeken, heropenen, verwijderen | ✓ | ✓ |
| Eigen pushbericht naar alle gebruikers of per soort toestel, met bereik vooraf en geschiedenis (verstuurd / bereik) | ✓ | ✓ |
| Pushlog: elke pushmelding van de laatste 7 dagen (opstijgen, landing, roepnaam, grote inzet, zone, pushbericht, testmelding) met het antwoord van Apple, en totalen van 24 uur | ✓ | ✓ |
| Downloads uit App Store Connect (verkoopoverzichten, door de worker elk uur opgehaald met `KEY_ID_`/`ISSUER_ID_APPSTORE_CONNECT`, `APPSTORE_CONNECT_P8`, `VENDOR_APPSTORE_CONNECT`): totaal, per apparaat (iPhone, iPad, Mac, Apple TV), opnieuw gedownload, updates en grafiek per dag (30 dagen) | ✓ (Swift Charts) | ✓ |
| Pushmelding naar LRbeheer | nog niet (voorstel: melding bij een nieuwe melding uit de app en bij een storing van het ophalen van posities > 10 min) | – |

### stats.lrvdlinden.app → Statistieken in elke omgeving (nieuw)

Eén centrale PHP-backend voor de App Store-, Android- en TestFlight-cijfers van al je apps: repo
**LRvdLinden/app.lrvdlinden.stats**, site **stats.lrvdlinden.app** (afgeleid van het Weekdot-beheer, zelfde API plus
`app=<id>`, zie `CONTRACT.md` daar). Eén App Store Connect-sleutel voor alle apps; de apps zelf hoeven niet bijgewerkt te
worden (alleen update-meldingen aan gebruikers en actieve Android-installaties hebben een aanmelding in de app nodig).

- Code: `LRbeheer/Environments/Shared/Stats/` (`StatsStore` per app, `StatsAuth` voor inlog en meldingen, `StatsApp.all`
  = zelfde lijst als `web/api/_lib/apps.php`). Een nieuwe app met beheer: in beide lijsten achteraan toevoegen.
- Ingehaakt: knop **Statistieken** (grafiek-icoon, ⌥⌘S) in de omgevingsbalk van elke omgeving met apps (Bingr, Tunr,
  Pasr + Pasr Zakelijk, A-Alerts, Bekendr, Noodpakket, Pairr, 112Heli, Standr; LRvdLinden = alle apps). Opent een blad
  met app-kiezer. Weekdot is zelf dat scherm (`WeekdotRoot` → `StatsSection(env: .weekdot)`).
- Inlog: gedeelde beheer-inlog, één token (30 dagen) voor alle apps; doet mee met *Eén inlog* (via de regel van Weekdot).
- Meldingen: één registratie (`/beheer/push/register`, topic `app.lrvdlinden.lrbeheer`) met schakelaars per soort en per
  app. Payload `{lrenv, app, stats, kind, url}`: een tik opent de omgeving en het juiste onderdeel van die app.

| Onderdeel (per app) | In LRbeheer | Web-beheer (stats.lrvdlinden.app) |
| --- | --- | --- |
| Downloads per platform, per dag, per versie en land (App Store Connect), updates, opnieuw gedownload | ✓ | ✓ |
| Live versie per platform, update-meldingen aan gebruikers (zodra de app zich aanmeldt) | ✓ | ✓ |
| Reviews met sterren per land, antwoorden en verwijderen | ✓ | ✓ |
| TestFlight-feedback en crashlogs, builds (verloopt over), testers en groepen | ✓ | ✓ |
| Android-versie, minimumversie, actieve installaties (apps met Android) | ✓ | ✓ |
| Weekoverzicht (maandag 08:00, alle apps in één melding) en CSV-export | ✓ | ✓ |
| Meldingen voor de beheerder per soort en per app | ✓ (Meer → Meldingen) | ✓ |

### Weekdot (nu via stats.lrvdlinden.app)

Weekdot gebruikt sinds deze build stats.lrvdlinden.app (app `weekdot`) in plaats van beheer.weekdot.com. Hieronder wat
het Weekdot-beheer had; alles staat nu ook voor de andere apps in de tabel hierboven.

| Onderdeel | In LRbeheer | Web-beheer |
| --- | --- | --- |
| Inloggen met de gedeelde beheer-inlog (token 30 dagen), doet mee met *Eén inlog* | ✓ (sleutelhanger) | ✓ (alleen deze browser) |
| Downloads per platform: iPhone, iPad, Mac, Apple Watch (App Store Connect, Sales & Trends) en Android (downloadkliks op weekdot.com); periode 7/30/90/365 dagen | ✓ | ✓ |
| Grafiek downloads per dag, per platform gestapeld; updates en opnieuw gedownload | ✓ (Swift Charts) | ✓ (SVG) |
| Apple per versie en per land | ✓ | ✓ |
| Android: actieve installaties per dag per versie, per versie actief 7/30 dagen en totaal (`/api/ping`) | ✓ | ✓ |
| Huidige Android-versie bekijken/zetten (versionName, versionCode, URL, notities NL/EN) of android.json van weekdot.com volgen (`/api/android/latest`) | ✓ | ✓ (+ size en sha256) |
| Website: downloadkliks per platform, per dag en per pagina/taal (`/api/track`) | ✓ | ✓ |
| Update-meldingen Apple: live versie per platform (iOS en macOS apart), laatst gemeld, wacht op versturen, schakelaar automatisch, nu controleren, handmatig versturen, apparaten, testmelding, antwoord van Apple | ✓ | ✓ |
| Status: APNs, App Store Connect, laatste ophaalronde, laatste dag van App Store Connect | deels (in Updates) | ✓ |
| Overstap naar de nieuwste versie: aandeel actieve apparaten (30 dagen) op de nieuwste versie voor iPhone/iPad, Mac en Android; actieve Apple-apparaten per versie (7/30 dagen) | ✓ | ✓ |
| Aflevering van update-meldingen (90 dagen): gelukt, mislukt met reden, uitgeschakeld, dode tokens na 30 dagen opgeruimd | ✓ | ✓ |
| TestFlight-feedback en crashes (App Store Connect): screenshots, apparaat, build, e-mail, crashlog, afvinken als afgehandeld | ✓ | ✓ |
| Reviews: sterren per land (nl, be, us, gb, de), verdeling, reviews met antwoord geven, wijzigen of verwijderen | ✓ | ✓ |
| TestFlight: builds met verloopdatum (waarschuwing 7 dagen vooraf), testers en groepen met openbare link | ✓ | ✓ |
| Android: minimumversie met dringende tekst (dagelijkse melding in de app) en eigen notities per build | ✓ | ✓ |
| Website: paginaweergaven zonder cookies per dag en pagina, conversie naar downloadklik, verwijzers en talen | ✓ | ✓ |
| Weekoverzicht (maandag 08:00, melding en optioneel e-mail via `REPORT_EMAIL`) en CSV-export (per dag, App Store Connect, Android, pagina's, reviews, feedback) | ✓ (delen) | ✓ (download) |
| Homey-wekker: stille push elk uur naar apparaten met Homey, plus directe pushes op verzoek van de Weekdot-app op Homey (`/api/homey/wake`, aantal vandaag) | ✓ | ✓ |
| Meldingen voor de beheerder (eigen APNs van beheer.weekdot.com, `lrenv: weekdot`): feedback, review, live, android, error, report; per soort aan/uit en testmelding | ✓ (Meer → Meldingen) | ✓ (Status: laatste meldingen) |

## Standaarden van LRvdLinden-apps

- Huisstijl van lrvdlinden.app: accent #2747E8 / #8A9DFF, ink #121726, LR-logo, kaarten met radius 22.
- Instellingen: LRbeheer-instellingen → Omgevingen → Weergave (Automatisch/Licht/Donker; Bingr, Tunr en Pasr blijven
  donker zoals hun originelen) → links (privacy, lrvdlinden.app, wat is nieuw, doneer) → **Ontdekken** met `MoreAppsCard`
  → `AppInfoFooter` (icoon, versie + build, © jaar).
- Review-prompt: eerst 4 uur na het eerste gebruik, daarna hoogstens eens per week, 4 seconden na openen, nooit tijdens de
  splash, vergrendeld of in een blad.
- Teksten in `Localizable.xcstrings` en `InfoPlist.xcstrings` (nl + en); `PrivacyInfo.xcprivacy` in app en widgets.
- Geheimen alleen in de sleutelhanger (inlog van de sites) of op de server; geen sleutels in de app of in deze repo.

## Controle

| Punt | Hoe gecontroleerd |
| --- | --- |
| Alle omgevingen toegankelijk | overzicht + kiezer; elke omgeving heeft een root-view (`BeheerEnvironment.rootView`) |
| Wisselen | `AppModel.switchTo`; sessies leven zo lang als de app, wisselen logt niet uit |
| Alle bestaande functies overgenomen | 102 Swift-bestanden van de vier apps letterlijk overgenomen (`Modules/IMPORT.json`); vergelijking hierboven |
| API-koppelingen en inlog | ongewijzigde code; LRvdLinden/PixelForges via dezelfde PHP-endpoints als beheer.html |
| Push van alle omgevingen | token naar alle vier systemen; centrale functie getest (`logic_test.ts`, 9 tests); patches met `git apply --check` |
| Push naar juiste omgeving | `AppModel.handleNotification` (`lrenv` of URL-schema) |
| Geen webbeheer aangepast | er is buiten `/beheer` niets gewijzigd in deze repo, en niets in de andere repo's |
| Zelfstandig te bouwen | Xcode-project zonder externe pakketten; syntaxis van alle Swift-bestanden gecontroleerd; **eerste build in Xcode nog te doen** |

## Nog te doen door jou

1. Openen en bouwen in Xcode (zie boven); compileerfouten doorsturen als die er zijn.
2. Pushmeldingen aan de serverkant: `server/README.md` (centrale functie deployen, patches toepassen).
3. Optioneel: privacy- en support-URL in Instellingen controleren (nu https://lrvdlinden.app/privacy.html en https://lrvdlinden.app).

### BackupTools (via stats.lrvdlinden.app, nieuw)

BackupTools gebruikt in LRbeheer dezelfde statistieken als Weekdot (`StatsSection(env: .backuptools)`, app-id `backuptools`
in `web/api/_lib/apps.php` van LRvdLinden/app.lrvdlinden.stats). Het web-beheer staat op backuptools.lrvdlinden.app/beheer
(map `website/beheer/` in LRvdLinden/app.lrvdlinden.backuptools, door Léon zelf geüpload).

| Onderdeel | In LRbeheer | Web-beheer |
| --- | --- | --- |
| Statistieken: App Store, Android, website, updates, TestFlight-feedback, reviews, TestFlight en weekoverzicht | ✓ | ✓ (stats.lrvdlinden.app/#backuptools) |
| Update-melding handmatig versturen naar iPhone/iPad en Mac (eigen versie en build, alleen oudere versies) | – | ✓ (backuptools.lrvdlinden.app/beheer) |

### Laadvrij (stats.lrvdlinden.app en laadvrij.lrvdlinden.app/beheer)

Vier onderdelen (`LRbeheer/Environments/Laadvrij/`): **Statistieken** via stats.lrvdlinden.app, net als Weekdot
(`StatsSection(env: .laadvrij)`, app-id `laadvrij` in `web/api/_lib/apps.php` van LRvdLinden/app.lrvdlinden.stats), en
**Bronnen**, **Navigatie** en **Paal** via `laadvrij.lrvdlinden.app/beheer/api` (map `website/beheer/` in
LRvdLinden/app.lrvdlinden.laadvrij, door Léon zelf geüpload; afspraak in `docs/beheer-navigatie.md` daar). Twee sessies, één
inlog: is de ene server niet bereikbaar, dan werkt de andere door. Kent de server de nieuwe routes nog niet, dan staat er
"Upload eerst de nieuwe website van Laadvrij".

| Functie | LRbeheer | Web |
| --- | --- | --- |
| Statistieken: App Store, Android, website, updates, TestFlight-feedback, reviews, TestFlight en weekoverzicht | ✓ | ✓ (stats.lrvdlinden.app/#laadvrij) |
| Bronnen: status, daglimieten, schakelaars per functie, waarschuwen aan/uit | ✓ | ✓ (laadvrij.lrvdlinden.app/beheer) |
| Navigatie: grafieken per dag, mislukte verzoeken, meldingen op de kaart, wissen, melders blokkeren en deblokkeren | ✓ | ✓ |
| Paal opzoeken: status, aansluitingen met prijs, volgers, storingen, drukte per uur | ✓ | ✓ |
| Pushmelding bij een storing (tik opent Bronnen) | ✓ | – (schakelaar wel) |
| Laadpalen: gevolgde palen, verstuurde laadpaalmeldingen, laatste controle en tarieven | – | ✓ |

Pushmeldingen: LRbeheer meldt het toestel aan met `POST /beheer/push/register` en zet daar de soorten uit die
stats.lrvdlinden.app al stuurt, zodat er geen dubbele meldingen komen. Links: `lrbeheer://laadvrij/bronnen`, `/navigatie`, `/paal` en
`laadvrij.lrvdlinden.app/beheer/#bronnen`.

### Routevrij (stats.lrvdlinden.app, laadvrij.lrvdlinden.app en routevrij.lrvdlinden.app/beheer)

Drie onderdelen (`LRbeheer/Environments/Routevrij/`): **Statistieken** (app-id `routevrij`), **Navigatie** en **Bronnen**.
Routevrij heeft geen eigen server; de schermen, sessie en store van Laadvrij worden gebruikt met `navigationApp = .routevrij`.
Een aanpassing in `Environments/Laadvrij/` raakt dus beide. Toon bij Routevrij geen codes van melders, toestellen of routes.

| Functie | LRbeheer | Web |
| --- | --- | --- |
| Statistieken: App Store, Android, website met taal en soort toestel, TestFlight, reviews en weekoverzicht | ✓ | ✓ (routevrij.lrvdlinden.app/beheer en stats.lrvdlinden.app/#routevrij) |
| Navigatie: routes per dag (alleen Routevrij), mislukte verzoeken, meldingen op de kaart, wissen, melders blokkeren | ✓ | ✓ |
| Bronnen: status, daglimieten, schakelaars (ook voor Laadvrij), waarschuwingen | ✓ | ✓ |

Links: `lrbeheer://routevrij/navigatie`, `/bronnen` en `routevrij.lrvdlinden.app/beheer/#navigatie`.

### Hectometerpaal (stats.lrvdlinden.app en hectometerpaal.lrvdlinden.app/beheer)

Drie onderdelen (`LRbeheer/Environments/Hectometerpaal/`). De app heet Paalvinder, het app-id in stats is `hectometerpaal`.

| Functie | LRbeheer | Web |
| --- | --- | --- |
| Statistieken: App Store, Android, TestFlight, reviews en weekoverzicht | ✓ | ✓ (stats.lrvdlinden.app/#hectometerpaal) |
| Meldingen: toestellen, versies, gevolgde wegen, noodrem, bericht sturen, verzonden | ✓ | ✓ |
| Website: bezoek, wegen, palen, knoppen, bronnen verversen | ✓ | ✓ |

Links: `lrbeheer://hectometerpaal/push`, `/site` en `hectometerpaal.lrvdlinden.app/beheer/#push`.

### WeerZo (stats.lrvdlinden.app en weerzo.lrvdlinden.app/beheer)

Vier onderdelen (`LRbeheer/Environments/Weerzo/`). Weer-apps voor iPhone, iPad, Mac, Apple Watch en Android; het app-id in stats is `weerzo`.

| Functie | LRbeheer | Web |
| --- | --- | --- |
| Statistieken: App Store, Android, TestFlight, reviews en weekoverzicht | ✓ | ✓ (stats.lrvdlinden.app/#weerzo) |
| Meldingen: toestellen (Apple, Android, Firebase), alarmen per soort (regen, onweer, KNMI, krabben), talen, versies, gevolgde plaatsen, noodrem, bericht sturen per platform en taal, verzonden | ✓ | ✓ |
| Website: bezoek, pagina's, plaatsen, knoppen, apparaat, API-gebruik | ✓ (totalen en lijsten) | ✓ (ook grafiek per dag) |
| Bronnen: Open-Meteo, Weerlive, KNMI, radar, luchtkwaliteit; KNMI-stand; verversen | ✓ | ✓ |
| Instellingen op de server: APNs, Firebase, Weerlive-sleutel, minuuttaak | ✓ | ✓ |

Links: `lrbeheer://weerzo/push`, `/site`, `/bronnen` en `weerzo.lrvdlinden.app/beheer/#push`.
