# LRbeheer – serverkant van de pushmeldingen

LRbeheer is één app (bundle-id `app.lrvdlinden.lrbeheer`) voor zes beheeromgevingen. Voor pushmeldingen zijn er twee
soorten:

| Omgeving | Pushsysteem | Wat er nodig is |
| --- | --- | --- |
| Bingr | bestaand (functie `push`, cron in iptv-ios-appletv; testmelding in `admin` van bingr-beheer) | patch `patches/iptv-ios-appletv.patch` + `patches/bingr-beheer.patch` |
| Pasr | bestaand (functie `admin` van app.lrvdlinden.pasr) | patch `patches/app.lrvdlinden.pasr.patch` |
| P2000 Apeldoorn | bestaand (worker van p2000-apeldoorn) | patch `patches/p2000-apeldoorn.patch` |
| LRvdLinden | **nieuw**, centrale functie `lrbeheer` | deploy van `supabase/functions/lrbeheer` + `schema.sql` |
| PixelForges | **nieuw**, centrale functie `lrbeheer` | idem |
| Tunr | **nieuw** (TunrBeheer had nog geen push), centrale functie `lrbeheer` | idem |

## Onderzoek: het pushsysteem van TunrBeheer hergebruiken

TunrBeheer had nog **geen** pushmeldingen (geen APNs-registratie in de app, geen pushcode in `supabase/functions`).
Wat wel herbruikbaar is en hergebruikt wordt:

- het **Supabase-project van Tunr** als plek voor de centrale functie (dezelfde manier van deployen als `admin`, `ping` en
  `presskit`, met de Supabase CLI en function-secrets);
- de **beheer-inlog van TunrBeheer**: LRbeheer meldt zich bij de centrale functie aan met het Tunr-beheertoken. De functie
  controleert het met dezelfde sleutel (`TUNR_TOKEN_SECRET`) en dezelfde tokenversie (`admin_token_state`) als `admin`,
  dus *Overal uitloggen* in Tunr meldt ook de centrale meldingen af. Er komt geen nieuw wachtwoord bij en er staat
  niets geheims in de app.

Het patroon (registratie per apparaat met schakelaars per soort, testmelding, ongeldige tokens opruimen, providertoken
per 30 minuten) is overgenomen van BingrBeheer/PasrBeheer, zodat alle beheerpush hetzelfde werkt.

## Waarom de bestaande backends een kleine patch nodig hebben

APNs stuurt een melding alleen af als het *topic* (bundle-id) bij het token hoort. De backends van Bingr, Pasr en P2000
sturen nu met het topic van hun eigen beheerapp (`nl.lrvdlinden.bingr.beheer`, `nl.lrvdlinden.pasr.beheer`,
`nl.lrvdlinden.p2000beheer`). LRbeheer registreert zich bij die backends met precies dezelfde, bestaande acties
(`admin_push_register`, `push_register`, `POST /v1/beheer/devices`), maar zijn token hoort bij `app.lrvdlinden.lrbeheer`.

De patches doen alleen dit: antwoordt APNs `DeviceTokenNotForTopic`, dan **nog één keer** met het topic van LRbeheer
(en het veld `lrenv`, zodat LRbeheer bij een tik de juiste omgeving opent). Tokens van de oude beheerapps gaan precies
zoals nu; er is geen schemawijziging, geen nieuwe tabel en niets aan de websites. Het topic is te overschrijven met het
function-secret / de variabele `LRBEHEER_APNS_TOPIC`.

> Zonder deze patches werken alle functies van Bingr, Pasr en P2000 in LRbeheer gewoon, maar komen hun pushmeldingen
> niet op LRbeheer binnen (wel nog op de losse beheerapps). Met de huidige code zou een backend het LRbeheer-token
> bovendien als ongeldig opruimen.

Toepassen (in elke repo, daarna de gewone deploy-workflow):

```sh
git -C iptv-ios-appletv   apply ../app.lrvdlinden/beheer/server/patches/iptv-ios-appletv.patch
git -C bingr-beheer       apply ../app.lrvdlinden/beheer/server/patches/bingr-beheer.patch
git -C app.lrvdlinden.pasr apply ../app.lrvdlinden/beheer/server/patches/app.lrvdlinden.pasr.patch
git -C p2000-apeldoorn    apply ../app.lrvdlinden/beheer/server/patches/p2000-apeldoorn.patch
```

De patches zijn gecontroleerd met `git apply --check` tegen de huidige `main` van elke repo (6 november 2026).
Ze zijn **niet** toegepast of gedeployd: dat raakt productie en is jouw beslissing.

## De centrale functie `lrbeheer` installeren (Supabase-project van Tunr)

1. **Schema**: voer `supabase/schema.sql` uit (SQL Editor of Management API). Alleen nieuwe tabellen `lrbeheer_*`.
2. **Snelste weg: de workflow** *LRbeheer push* (`github/lrbeheer-push.yml`, staat in **LRvdLinden/app.lrvdlinden.secrets**),
   met de hand starten. Die zet de APNs-sleutel, de beheer-inlog en de App Store Connect-sleutel als secrets
   `LRBEHEER_*` in **LRvdLinden/tunr-beheer** en start daar de workflow *LRbeheer* (`lrbeheer.yml`). Die test de functie,
   past het schema toe, zet de function-secrets, deployt `lrbeheer`, plant de cron in (met een nieuw cron-geheim per
   run) en doet een rooktest, met het `SUPABASE_ACCESS_TOKEN` dat al in tunr-beheer staat. Er staat geen
   Supabase-token in app.lrvdlinden.secrets.

   Of met de hand (Supabase → Edge Functions → Secrets):

   | Function-secret | Waarde (bron in app.lrvdlinden.secrets) |
   | --- | --- |
   | `TUNR_TOKEN_SECRET` | staat er al (van `admin`) |
   | `APN_P8_CERT`, `APN_KEY_ID`, `TEAM_ID` | dezelfde namen als de repository-secrets; de functie accepteert ook `APNS_KEY_P8` / `APNS_KEY_ID` / `APNS_TEAM_ID` (namen van Bingr/Pasr) |
   | `LRBEHEER_CRON_SECRET` | nieuw, lange willekeurige tekst |
   | `LRBEHEER_NOTIFY_SECRET` | optioneel, voor haken van buitenaf (zie onder) |
   | `LRBEHEER_APNS_TOPIC` | optioneel, standaard `app.lrvdlinden.lrbeheer` |
   | `GITHUB_TOKEN` | optioneel; de workflow neemt `FINE_GRAINED_PERSONAL_ACCESS_TOKEN` (alleen lezen nodig) |

   Met de hand deployen: kopieer `supabase/functions/lrbeheer` naar `tunr-beheer/supabase/functions/`, zet in
   `config.toml` `[functions.lrbeheer]` met `verify_jwt = false`, en draai
   `supabase functions deploy lrbeheer --project-ref <ref> --no-verify-jwt`. Voer `supabase/schema.sql` uit.

3. **Cron**: het blok onderaan `schema.sql` (pg_cron + pg_net, elke 5 minuten), met dezelfde `LRBEHEER_CRON_SECRET`.

4. **APNs-sleutel bij de app-id**: een APNs-sleutel (.p8) geldt voor alle apps van team EU3UY476T6; de App ID
   `app.lrvdlinden.lrbeheer` moet wel *Push Notifications* aan hebben (doet Xcode bij de eerste build met automatisch
   ondertekenen).

5. **Test**: log in LRbeheer in bij Tunr, ga naar Instellingen → Meldingen en tik *Stuur een testmelding*.

Tests van de logica: `deno test supabase/functions/lrbeheer/logic_test.ts` (14 tests).

## Welke meldingen de centrale functie stuurt

Alles op basis van openbare gegevens of de eigen Tunr-database; de websites zelf worden **niet** aangeroepen of aangepast.

| Omgeving | Soort | Bron | Melding |
| --- | --- | --- | --- |
| LRvdLinden | `store` | `logs/store-check.json` en `site/apps.json` in de openbare repo | Store-check met wijzigingen (bv. "Weekdot: versie 1.0.3"), nieuwe app op de site |
| LRvdLinden | `deploy` | GitHub Actions *Release site* | "lrvdlinden.app is bijgewerkt" / "Deploy mislukt" |
| LRvdLinden | `contact` | actie `notify` vanuit `contact.php` (sleutel: HMAC van de gedeelde beheer-inlog, zie `siteNotifyKey`) | nieuw bericht via lrvdlinden.app/contact |
| PixelForges | `deploy` | GitHub Actions *Release site* | idem voor pixelforges.nl |
| PixelForges | `content` | commits op `site/content.json` | "Inhoud van pixelforges.nl gewijzigd" |
| PixelForges | `contact` | actie `notify` (haak) | nieuwe aanvraag via het contactformulier |
| Tunr | `installs` | tabel `installs` | elke dag om 20:00 het aantal nieuwe installaties per platform |
| Tunr | `presskit` | tabel `presskit_downloads` | perskit gedownload |

Elke melding heeft `lrenv` (omgeving) en `url` (`lrbeheer://<omgeving>/…`); LRbeheer opent bij een tik die omgeving.

### Optioneel: melding bij een nieuwe aanvraag op pixelforges.nl

Het contactformulier mailt nu alleen. Wil je er ook een pushmelding van, dan kan `contact.php` na het mailen één
verzoek doen. **Dit is niet toegepast** (de websites blijven ongewijzigd); het is een keuze voor later:

```php
// na een geslaagde mail() in contact.php
@file_get_contents('https://<PROJECT_REF>.supabase.co/functions/v1/lrbeheer', false, stream_context_create(['http' => [
  'method' => 'POST', 'timeout' => 3,
  'header' => "Content-Type: application/json\r\nx-lrbeheer-secret: <LRBEHEER_NOTIFY_SECRET>\r\n",
  'content' => json_encode(['action' => 'notify', 'env' => 'pixelforges', 'kind' => 'contact',
    'title' => 'Nieuwe aanvraag via pixelforges.nl', 'body' => $name . ($company !== '' ? " ($company)" : '')]),
]]));
```

## Bekendr: downloads (acties `bekendr_login` en `bekendr_stats`)

Bekendr heeft geen eigen server; het beheer in LRbeheer en op `https://bekendr.lrvdlinden.app/beheer/` gebruikt deze
functie. Alleen voor de `bekendr_*`-acties mag de browser (Origin `https://bekendr.lrvdlinden.app`, met CORS); alle
andere acties blijven zonder Origin.

- **Inloggen**: `bekendr_login` met `BEHEER_APP_USER` / `BEHEER_APP_PASSWORD` (function-secrets) → token van 12 uur,
  ondertekend met `BEKENDR_TOKEN_SECRET` of, als dat er niet is, een sleutel afgeleid van `LRBEHEER_CRON_SECRET`.
- **Elk uur** (in de cron): de downloadtellers van de APK in GitHub Releases (`LRvdLinden/app.lrvdlinden.bekendr`) →
  downloads per dag; en de dagelijkse verkoopoverzichten van App Store Connect (SALES/SUMMARY, laatste 30 dagen) →
  per apparaat (iPhone, iPad, Mac) eerste downloads, opnieuw gedownload en updates. Tabel `lrbeheer_bekendr_daily`.
- **App Store Connect**: function-secrets `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8` (API-sleutel met rol Sales of
  Finance) en `ASC_VENDOR_NUMBER`; optioneel `ASC_BEKENDR_APPLE_ID` (anders op titel "Bekendr"). De workflows
  zetten ze uit `KEY_ID_APPSTORE_CONNECT`, `ISSUER_ID_APPSTORE_CONNECT`, `APPSTORE_CONNECT_P8` en
  `VENDOR_APPSTORE_CONNECT` (app.lrvdlinden.secrets). Zonder .p8 of vendornummer telt alleen Android.

### Bekendr: feedback (acties `bekendr_feedback`, `bekendr_feedback_list`, `bekendr_feedback_update`)

De Bekendr-app (iPhone, iPad, Mac en Android) stuurt feedback op een bekendmaking zonder account: bekendmaking (id,
titel, link), reden (`locatie`, `categorie`, `gemeente`, `link`, `anders`), toelichting, platform, appversie en een
willekeurig apparaatnummer, dat alleen als hash wordt bewaard (max. 10 per uur per apparaat). Tabel
`lrbeheer_bekendr_feedback`. LRbeheer en het web-beheer lezen en behandelen de feedback met het Bekendr-token.

## Noodpakket: downloads, Android-builds en berichten (acties `noodpakket_*`)

Noodpakket heeft geen eigen server; het beheer in LRbeheer en op `https://noodpakket.lrvdlinden.app/beheer/` gebruikt
deze functie. Alleen voor de beheer-acties (`noodpakket_login`, `_stats`, `_send`, `_message_delete`) mag de browser
(Origin `https://noodpakket.lrvdlinden.app`, met CORS); de app-acties zijn alleen zonder Origin te gebruiken.

- **Inloggen**: `noodpakket_login` met `BEHEER_APP_USER` / `BEHEER_APP_PASSWORD` → token van 12 uur (scope
  `noodpakket`), ondertekend met `NOODPAKKET_TOKEN_SECRET` of een sleutel afgeleid van `LRBEHEER_CRON_SECRET`.
- **Elk uur** (in de cron): APK-downloads uit GitHub Releases van `LRvdLinden/app.lrvdlinden.noodkoffer` (tags `v…`)
  en de verkoopoverzichten van App Store Connect (titel "Noodpakket", of `ASC_NOODPAKKET_APPLE_ID`). Tabel
  `lrbeheer_noodpakket_daily`. Zelfde App Store Connect-sleutel als Bekendr; er komen geen secrets bij.
- **Android-builds**: `noodpakket_stats` leest de laatste runs van `android.yml` (openbare repo, `GITHUB_TOKEN` alleen
  lezen).
- **Berichten aan gebruikers**: `noodpakket_send` (titel 3–80, tekst max. 400, optionele https-link, doelgroep
  apparaten en taal). iPhone en iPad krijgen een pushmelding met topic `app.lrvdlinden.noodpakket` (zelfde APNs-sleutel
  van team EU3UY476T6; de App ID moet *Push Notifications* aan hebben). Android haalt nieuwe berichten zelf op
  (`noodpakket_messages`, hoogstens 7 dagen oud). `test: true` stuurt het bericht alleen naar de LRbeheer-apparaten.
  Hetzelfde bericht binnen 10 minuten wordt geweigerd (409). Tabellen `lrbeheer_noodpakket_devices` en
  `lrbeheer_noodpakket_messages`; apparaten die 180 dagen niets lieten horen en berichten ouder dan een jaar ruimt
  `lrbeheer_cleanup` op.
- **De apps**: `noodpakket_register` / `noodpakket_unregister` (iPhone/iPad, alleen als de gebruiker *Berichten van
  Noodpakket* aanzet) met een willekeurig apparaatnummer, het APNs-token, taal en appversie. Geen account of
  persoonsgegevens.

Live zetten: dezelfde workflow *LRbeheer push* (app.lrvdlinden.secrets). Die past `schema.sql` toe (alleen nieuwe
tabellen en een functie) en deployt de nieuwe versie van `lrbeheer`.

## Pairr: downloads en meldingen (acties `pairr_login`, `pairr_stats`)

Pairr heeft geen eigen server en geen Android-versie; het beheer in LRbeheer en op `https://pairr.lrvdlinden.app/beheer/`
gebruikt deze functie (CORS alleen voor die Origin en alleen voor deze twee acties).

- **Inloggen**: `pairr_login` met `BEHEER_APP_USER` / `BEHEER_APP_PASSWORD` → token van 12 uur (scope `pairr`),
  ondertekend met `PAIRR_TOKEN_SECRET` of een sleutel afgeleid van `LRBEHEER_CRON_SECRET`.
- **Elk uur** (in de cron): verkoopoverzichten van App Store Connect (SKU `app.lrvdlinden.pairr`, titel "Pairr: …",
  of `ASC_PAIRR_APPLE_ID` met het Apple ID van de app). Tabel `lrbeheer_pairr_daily`, zelfde vorm als Bekendr. Zelfde App Store
  Connect-sleutel; er zijn geen nieuwe secrets nodig.
- **Omzet** (Pairr is betaald): uit dezelfde verkoopoverzichten de opbrengst per dag en valuta (Units × Developer
  Proceeds, terugbetalingen negatief), omgerekend naar euro met de ECB-referentiekoers (eurofxref-daily.xml) van de dag
  van ophalen. Tabel `lrbeheer_revenue` (kolom `app`, ook bruikbaar voor andere betaalde apps). De app wordt herkend op
  `ASC_PAIRR_APPLE_ID`, anders op SKU `app.lrvdlinden.pairr` (of `ASC_PAIRR_SKU`) of een titel die met "Pairr:" begint.
- **Meldingen**: `pairr_stats` geeft ook de open GitHub Issues van `LRvdLinden/app.lrvdlinden.pairr` (de support van de
  app loopt via Issues; openbare repo, `GITHUB_TOKEN` alleen lezen).

Live zetten: dezelfde workflow *LRbeheer push* (past `schema.sql` toe en deployt `lrbeheer`).

## Standr: bezoekers van de website en downloads (acties `standr_login`, `standr_stats`, `standr_hit`)

Standr heeft geen eigen server; het beheer in LRbeheer en op `https://standr.lrvdlinden.app/beheer/` gebruikt deze
functie. De browser mag alleen vanaf Origin `https://standr.lrvdlinden.app` (CORS) en alleen deze drie acties.

- **Inloggen**: `standr_login` met `BEHEER_APP_USER` / `BEHEER_APP_PASSWORD` → token van 12 uur (scope `standr`),
  ondertekend met `STANDR_TOKEN_SECRET` of een sleutel afgeleid van `LRBEHEER_CRON_SECRET`. Geen nieuwe secrets nodig.
- **Tellen op de website** (`standr_hit`, `assets/stats.js` op elke pagina, `fetch` met `keepalive` en `text/plain`
  zodat er geen preflight is): `kind` `view` (pagina), `apk` (downloadknop van de APK) of `appstore` (App Store-knop),
  `path` en bij een paginaweergave de verwijzer. Antwoord altijd 204. De functie bewaart **alleen tellers per dag**
  (tabel `lrbeheer_standr_daily`: totaal, per pagina, per verwijzende site (alleen de hostnaam) en per soort apparaat).
  Unieke bezoekers per dag: HMAC van IP-adres + browser met een zout dat elke dag wisselt en niet wordt bewaard
  (afgeleid van het tokengeheim en de datum); de hash staat alleen in `lrbeheer_standr_visitors` en gaat de volgende
  dag weg. Nooit een IP-adres, user-agent of volledige URL in de database of de logs. Bots (user-agent) tellen niet
  mee, en één bezoeker telt hoogstens 300 keer per dag. Functie `lrbeheer_standr_hit` doet een tel in één transactie.
- **Elk uur** (in de cron): verkoopoverzichten van App Store Connect (titel "Standr", of `ASC_STANDR_APPLE_ID`),
  tabel `lrbeheer_standr_apple` (zelfde vorm als Pairr). Zolang Standr niet in de App Store staat, blijft die leeg.
- **`standr_stats`**: totalen (vandaag, 7, 30 en 365 dagen) voor bezoekers, weergaven, APK en App Store, per dag
  (400 dagen), top-pagina's, verwijzers en apparaten (30 dagen), Apple-downloads en de versie van de APK uit
  `https://standr.lrvdlinden.app/download/standr.json`.

Live zetten: dezelfde workflow *LRbeheer push* (past `schema.sql` toe: nieuwe tabellen en een functie, en deployt
`lrbeheer`). Daarna de website met `assets/stats.js` uploaden; tot die tijd telt er niets.

### Standr: update-meldingen aan gebruikers (acties `standr_register`, `standr_unregister`, `standr_messages`)

Zoals bij A-Alerts en Bingr krijgen gebruikers een melding als er een nieuwe versie is.

- **iPhone en iPad** melden zich aan met `standr_register` (apparaatnummer, APNs-token, sandbox, versie, build) en af met
  `standr_unregister`. Meldingen gaan via APNs met topic `app.lrvdlinden.standr` (`STANDR_APNS_TOPIC` om te overschrijven),
  met dezelfde APNs-sleutel als de rest; bij `BadDeviceToken` nog één poging in de andere omgeving.
- **Android** haalt berichten zelf op met `standr_messages` (`after` = hoogste id dat het al kent; de eerste keer met
  `after: 0` komen er geen oude berichten, alleen `latest`). Dat telt meteen als "actief" voor het beheer.
- **Elk uur (cron, stap `standr_update`)**: is `code` in `standr.json` op de site hoger dan de vorige keer → een
  update-melding voor Android (tik = direct de APK). Staat er in App Store Connect een nieuwere versie op
  `READY_FOR_DISTRIBUTION` (app op bundle-id `app.lrvdlinden.standr` of `ASC_STANDR_APPLE_ID`) → APNs naar iPhone en iPad
  (tik = App Store). Alleen apparaten met een oudere versie of build krijgen de melding. De eerste keer onthoudt de
  server alleen de huidige versie. Aan/uit per platform via `standr_push_settings` (state `standr_auto_apple`/`_android`).
  Voor versies is alleen de App Store Connect-sleutel nodig (`ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8`), geen vendornummer.
- **Beheer** (token scope `standr`): `standr_push_overview`, `standr_push_settings`, `standr_push_test` (naar LRbeheer of
  één apparaat), `standr_send` (handmatig bericht, niet twee keer hetzelfde binnen 10 minuten), `standr_message_cancel`.
- Tabellen `lrbeheer_standr_devices` (alleen apparaatnummer, token, versie en build) en `lrbeheer_standr_messages`;
  apparaten die 120 dagen niets lieten horen verdwijnen via `lrbeheer_cleanup`.

Live zetten: workflow *LRbeheer push* (schema en functie). Geen nieuwe secrets nodig.

### Standr: tarieven (acties `standr_catalog_list`, `standr_catalog_save`, `standr_catalog_copy_year`, `standr_catalog_toggle`)

De tarieven die de Standr-apps en de website ophalen staan in het **Standr-project** (`njkdbcfiptrkgodvfgun`), tabel
`standr_catalog` (+ `standr_catalog_meta`), zie `docs/tariff-catalog.md` in app.lrvdlinden.standr. Apps lezen met de anon key;
alleen deze functie schrijft, met de service-sleutel van het Standr-project, die nooit in een app of repo staat.

- Met het Standr-token (scope `standr`), ook vanaf standr.lrvdlinden.app/beheer.
- `standr_catalog_save {row}`: controleert voorziening, naam (1–60), jaar (2020–2100) en bedragen (≥ 0); nieuw id =
  `<voorziening>:<slug>:<jaar>`, of het id van een bestaand tarief met dezelfde naam in dat jaar.
- `standr_catalog_copy_year {from_year, to_year, utility?}`: kopieert, slaat over wat in het doeljaar al bestaat.
- `standr_catalog_toggle {id, active}`: nooit verwijderen; uit = niet meer te kiezen, gebruikers houden hun kopie.
- Elke wijziging komt in `lrbeheer_events` (env `standr`, kind `catalog`).
- Function-secrets `STANDR_SUPABASE_URL` en `STANDR_SERVICE_ROLE_KEY` (anders 503 `not_configured`). *LRbeheer push* haalt
  de sleutel op via de Management API (`/v1/projects/<ref>/api-keys`) met `STANDR_SUPABASE_ACCESS_TOKEN`, of anders
  `SUPABASE_ACCESS_TOKEN` uit app.lrvdlinden.secrets, zet `LRBEHEER_STANDR_URL` / `LRBEHEER_STANDR_SERVICE_KEY` in tunr-beheer,
  en `lrbeheer.yml` daar zet ze als function-secrets. Lukt het ophalen niet, dan geeft de workflow een waarschuwing en werkt
  alleen de tab Tarieven niet.

## Eén beheer-inlog voor alle omgevingen

Alle beheeromgevingen gebruiken dezelfde gebruikersnaam en hetzelfde wachtwoord: `BEHEER_APP_USER` en
`BEHEER_APP_PASSWORD` uit **LRvdLinden/app.lrvdlinden.secrets**. De workflow `github/beheer-login-sync.yml`
(*Beheer-inlog verdelen*, staat ook in die repo) zet ze in de zes repo's onder de namen die daar al bestaan en start hun
deploy:

| Repo | Secrets | Deploy |
| --- | --- | --- |
| bingr-beheer | `BINGR_ADMIN_USER`, `BINGR_ADMIN_PASSWORD` | `deploy-admin.yml` |
| tunr-beheer | `TUNR_ADMIN_USER`, `TUNR_ADMIN_PASSWORD` | `backend.yml` |
| app.lrvdlinden.pasr | `PASR_ADMIN_USER`, `PASR_ADMIN_PASSWORD` | `backend.yml` |
| p2000-apeldoorn | `BEHEER_USER`, `BEHEER_PASSWORD` | `worker.yml` |
| app.lrvdlinden | `BEHEER_USER`, `BEHEER_PASSWORD` | `release.yml` (.htpasswd) |
| pixelforges | `BEHEER_USER`, `BEHEER_PASSWORD` | `release.yml` (.htpasswd) |
| tunr-beheer (functie `lrbeheer`: Bekendr) | `LRBEHEER_ADMIN_USER`, `LRBEHEER_ADMIN_PASSWORD` | `lrbeheer.yml` |

Voorwaarden: het wachtwoord heeft minstens 12 tekens (eis van Bingr) en geen `:`, en
`FINE_GRAINED_PERSONAL_ACCESS_TOKEN` heeft voor die zes repo's *Secrets: Read and write* en *Actions: Read and write*.
Daarna in LRbeheer: overzicht → sleutel-icoon (of Instellingen → *Eén inlog voor alle omgevingen*), één keer inloggen.

## Secrets

De centrale bron is **LRvdLinden/app.lrvdlinden.secrets**: de waarden staan daar als GitHub Actions-secrets
(o.a. `APN_KEY_ID`, `APN_P8_CERT`, `TEAM_ID`, `BEHEER_APP_USER`, `BEHEER_APP_PASSWORD`, `FINE_GRAINED_PERSONAL_ACCESS_TOKEN`,
MapKit JS, Maps Server API en WeatherKit). Die waarden zijn alleen in een workflow te gebruiken, nooit te lezen; daarom
gaat de APNs-sleutel via de workflow hierboven rechtstreeks naar de function-secrets van `lrbeheer`.

Wat LRbeheer ervan nodig heeft: alleen de APNs-sleutel (`APN_*`, `TEAM_ID`), en dan op de server. MapKit, Maps Server API
en WeatherKit gebruikt geen van de beheeromgevingen. De beheer-inloggen blijven per omgeving in de app (sleutelhanger),
net als in de losse beheerapps; er staat geen wachtwoord in de app of in deze repo. In de app staan alleen openbare
waarden (Supabase-URL's en publishable keys, die ook in de bestaande beheerapps staan).
