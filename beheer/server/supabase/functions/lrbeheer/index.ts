// Functie lrbeheer: centraal pushsysteem van de app LRbeheer (LRvdLinden, PixelForges en Tunr).
// Deploy in het Supabase-project van Tunr (zie beheer/server/README.md). Verandert niets aan de functie `admin`,
// aan de sites of aan bestaande tabellen; voegt alleen de tabellen lrbeheer_* toe (schema.sql).
//
// POST /functions/v1/lrbeheer
//   App (Authorization: Bearer <Tunr-beheertoken>):  {action: register|unregister|test|history, ...}
//   Cron (x-lrbeheer-cron: LRBEHEER_CRON_SECRET):   {action: "cron"}   — pg_cron elke 5 minuten
//   Haak (x-lrbeheer-secret: LRBEHEER_NOTIFY_SECRET): {action: "notify", env, kind, title, body?, url?}
//
//   Bekendr-beheer (ook vanuit de browser op https://bekendr.lrvdlinden.app/beheer):
//     {action: "bekendr_login", user, password}  → token (12 uur), met de gedeelde beheer-inlog
//     {action: "bekendr_stats"} met Authorization: Bearer <Bekendr-token> → downloads Apple (per apparaat) en Android
//     {action: "bekendr_feedback_list" | "bekendr_feedback_update"} met het Bekendr-token → feedback bekijken en afhandelen
//   Bekendr-app (zonder account): {action: "bekendr_feedback", notice_id, notice_title, notice_url, reason, message, platform, app_version, device}
//
//   Noodpakket-beheer (ook vanuit de browser op https://noodpakket.lrvdlinden.app/beheer/):
//     {action: "noodpakket_login", user, password} → token (12 uur), met de gedeelde beheer-inlog
//     {action: "noodpakket_stats"} → downloads (Apple per apparaat, Android), Android-builds, apparaten en berichten
//     {action: "noodpakket_send", title, body, lang, platform, url?, test?} → bericht aan gebruikers (test: alleen naar LRbeheer)
//     {action: "noodpakket_message_delete", id} → bericht intrekken (Android haalt het dan niet meer op)
//   Pairr-beheer (ook vanuit de browser op https://pairr.lrvdlinden.app/beheer/):
//     {action: "pairr_login", user, password} → token (12 uur), met de gedeelde beheer-inlog
//     {action: "pairr_stats"} → downloads Apple (per apparaat, per dag), omzet (opbrengst in euro) en open meldingen
//   Standr-beheer (ook vanuit de browser op https://standr.lrvdlinden.app/beheer/):
//     {action: "standr_login", user, password} → token (12 uur), met de gedeelde beheer-inlog
//     {action: "standr_stats"} → bezoekers, paginaweergaven, verwijzers, apparaten, APK- en App Store-klikken, Apple-downloads
//     {action: "standr_push_overview"} → apparaten met meldingen, versies in gebruik, automatische update-meldingen, geschiedenis
//     {action: "standr_push_settings", auto_apple?, auto_android?} → automatische update-meldingen aan/uit per platform
//     {action: "standr_push_test", device_id?} → de update-melding als test naar LRbeheer (of naar één Standr-apparaat)
//     {action: "standr_send", title, body, url?, platform: all|ios|android} → handmatig bericht aan gebruikers
//     {action: "standr_message_cancel", id} → bericht intrekken (Android haalt het dan niet meer op)
//     {action: "standr_accounts_list", search?, filter?, page?} → accounts (e-mail, voornaam, status) en totalen
//     {action: "standr_account_block" | "standr_account_reset" | "standr_account_delete", id, blocked? | confirm?}
//     {action: "standr_beheer_register" | "standr_beheer_unregister", device_id, apns_token?, sandbox?, platform?, kinds?} (StandrBeheer-push)
//     {action: "standr_catalog_list"} → tarievencatalogus (standr_catalog + standr_catalog_meta van het Standr-project)
//     {action: "standr_catalog_save", row} → tarief opslaan (nieuw id = <voorziening>:<slug>:<jaar>)
//     {action: "standr_catalog_copy_year", from_year, to_year, utility?} → jaar kopiëren (bestaande overslaan)
//     {action: "standr_catalog_toggle", id, active} → aan of uit (nooit verwijderen)
//     Nodig: function-secrets STANDR_SUPABASE_URL en STANDR_SERVICE_ROLE_KEY (anders 503 not_configured).
//   Standr-app (zonder account, zonder Origin):
//     {action: "standr_register", device_id, platform: ios|ipados, apns_token, sandbox, app_version, build}
//     {action: "standr_unregister", device_id}
//     {action: "standr_messages", device_id, platform: "android", app_version, build, after} → {messages, latest}
//   Cron: elk uur nieuwe versie? APK (standr.json, code hoger) → Android-melding; App Store (READY_FOR_DISTRIBUTION)
//     → APNs naar iPhone en iPad. De eerste keer alleen onthouden, geen melding.
//   Standr-website (Origin https://standr.lrvdlinden.app, zonder cookies, Content-Type text/plain):
//     {action: "standr_hit", kind: view|apk|appstore, path, ref?} → 204; alleen tellers, geen IP of user-agent bewaard
//   Noodpakket-app (zonder account, zonder Origin):
//     {action: "noodpakket_register", device_id, platform: ios|ipados, apns_token, sandbox, lang, app_version}
//     {action: "noodpakket_unregister", device_id}
//     {action: "noodpakket_messages", device_id, platform: "android", lang, app_version, after} → nieuwe berichten
//
// Function-secrets: TUNR_TOKEN_SECRET (bestaat al, van `admin`), APNS_KEY_P8 / APNS_KEY_ID / APNS_TEAM_ID (dezelfde
// APNs-sleutel als Bingr/Pasr), LRBEHEER_APNS_TOPIC (optioneel, standaard app.lrvdlinden.lrbeheer),
// LRBEHEER_CRON_SECRET, LRBEHEER_NOTIFY_SECRET (optioneel), GITHUB_TOKEN (optioneel, alleen lezen van openbare repo's).
// Bekendr: BEHEER_APP_USER / BEHEER_APP_PASSWORD (gedeelde beheer-inlog), ASC_KEY_ID / ASC_ISSUER_ID / ASC_KEY_P8 /
// ASC_VENDOR_NUMBER (App Store Connect-API, verkoopoverzichten), optioneel ASC_BEKENDR_APPLE_ID en BEKENDR_TOKEN_SECRET.
// Noodpakket: dezelfde inlog, APNs-sleutel en App Store Connect-sleutel; optioneel ASC_NOODPAKKET_APPLE_ID,
// NOODPAKKET_TOKEN_SECRET en NOODPAKKET_APNS_TOPIC (standaard app.lrvdlinden.noodpakket).
// Pairr: dezelfde inlog en App Store Connect-sleutel; optioneel ASC_PAIRR_APPLE_ID, ASC_PAIRR_SKU en PAIRR_TOKEN_SECRET.
// Standr: dezelfde inlog en App Store Connect-sleutel; optioneel ASC_STANDR_APPLE_ID en STANDR_TOKEN_SECRET. Het dagzout
// voor unieke bezoekers is afgeleid van LRBEHEER_CRON_SECRET (of STANDR_TOKEN_SECRET) en de datum; het wordt niet bewaard.
// Omzet (Pairr is betaald): opbrengst per dag en valuta uit dezelfde verkoopoverzichten, omgerekend met de ECB-koers.
// Nooit tokens, sleutels of apparaat-id's loggen.
import { createClient } from "jsr:@supabase/supabase-js@2";
import {
  type Release,
  amsterdam, androidStep, type AndroidState, apkReleases, apnsHost, apnsJwt, apnsResult, appleDaysToFetch, ascJwt,
  BEKENDR_ORIGIN, BEKENDR_REPO, bekendrSummary, bearer, cleanFeedback, FEEDBACK_STATUS, type DailyRow, makeBekendrToken, parseSalesReport, readBekendrToken, cleanNotify, cleanPrefs, cleanRegister, contentNotice, deployNotices,
  hmac, importApnsKey, installsNotice, newAppNotices, type Notice, payload, presskitNotice, readTunrToken, sameBytes,
  storeNotices, wants,
  androidBuilds, cleanNpMessage, cleanNpRegister, makeScopedToken, NOODPAKKET_ORIGIN, NOODPAKKET_REPO, NOODPAKKET_TOPIC,
  NP_MESSAGE_DAYS, type NpMessage, npPayload, npTargets, readScopedToken,
  openIssues, PAIRR_ORIGIN, PAIRR_REPO,
  parseEcbRates, parseSalesRevenue, revenueSummary, type RevenueDbRow, type SalesMatch, toEur,
  siteNotifyKey,
  catalogId, cleanCatalogRow, copyCatalogYear, type CatalogRow, CATALOG_UTILITIES,
  accountNoticeText, accountTotals, cleanStandrBeheerRegister, filterAccounts, isUuid, newAccountsSince, recoverError, type StandrUser,
  apkInfo, cleanStandrHit, STANDR_MAX_HITS, STANDR_ORIGIN, standrSalt, standrSummary, type StandrRow, visitorHash,
  cleanStandrMessage, cleanStandrRegister, newestReadyVersion, STANDR_APK_URL, STANDR_BUNDLE, STANDR_MESSAGE_DAYS, STANDR_TOPIC,
  type StandrMessage, standrPayload, standrTargets, standrUpdateText,
} from "./logic.ts";

const env = (k: string) => Deno.env.get(k) ?? "";
/** APNs-sleutel: namen van Bingr/Pasr (APNS_*) of de centrale namen uit app.lrvdlinden.secrets (APN_*, TEAM_ID). */
const apnsKey = () => env("APNS_KEY_P8") || env("APN_P8_CERT");
const apnsKeyId = () => env("APNS_KEY_ID") || env("APN_KEY_ID");
const apnsTeam = () => env("APNS_TEAM_ID") || env("TEAM_ID") || "EU3UY476T6";
const db = createClient(env("SUPABASE_URL"), env("SUPABASE_SERVICE_ROLE_KEY"), { auth: { autoRefreshToken: false, persistSession: false } });

const json = (body: unknown, status = 200, extra: Record<string, string> = {}) =>
  new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json", "Cache-Control": "no-store", ...extra } });

/** CORS alleen voor de web-beheren van Bekendr, Noodpakket, Pairr en Standr, elk alleen voor de eigen acties. */
const corsFor = (origin: string) => ({
  "Access-Control-Allow-Origin": origin,
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Access-Control-Allow-Headers": "authorization, content-type, apikey, x-client-info",
  "Access-Control-Max-Age": "86400",
  Vary: "Origin",
});
/** Welke acties een web-beheer mag aanroepen. */
const WEB_ACTIONS: Record<string, (a: string) => boolean> = {
  [BEKENDR_ORIGIN]: (a) => a.startsWith("bekendr_") && a !== "bekendr_feedback",
  [NOODPAKKET_ORIGIN]: (a) => ["noodpakket_login", "noodpakket_stats", "noodpakket_send", "noodpakket_message_delete"].includes(a),
  [PAIRR_ORIGIN]: (a) => a === "pairr_login" || a === "pairr_stats",
  [STANDR_ORIGIN]: (a) => ["standr_login", "standr_stats", "standr_hit", ...STANDR_ADMIN, ...STANDR_CATALOG, ...STANDR_ACCOUNTS].includes(a),
};

async function sameSecret(given: string | null, expected: string): Promise<boolean> {
  if (!given || !expected) return false;
  const [a, b] = await Promise.all([hmac(expected, `cmp|${given}`), hmac(expected, `cmp|${expected}`)]);
  return sameBytes(a, b);
}

/** Tunr-beheertoken geldig én tokenversie gelijk aan admin_token_state (Overal uitloggen in Tunr geldt ook hier). */
async function validToken(token: string | null): Promise<boolean> {
  const t = await readTunrToken(env("TUNR_TOKEN_SECRET"), token);
  if (!t) return false;
  const { data, error } = await db.from("admin_token_state").select("v").eq("id", 1).maybeSingle();
  return !error && Number(data?.v ?? 1) === t.v;
}

// ---- APNs ----
let apnsAuth: { jwt: string; at: number } | null = null;
async function apnsBearer(): Promise<string> {
  const now = Date.now();
  if (apnsAuth && now - apnsAuth.at < 50 * 60_000) return apnsAuth.jwt;
  const iat = Math.floor(now / 1000 / 1800) * 1800; // zelfde blok van 30 min als de andere functies (TooManyProviderTokenUpdates)
  const jwt = await apnsJwt(await importApnsKey(apnsKey()), apnsKeyId(), apnsTeam(), iat);
  apnsAuth = { jwt, at: iat * 1000 };
  return jwt;
}

async function apnsSend(token: string, sandbox: boolean, body: unknown, collapse?: string, topic?: string) {
  let auth: string;
  try { auth = await apnsBearer(); } catch { return { ok: false as const, invalid: false, error: "apns_bad_key" }; }
  try {
    const res = await fetch(`${apnsHost(sandbox)}/3/device/${token}`, {
      method: "POST",
      headers: {
        authorization: `bearer ${auth}`,
        "apns-topic": topic || env("LRBEHEER_APNS_TOPIC") || "app.lrvdlinden.lrbeheer",
        "apns-push-type": "alert",
        "apns-priority": "10",
        "apns-expiration": String(Math.floor(Date.now() / 1000) + 86400),
        ...(collapse ? { "apns-collapse-id": collapse.slice(0, 64) } : {}),
        "content-type": "application/json",
      },
      body: JSON.stringify(body),
      signal: AbortSignal.timeout(15000),
    });
    let reason = "";
    if (res.status !== 200) { try { reason = String((await res.json())?.reason ?? ""); } catch { /* leeg */ } }
    else await res.body?.cancel().catch(() => {});
    const r = apnsResult(res.status, reason);
    if (!r.ok && /^(Expired|Invalid)ProviderToken$/.test(reason)) apnsAuth = null;
    return r;
  } catch { return { ok: false as const, invalid: false, error: "apns_unreachable" }; }
}

type Device = { device_id: string; token: string; sandbox: boolean; prefs: unknown };

async function deliver(notices: Notice[]): Promise<{ sent: number; failed: number }> {
  let sent = 0, failed = 0;
  if (!notices.length) return { sent, failed };
  const { data, error } = await db.from("lrbeheer_devices").select("device_id, token, sandbox, prefs").limit(50);
  if (error) throw new Error(`lrbeheer_devices: ${error.code ?? "fout"}`);
  const devices = (data ?? []) as Device[];
  const gone = new Set<string>();
  for (const n of notices) {
    const targets = devices.filter((d) => !gone.has(d.device_id) && wants(d.prefs, n.env, n.kind));
    const results = await Promise.all(targets.map(async (d) => ({ d, r: await apnsSend(d.token, d.sandbox, payload(n), n.key) })));
    for (const { d, r } of results) {
      if (r.ok) sent++; else { failed++; if (r.invalid) gone.add(d.device_id); }
    }
    await db.from("lrbeheer_events").insert({ env: n.env, kind: n.kind, title: n.title, body: n.body, url: n.url, sent: results.filter((x) => x.r.ok).length });
  }
  if (gone.size) await db.from("lrbeheer_devices").delete().in("device_id", [...gone]);
  return { sent, failed };
}

// ---- Bekendr ----
async function bekendrSecret(): Promise<string> {
  if (env("BEKENDR_TOKEN_SECRET")) return env("BEKENDR_TOKEN_SECRET");
  const base = env("LRBEHEER_CRON_SECRET");
  if (!base) return "";
  return [...await hmac(base, "bekendr-token")].map((b) => b.toString(16).padStart(2, "0")).join("");
}

const ascConfigured = () => !!(env("ASC_KEY_ID") && env("ASC_ISSUER_ID") && env("ASC_KEY_P8") && env("ASC_VENDOR_NUMBER"));

const bekendrMatch = (): SalesMatch => env("ASC_BEKENDR_APPLE_ID") ? { appleId: env("ASC_BEKENDR_APPLE_ID") } : { title: "Bekendr" };
/** Pairr heet in de store "Pairr: …": match op SKU (app.lrvdlinden.pairr) of op een titel die met "Pairr:" begint. */
const pairrMatch = (): SalesMatch => env("ASC_PAIRR_APPLE_ID") ? { appleId: env("ASC_PAIRR_APPLE_ID") }
  : { title: "Pairr", sku: env("ASC_PAIRR_SKU") || "app.lrvdlinden.pairr" };
const standrMatch = (): SalesMatch => env("ASC_STANDR_APPLE_ID") ? { appleId: env("ASC_STANDR_APPLE_ID") } : { title: "Standr" };
const noodpakketMatch = (): SalesMatch => env("ASC_NOODPAKKET_APPLE_ID") ? { appleId: env("ASC_NOODPAKKET_APPLE_ID") } : { title: "Noodpakket" };

/** Eén dag uit de verkoopoverzichten (tab-gescheiden), of null als er (nog) geen overzicht is. */
async function appleSalesDay(day: string, jwt: string): Promise<string | null> {
  const q = new URLSearchParams({
    "filter[frequency]": "DAILY", "filter[reportDate]": day, "filter[reportSubType]": "SUMMARY",
    "filter[reportType]": "SALES", "filter[vendorNumber]": env("ASC_VENDOR_NUMBER"), "filter[version]": "1_1",
  });
  const r = await fetch(`https://api.appstoreconnect.apple.com/v1/salesReports?${q}`, {
    headers: { Authorization: `Bearer ${jwt}`, Accept: "application/a-gzip" }, signal: AbortSignal.timeout(30000),
  });
  if (r.status === 404) { await r.body?.cancel().catch(() => {}); return null; }
  if (!r.ok || !r.body) { await r.body?.cancel().catch(() => {}); throw new Error(`App Store Connect HTTP ${r.status}`); }
  return await new Response(r.body.pipeThrough(new DecompressionStream("gzip"))).text();
}

/** ECB-referentiekoersen van vandaag (voor het omrekenen van opbrengst naar euro). */
let ecb: { at: number; rates: Record<string, number> } | null = null;
async function ecbRates(): Promise<Record<string, number>> {
  if (ecb && Date.now() - ecb.at < 6 * 3600_000) return ecb.rates;
  const r = await fetch("https://www.ecb.europa.eu/stats/eurofxref/eurofxref-daily.xml", { signal: AbortSignal.timeout(15000) });
  if (!r.ok) { await r.body?.cancel().catch(() => {}); throw new Error(`ECB HTTP ${r.status}`); }
  ecb = { at: Date.now(), rates: parseEcbRates(await r.text()) };
  return ecb.rates;
}

async function bekendrReleases() {
  return apkReleases(await getJSON(`https://api.github.com/repos/${BEKENDR_REPO}/releases?per_page=100`, true));
}

/** Bron van downloads; zonder `releases` (geen Android-versie) alleen Apple. */
/** Met `revenue` (betaalde app) ook de opbrengst per dag en valuta in lrbeheer_revenue (app = revenue). */
type DownloadSource = { name: string; table: string; androidKey: string; appleKey: string; releases?: () => Promise<Release[]>; match: () => SalesMatch; revenue?: string };
const BEKENDR_DL: DownloadSource = {
  name: "bekendr", table: "lrbeheer_bekendr_daily", androidKey: "bekendr_android", appleKey: "bekendr_apple_days",
  releases: () => bekendrReleases(), match: bekendrMatch,
};
const PAIRR_DL: DownloadSource = {
  name: "pairr", table: "lrbeheer_pairr_daily", androidKey: "", appleKey: "pairr_apple_days", match: pairrMatch, revenue: "pairr",
};
const STANDR_DL: DownloadSource = {
  name: "standr", table: "lrbeheer_standr_apple", androidKey: "", appleKey: "standr_apple_days", match: standrMatch,
};
const NOODPAKKET_DL: DownloadSource = {
  name: "noodpakket", table: "lrbeheer_noodpakket_daily", androidKey: "noodpakket_android", appleKey: "noodpakket_apple_days",
  releases: () => noodpakketReleases(), match: noodpakketMatch,
};

/** Elk uur: Android-teller bijwerken en ontbrekende Apple-dagen ophalen (Bekendr, Noodpakket en Pairr). */
async function syncDownloads(src: DownloadSource, today: string) {
  if (src.releases) {
    const releases = await src.releases();
    const total = releases.reduce((s, r) => s + r.downloads, 0);
    const a = androidStep(await getState<AndroidState>(src.androidKey), today, total);
    await setState(src.androidKey, a.state);
    const { error } = await db.from(src.table).upsert({ day: today, source: "android", device: "Android", kind: "download", units: a.today });
    if (error) throw new Error(`${src.name} android: ${error.code ?? "db"}`);
  }

  if (!ascConfigured()) return;
  const have = (await getState<string[]>(src.appleKey)) ?? [];
  const todo = appleDaysToFetch(today, have);
  if (!todo.length) return;
  const jwt = await ascJwt(await importApnsKey(env("ASC_KEY_P8")), env("ASC_KEY_ID"), env("ASC_ISSUER_ID"), Math.floor(Date.now() / 1000));
  const done = new Set(have);
  for (const day of todo) {
    const tsv = await appleSalesDay(day, jwt);
    const age = (Date.parse(`${today}T00:00:00Z`) - Date.parse(`${day}T00:00:00Z`)) / 86400_000;
    if (tsv === null) { if (age >= 3) done.add(day); continue; } // geen overzicht = geen verkoop (na 3 dagen definitief)
    const rows = parseSalesReport(tsv, src.match());
    await db.from(src.table).delete().eq("day", day).eq("source", "apple");
    if (rows.length) {
      const { error: e } = await db.from(src.table).insert(rows.map((r) => ({ day, source: "apple", ...r })));
      if (e) throw new Error(`${src.name} apple: ${e.code ?? "db"}`);
    }
    if (src.revenue) {
      const rev = parseSalesRevenue(tsv, src.match());
      let rates: Record<string, number> = { EUR: 1 };
      if (rev.some((r) => r.currency !== "EUR")) { try { rates = await ecbRates(); } catch { /* alleen EUR omrekenen */ } }
      await db.from("lrbeheer_revenue").delete().eq("app", src.revenue).eq("day", day);
      if (rev.length) {
        const { error: e } = await db.from("lrbeheer_revenue").insert(rev.map((r) => ({
          app: src.revenue, day, currency: r.currency, units: r.units, proceeds: r.proceeds, proceeds_eur: toEur(r.proceeds, r.currency, rates),
        })));
        if (e) throw new Error(`${src.name} omzet: ${e.code ?? "db"}`);
      }
    }
    done.add(day);
  }
  const keep = [...done].sort().reverse().slice(0, 60);
  await setState(src.appleKey, keep);
  if (!src.releases) await setState(`${src.name}_synced`, today);
}
const bekendrSync = (today: string) => syncDownloads(BEKENDR_DL, today);

async function feedbackOpen(): Promise<number> {
  const { count } = await db.from("lrbeheer_bekendr_feedback").select("id", { count: "exact", head: true }).eq("status", "nieuw");
  return count ?? 0;
}

async function bekendrStats() {
  const { day: today } = amsterdam(new Date());
  const since = new Date(Date.parse(`${today}T00:00:00Z`) - 400 * 86400_000).toISOString().slice(0, 10);
  const { data, error } = await db.from("lrbeheer_bekendr_daily").select("day, source, device, kind, units").gte("day", since).limit(20000);
  if (error) throw new Error(error.message);
  let releases: Awaited<ReturnType<typeof bekendrReleases>> = [];
  let githubOk = true;
  try { releases = await bekendrReleases(); } catch { githubOk = false; }
  const sum = bekendrSummary((data ?? []) as DailyRow[], today);
  const { data: st } = await db.from("lrbeheer_state").select("updated_at").eq("key", "bekendr_android").maybeSingle();
  return {
    ok: true,
    today,
    synced_at: st?.updated_at ?? null,
    apple: { configured: ascConfigured(), ...sum.apple },
    android: { total: releases.reduce((s, r) => s + r.downloads, 0), releases: releases.slice(0, 20), available: githubOk },
    days: sum.days,
    feedback_open: await feedbackOpen(),
  };
}

// ---- Pairr ----
async function pairrSecret(): Promise<string> {
  if (env("PAIRR_TOKEN_SECRET")) return env("PAIRR_TOKEN_SECRET");
  const base = env("LRBEHEER_CRON_SECRET");
  if (!base) return "";
  return [...await hmac(base, "pairr-token")].map((b) => b.toString(16).padStart(2, "0")).join("");
}

async function pairrStats() {
  const { day: today } = amsterdam(new Date());
  const since = new Date(Date.parse(`${today}T00:00:00Z`) - 400 * 86400_000).toISOString().slice(0, 10);
  const { data, error } = await db.from("lrbeheer_pairr_daily").select("day, source, device, kind, units").gte("day", since).limit(20000);
  if (error) throw new Error(error.message);
  let issues: ReturnType<typeof openIssues> = [];
  let githubOk = true;
  try { issues = openIssues(await getJSON(`https://api.github.com/repos/${PAIRR_REPO}/issues?state=open&per_page=50`, true)); } catch { githubOk = false; }
  const sum = bekendrSummary((data ?? []) as DailyRow[], today);
  const { data: rev, error: re } = await db.from("lrbeheer_revenue").select("day, currency, units, proceeds, proceeds_eur").eq("app", "pairr").limit(20000);
  if (re) throw new Error(re.message);
  const { data: st } = await db.from("lrbeheer_state").select("updated_at").eq("key", "pairr_synced").maybeSingle();
  return {
    ok: true,
    today,
    synced_at: st?.updated_at ?? null,
    apple: { configured: ascConfigured(), ...sum.apple },
    days: sum.days.map(({ android: _a, ...d }) => d),
    issues: { available: githubOk, open: issues.length, items: issues, url: `https://github.com/${PAIRR_REPO}/issues` },
    revenue: revenueSummary((rev ?? []) as RevenueDbRow[], today),
  };
}

// ---- Standr ----
async function standrSecret(): Promise<string> {
  if (env("STANDR_TOKEN_SECRET")) return env("STANDR_TOKEN_SECRET");
  const base = env("LRBEHEER_CRON_SECRET");
  if (!base) return "";
  return [...await hmac(base, "standr-token")].map((b) => b.toString(16).padStart(2, "0")).join("");
}

/** Eén tel van de website. Het IP-adres en de browser gaan alleen in een hash van vandaag; niets ervan wordt bewaard. */
async function standrHit(req: Request, body: Record<string, unknown>): Promise<boolean> {
  const ua = (req.headers.get("user-agent") ?? "").slice(0, 400);
  const hit = cleanStandrHit(body, ua);
  if (typeof hit === "string") return false;
  const secret = await standrSecret();
  if (!secret) return false;
  const { day } = amsterdam(new Date());
  const ip = (req.headers.get("x-forwarded-for") ?? "").split(",")[0].trim() || req.headers.get("x-real-ip") || "";
  const hash = await visitorHash(await standrSalt(secret, day), ip, ua);
  const { data, error } = await db.rpc("lrbeheer_standr_hit", {
    p_day: day, p_kind: hit.kind, p_path: hit.path, p_ref: hit.ref, p_device: hit.device, p_hash: hash, p_max: STANDR_MAX_HITS,
  });
  if (error) throw new Error(error.message);
  return data === true;
}

async function standrStats() {
  const { day: today } = amsterdam(new Date());
  const since = new Date(Date.parse(`${today}T00:00:00Z`) - 400 * 86400_000).toISOString().slice(0, 10);
  const rows: StandrRow[] = [];
  for (let from = 0; ; from += 10000) {
    const { data, error } = await db.from("lrbeheer_standr_daily").select("day, kind, dim, key, units").gte("day", since)
      .order("day").order("kind").order("dim").order("key").range(from, from + 9999);
    if (error) throw new Error(error.message);
    rows.push(...((data ?? []) as StandrRow[]));
    if ((data ?? []).length < 10000) break;
  }
  const { data: apple, error: ae } = await db.from("lrbeheer_standr_apple").select("day, source, device, kind, units").gte("day", since).limit(20000);
  if (ae) throw new Error(ae.message);
  let apk: ReturnType<typeof apkInfo> = null;
  try { apk = apkInfo(await getJSON(`${STANDR_ORIGIN}/download/standr.json?t=${Date.now()}`)); } catch { /* site niet bereikbaar */ }
  const { data: st } = await db.from("lrbeheer_state").select("updated_at").eq("key", "standr_synced").maybeSingle();
  const sum = bekendrSummary((apple ?? []) as DailyRow[], today);
  return {
    ok: true,
    today,
    synced_at: st?.updated_at ?? null,
    site: standrSummary(rows, today),
    apple: { configured: ascConfigured(), ...sum.apple, days: sum.days.map(({ day, iPhone, iPad, Mac, other }) => ({ day, iPhone, iPad, Mac, other })) },
    apk,
  };
}

// ---- Standr: update-meldingen ----
const STANDR_ADMIN = ["standr_push_overview", "standr_push_settings", "standr_push_test", "standr_send", "standr_message_cancel"];
const STANDR_CATALOG = ["standr_catalog_list", "standr_catalog_save", "standr_catalog_copy_year", "standr_catalog_toggle"];
const STANDR_ACCOUNTS = ["standr_accounts_list", "standr_account_block", "standr_account_reset", "standr_account_delete",
  "standr_beheer_register", "standr_beheer_unregister"];

// ---- Standr: tarievencatalogus in het Standr-project (service role alleen hier) ----
function standrDb(): { url: string; key: string } | null {
  const url = (env("STANDR_SUPABASE_URL") || "").replace(/\/+$/, "");
  const key = env("STANDR_SERVICE_ROLE_KEY");
  return url && key ? { url, key } : null;
}

async function standrRest(path: string, init: RequestInit = {}): Promise<unknown> {
  const c = standrDb();
  if (!c) throw new Error("standr_not_configured");
  const r = await fetch(`${c.url}/rest/v1/${path}`, {
    ...init,
    headers: { apikey: c.key, Authorization: `Bearer ${c.key}`, "Content-Type": "application/json", ...(init.headers ?? {}) },
  });
  const text = await r.text();
  if (!r.ok) throw new Error(`standr_rest_${r.status}: ${text.slice(0, 200)}`);
  return text ? JSON.parse(text) : null;
}

const CATALOG_COLS = "id,utility,name,year,is_dynamic,supports_tibber,unit_price,dynamic_markup,energy_tax_per_unit,extra_tax_per_unit,fixed_per_year,grid_per_year,meter_per_year,rent_per_year,reduction_per_year,note,sort,active,updated_at";

async function standrCatalogList() {
  const rows = await standrRest(`standr_catalog?select=${CATALOG_COLS}&order=utility,sort,name,year`) as CatalogRow[];
  let meta: unknown = null;
  try { meta = await standrRest("standr_catalog_meta?select=*"); } catch { /* meta optioneel */ }
  return { rows, meta };
}

async function catalogEvent(title: string, body: string) {
  await db.from("lrbeheer_events").insert({ env: "standr", kind: "catalog", title, body, url: "", sent: 0 });
}

// ---- Standr: accounts (Auth-admin-API van het Standr-project) ----
async function standrAuth(path: string, init: RequestInit = {}): Promise<{ status: number; text: string }> {
  const c = standrDb();
  if (!c) throw new Error("standr_not_configured");
  const r = await fetch(`${c.url}/auth/v1/${path}`, {
    ...init,
    headers: { apikey: c.key, Authorization: `Bearer ${c.key}`, "Content-Type": "application/json", ...(init.headers ?? {}) },
    signal: AbortSignal.timeout(20000),
  });
  return { status: r.status, text: await r.text() };
}

/** Alle accounts (pagina's van 1000, hoogstens 10.000). */
async function standrUsers(): Promise<StandrUser[]> {
  const out: StandrUser[] = [];
  for (let page = 1; page <= 10; page++) {
    const r = await standrAuth(`admin/users?page=${page}&per_page=1000`);
    if (r.status !== 200) throw new Error(`standr_auth_${r.status}`);
    const users = ((JSON.parse(r.text || "{}") as { users?: StandrUser[] }).users) ?? [];
    out.push(...users);
    if (users.length < 1000) break;
  }
  return out;
}

async function standrUser(id: string): Promise<StandrUser | null> {
  const r = await standrAuth(`admin/users/${id}`);
  if (r.status === 404) return null;
  if (r.status !== 200) throw new Error(`standr_auth_${r.status}`);
  return JSON.parse(r.text) as StandrUser;
}

/** Aantal meterstanden per account (alleen voor de getoonde pagina). */
async function standrReadingCounts(ids: string[]): Promise<Record<string, number>> {
  const c = standrDb();
  const out: Record<string, number> = {};
  if (!c) return out;
  await Promise.all(ids.map(async (id) => {
    try {
      const r = await fetch(`${c.url}/rest/v1/standr_readings?select=id&user_id=eq.${id}&deleted=eq.false&limit=1`, {
        method: "HEAD", headers: { apikey: c.key, Authorization: `Bearer ${c.key}`, Prefer: "count=exact" },
        signal: AbortSignal.timeout(10000),
      });
      const m = /\/(\d+)$/.exec(r.headers.get("content-range") ?? "");
      out[id] = m ? Number(m[1]) : 0;
    } catch { out[id] = 0; }
  }));
  return out;
}

async function accountEvent(title: string, body: string) {
  await db.from("lrbeheer_events").insert({ env: "standr", kind: "account_admin", title, body, url: "", sent: 0 });
}

const standrBeheerTopic = () => env("STANDRBEHEER_APNS_TOPIC") || "app.lrvdlinden.standr.beheer";

/** Nieuwe accounts → melding naar LRbeheer (soort standr/account) en StandrBeheer. Eerste keer alleen onthouden. */
async function standrAccountsCheck(): Promise<{ fresh: number; sent: number }> {
  if (!standrDb()) return { fresh: 0, sent: 0 };
  const users = await standrUsers();
  const seen = await getState<string>("standr_accounts_seen");
  const { fresh, newest } = newAccountsSince(users, seen);
  if (newest && newest !== seen) await setState("standr_accounts_seen", newest);
  if (!fresh) return { fresh: 0, sent: 0 };
  const t = accountNoticeText(fresh, users.length);
  const notice: Notice = { env: "standr", kind: "account", title: t.title, body: t.body, url: "lrbeheer://standr/accounts", key: `standr-account:${newest}` };
  const lr = await deliver([notice]);
  let sent = lr.sent;
  const { data } = await db.from("lrbeheer_standrbeheer_devices").select("device_id, token, sandbox, kinds").limit(50);
  const gone: string[] = [];
  for (const d of (data ?? []) as { device_id: string; token: string; sandbox: boolean; kinds: Record<string, boolean> | null }[]) {
    if (d.kinds?.account === false) continue;
    const body = { aps: { alert: { title: t.title, body: t.body }, sound: "default", "thread-id": "accounts" }, kind: "account", url: "standrbeheer://accounts" };
    const r = await apnsSend(d.token, d.sandbox, body, notice.key, standrBeheerTopic());
    if (r.ok) sent++; else if (r.invalid) gone.push(d.device_id);
  }
  if (gone.length) await db.from("lrbeheer_standrbeheer_devices").delete().in("device_id", gone);
  return { fresh, sent };
}

const standrTopic = () => env("STANDR_APNS_TOPIC") || STANDR_TOPIC;
/** Sleutel voor de App Store Connect-API (voor versies is geen vendornummer nodig). */
const ascKeyConfigured = () => !!(env("ASC_KEY_ID") && env("ASC_ISSUER_ID") && env("ASC_KEY_P8"));

async function ascGet(path: string, jwt: string): Promise<unknown> {
  const r = await fetch(`https://api.appstoreconnect.apple.com${path}`, { headers: { Authorization: `Bearer ${jwt}` }, signal: AbortSignal.timeout(20000) });
  if (!r.ok) { await r.body?.cancel().catch(() => {}); throw new Error(`App Store Connect HTTP ${r.status}`); }
  return await r.json();
}

/** Apple-id van Standr: ASC_STANDR_APPLE_ID, of opzoeken op bundle-id (onthouden). null = de app staat (nog) niet in App Store Connect. */
async function standrAppleId(jwt: string): Promise<string | null> {
  if (env("ASC_STANDR_APPLE_ID")) return env("ASC_STANDR_APPLE_ID");
  const known = await getState<string>("standr_apple_id");
  if (known) return known;
  const d = await ascGet(`/v1/apps?filter[bundleId]=${encodeURIComponent(STANDR_BUNDLE)}&limit=1`, jwt) as { data?: { id?: string }[] };
  const id = d.data?.[0]?.id ?? null;
  if (id) await setState("standr_apple_id", id);
  return id;
}

/** Nieuwste versie in de App Store (READY_FOR_DISTRIBUTION), of null. */
async function standrAppStoreVersion(): Promise<{ version: string; build: number; appleId: string } | null> {
  if (!ascKeyConfigured()) return null;
  const jwt = await ascJwt(await importApnsKey(env("ASC_KEY_P8")), env("ASC_KEY_ID"), env("ASC_ISSUER_ID"), Math.floor(Date.now() / 1000));
  const appleId = await standrAppleId(jwt);
  if (!appleId) return null;
  const raw = await ascGet(`/v1/apps/${appleId}/appStoreVersions?filter[platform]=IOS&include=build&fields[builds]=version&limit=20`, jwt);
  const v = newestReadyVersion(raw);
  return v ? { version: v.version, build: v.build, appleId } : null;
}

/** Eén Standr-melding naar APNs, met een tweede poging in de andere omgeving (sandbox/productie) bij BadDeviceToken. */
async function standrApns(d: { device_id: string; apns_token: string; sandbox: boolean }, body: unknown, collapse: string) {
  const r = await apnsSend(d.apns_token, d.sandbox, body, collapse, standrTopic());
  if (r.ok || r.error !== "apns_BadDeviceToken") return r;
  const other = await apnsSend(d.apns_token, !d.sandbox, body, collapse, standrTopic());
  if (other.ok) await db.from("lrbeheer_standr_devices").update({ sandbox: !d.sandbox }).eq("device_id", d.device_id);
  return other.ok ? other : r;
}

type StandrMsgRow = { kind: "update" | "message"; platform: string; title: string; body: string; url: string; version: string; build: number };

/** Bericht opslaan en meteen naar iPhone en iPad sturen; Android haalt het zelf op (standr_messages). */
async function standrDeliver(m: StandrMsgRow) {
  const { data: row, error } = await db.from("lrbeheer_standr_messages").insert(m).select("id").single();
  if (error || !row) throw new Error(error?.message ?? "insert");
  const id = Number(row.id);
  let sent = 0, failed = 0;
  const errors: Record<string, number> = {};
  if (m.platform !== "android") {
    const gone: string[] = [];
    for (let from = 0; ; from += 500) {
      const { data, error: e } = await db.from("lrbeheer_standr_devices").select("device_id, apns_token, sandbox, platform, app_version, build")
        .neq("platform", "android").not("apns_token", "is", null).order("device_id").range(from, from + 499);
      if (e) throw new Error(e.message);
      const devs = (data ?? []) as { device_id: string; apns_token: string; sandbox: boolean; platform: string; app_version: string; build: number }[];
      for (let i = 0; i < devs.length; i += 50) {
        const chunk = devs.slice(i, i + 50).filter((d) => standrTargets(m, d));
        const res = await Promise.all(chunk.map(async (d) => ({ d, r: await standrApns(d, standrPayload({ id, ...m }), `standr-${id}`) })));
        for (const { d, r } of res) {
          if (r.ok) sent++;
          else { failed++; errors[r.error] = (errors[r.error] ?? 0) + 1; if (r.invalid) gone.push(d.device_id); }
        }
      }
      if (devs.length < 500) break;
    }
    if (gone.length) await db.from("lrbeheer_standr_devices").delete().in("device_id", gone);
  }
  await db.from("lrbeheer_standr_messages").update({ sent_ios: sent, failed_ios: failed, errors }).eq("id", id);
  await db.from("lrbeheer_events").insert({ env: "standr", kind: m.kind, title: m.title, body: m.body, url: m.url, sent });
  if (failed) console.warn("standr APNs:", JSON.stringify(errors));
  return { id, sent_ios: sent, failed_ios: failed, errors };
}

const standrAuto = async (k: "apple" | "android") => (await getState<boolean>(`standr_auto_${k}`)) !== false;

/** Cron (elk uur): nieuwe APK of nieuwe App Store-versie → update-melding. De eerste keer alleen onthouden. */
async function standrUpdateCheck() {
  // Android: standr.json op de site
  const apk = apkInfo(await getJSON(`${STANDR_ORIGIN}/download/standr.json?t=${Date.now()}`));
  if (apk) {
    const last = await getState<number>("standr_apk_notified");
    if (last === null) await setState("standr_apk_notified", apk.code);
    else if (apk.code > last) {
      await setState("standr_apk_notified", apk.code);
      if (await standrAuto("android")) {
        const t = standrUpdateText(apk.version, apk.code);
        await standrDeliver({ kind: "update", platform: "android", ...t, url: STANDR_APK_URL, version: apk.version, build: apk.code });
      }
    }
    await setState("standr_apk_seen", { version: apk.version, code: apk.code, at: new Date().toISOString() });
  }
  // Apple: App Store Connect
  const v = await standrAppStoreVersion();
  if (v) {
    const key = `${v.version} (${v.build})`;
    const last = await getState<string>("standr_apple_notified");
    if (last === null) await setState("standr_apple_notified", key);
    else if (last !== key) {
      await setState("standr_apple_notified", key);
      if (await standrAuto("apple")) {
        const t = standrUpdateText(v.version, v.build);
        await standrDeliver({ kind: "update", platform: "ios", ...t, url: `https://apps.apple.com/app/id${v.appleId}`, version: v.version, build: v.build });
      }
    }
    await setState("standr_apple_seen", { version: v.version, build: v.build, apple_id: v.appleId, at: new Date().toISOString() });
  } else {
    await setState("standr_apple_seen", { version: null, configured: ascKeyConfigured(), at: new Date().toISOString() });
  }
}

async function standrPushOverview() {
  const t = "lrbeheer_standr_devices";
  const head = { count: "exact" as const, head: true };
  const n = (r: { count: number | null }) => r.count ?? 0;
  const since = new Date(Date.now() - 30 * 86400_000).toISOString();
  const { data: devs, error } = await db.from(t).select("platform, app_version, build, last_seen").limit(20000);
  if (error) throw new Error(error.message);
  const versions: Record<string, { key: string; ios: number; android: number }> = {};
  for (const d of (devs ?? []) as { platform: string; app_version: string; build: number; last_seen: string }[]) {
    const android = d.platform === "android";
    if (android && d.last_seen < since) continue;
    const key = d.app_version ? `${d.app_version} (${d.build})` : "onbekend";
    versions[key] ??= { key, ios: 0, android: 0 };
    versions[key][android ? "android" : "ios"]++;
  }
  const { data: msgs } = await db.from("lrbeheer_standr_messages")
    .select("id, at, kind, platform, title, body, url, version, build, sent_ios, failed_ios, fetched_android, errors, cancelled")
    .order("id", { ascending: false }).limit(30);
  return {
    ok: true,
    devices: {
      ios: n(await db.from(t).select("device_id", head).eq("platform", "ios")),
      ipados: n(await db.from(t).select("device_id", head).eq("platform", "ipados")),
      android_30d: n(await db.from(t).select("device_id", head).eq("platform", "android").gte("last_seen", since)),
    },
    versions: Object.values(versions).sort((a, b) => (b.ios + b.android) - (a.ios + a.android)).slice(0, 20),
    auto: { apple: await standrAuto("apple"), android: await standrAuto("android") },
    apple: { key_configured: ascKeyConfigured(), sales_configured: ascConfigured(), seen: await getState<unknown>("standr_apple_seen"), notified: await getState<string>("standr_apple_notified") },
    android: { seen: await getState<unknown>("standr_apk_seen"), notified: await getState<number>("standr_apk_notified") },
    messages: msgs ?? [],
  };
}

/** Testmelding: de update-tekst naar de LRbeheer-apparaten, of naar één Standr-apparaat. */
async function standrPushTest(deviceId: string | null) {
  const apk = await getState<{ version: string; code: number }>("standr_apk_seen");
  const t = standrUpdateText(apk?.version ?? "1.0.0", apk?.code ?? 1);
  let sent = 0, failed = 0;
  const errors: Record<string, number> = {};
  if (deviceId) {
    const { data } = await db.from("lrbeheer_standr_devices").select("device_id, apns_token, sandbox").eq("device_id", deviceId).maybeSingle();
    if (!data?.apns_token) return { test: true, sent: 0, failed: 0, errors: { no_device: 1 } };
    const r = await standrApns(data as { device_id: string; apns_token: string; sandbox: boolean }, standrPayload({ id: 0, kind: "update", title: `Test: ${t.title}`, body: t.body, url: "" }), "standr-test");
    return r.ok ? { test: true, sent: 1, failed: 0, errors } : { test: true, sent: 0, failed: 1, errors: { [r.error]: 1 } };
  }
  const { data, error } = await db.from("lrbeheer_devices").select("device_id, token, sandbox").limit(50);
  if (error) throw new Error(error.message);
  for (const d of (data ?? []) as Device[]) {
    const r = await apnsSend(d.token, d.sandbox, {
      aps: { alert: { title: `Test: ${t.title}`, body: t.body }, sound: "default", "thread-id": "standr" },
      lrenv: "standr", kind: "update", url: "lrbeheer://standr",
    }, "standr-test");
    if (r.ok) sent++; else { failed++; errors[r.error] = (errors[r.error] ?? 0) + 1; }
  }
  return { test: true, sent, failed, errors };
}

// ---- Noodpakket ----
async function noodpakketSecret(): Promise<string> {
  if (env("NOODPAKKET_TOKEN_SECRET")) return env("NOODPAKKET_TOKEN_SECRET");
  const base = env("LRBEHEER_CRON_SECRET");
  if (!base) return "";
  return [...await hmac(base, "noodpakket-token")].map((b) => b.toString(16).padStart(2, "0")).join("");
}
const npTopic = () => env("NOODPAKKET_APNS_TOPIC") || NOODPAKKET_TOPIC;

async function noodpakketReleases() {
  return apkReleases(await getJSON(`https://api.github.com/repos/${NOODPAKKET_REPO}/releases?per_page=100`, true), "v");
}

async function npDeviceCounts() {
  const since = new Date(Date.now() - 30 * 86400_000).toISOString();
  const t = "lrbeheer_noodpakket_devices";
  const n = (r: { count: number | null }) => r.count ?? 0;
  const head = { count: "exact" as const, head: true };
  return {
    apple: n(await db.from(t).select("device_id", head).neq("platform", "android")),
    android: n(await db.from(t).select("device_id", head).eq("platform", "android").gte("last_seen", since)),
    nl: n(await db.from(t).select("device_id", head).eq("lang", "nl").gte("last_seen", since)),
    en: n(await db.from(t).select("device_id", head).eq("lang", "en").gte("last_seen", since)),
  };
}

async function noodpakketStats() {
  const { day: today } = amsterdam(new Date());
  const since = new Date(Date.parse(`${today}T00:00:00Z`) - 400 * 86400_000).toISOString().slice(0, 10);
  const { data, error } = await db.from("lrbeheer_noodpakket_daily").select("day, source, device, kind, units").gte("day", since).limit(20000);
  if (error) throw new Error(error.message);
  let releases: Release[] = [];
  let githubOk = true;
  try { releases = await noodpakketReleases(); } catch { githubOk = false; }
  let builds: ReturnType<typeof androidBuilds> = [];
  try {
    const d = await getJSON(`https://api.github.com/repos/${NOODPAKKET_REPO}/actions/workflows/android.yml/runs?per_page=10`, true) as { workflow_runs?: unknown };
    builds = androidBuilds(d.workflow_runs);
  } catch { /* geen builds tonen */ }
  const sum = bekendrSummary((data ?? []) as DailyRow[], today);
  const { data: st } = await db.from("lrbeheer_state").select("updated_at").eq("key", "noodpakket_android").maybeSingle();
  const { data: msgs } = await db.from("lrbeheer_noodpakket_messages")
    .select("id, at, title, body, lang, platform, url, sent_apple, failed_apple, fetched_android, withdrawn, errors")
    .order("id", { ascending: false }).limit(30);
  return {
    ok: true,
    today,
    synced_at: st?.updated_at ?? null,
    apple: { configured: ascConfigured(), ...sum.apple },
    android: { total: releases.reduce((s, r) => s + r.downloads, 0), releases: releases.slice(0, 20), available: githubOk, latest: releases[0]?.tag ?? null },
    builds,
    days: sum.days,
    devices: await npDeviceCounts(),
    messages: msgs ?? [],
  };
}

/**
 * Eén Noodpakket-melding naar APNs. Weigert APNs het token in de ene omgeving (BadDeviceToken: een Xcode-build heeft
 * een sandbox-token, TestFlight en de App Store een productie-token), dan probeert hij de andere omgeving en onthoudt
 * die bij het apparaat. Zo werkt het na een wissel tussen Xcode en TestFlight meteen weer.
 */
async function npApns(d: { device_id: string; apns_token: string; sandbox: boolean }, payload: unknown, collapse: string) {
  const r = await apnsSend(d.apns_token, d.sandbox, payload, collapse, npTopic());
  if (r.ok || r.error !== "apns_BadDeviceToken") return r;
  const other = await apnsSend(d.apns_token, !d.sandbox, payload, collapse, npTopic());
  if (other.ok) await db.from("lrbeheer_noodpakket_devices").update({ sandbox: !d.sandbox }).eq("device_id", d.device_id);
  return other.ok ? other : r;
}

/** Bericht versturen: iPhone en iPad via APNs (nu), Android haalt het zelf op (noodpakket_messages). */
async function noodpakketSend(m: NpMessage) {
  const { data: row, error } = await db.from("lrbeheer_noodpakket_messages")
    .insert({ title: m.title, body: m.body, lang: m.lang, platform: m.platform, url: m.url }).select("id").single();
  if (error || !row) throw new Error(error?.message ?? "insert");
  const id = Number(row.id);
  let sent = 0, failed = 0;
  const errors: Record<string, number> = {};
  if (m.platform !== "android") {
    const gone: string[] = [];
    for (let from = 0; ; from += 500) {
      let q = db.from("lrbeheer_noodpakket_devices").select("device_id, apns_token, sandbox, lang, platform")
        .neq("platform", "android").not("apns_token", "is", null).order("device_id").range(from, from + 499);
      if (m.lang !== "all") q = q.eq("lang", m.lang);
      const { data, error: e } = await q;
      if (e) throw new Error(e.message);
      const devs = (data ?? []) as { device_id: string; apns_token: string; sandbox: boolean; lang: string; platform: string }[];
      for (let i = 0; i < devs.length; i += 50) {
        const chunk = devs.slice(i, i + 50).filter((d) => npTargets(m, d));
        const res = await Promise.all(chunk.map(async (d) => ({ d, r: await npApns(d, npPayload({ id, ...m }), `np-${id}`) })));
        for (const { d, r } of res) {
          if (r.ok) sent++;
          else { failed++; errors[r.error] = (errors[r.error] ?? 0) + 1; if (r.invalid) gone.push(d.device_id); }
        }
      }
      if (devs.length < 500) break;
    }
    if (gone.length) await db.from("lrbeheer_noodpakket_devices").delete().in("device_id", gone);
  }
  await db.from("lrbeheer_noodpakket_messages").update({ sent_apple: sent, failed_apple: failed, errors }).eq("id", id);
  await db.from("lrbeheer_events").insert({ env: "noodpakket", kind: "message", title: m.title, body: m.body, url: m.url, sent });
  if (failed) console.warn("noodpakket_send APNs:", JSON.stringify(errors));
  return { id, sent_apple: sent, failed_apple: failed, errors };
}

/** Testbericht: alleen naar de apparaten met LRbeheer (zelfde tekst, zodat je ziet hoe het eruitziet). */
async function noodpakketTest(m: NpMessage) {
  const { data, error } = await db.from("lrbeheer_devices").select("device_id, token, sandbox").limit(50);
  if (error) throw new Error(error.message);
  let sent = 0, failed = 0;
  const errors: Record<string, number> = {};
  for (const d of (data ?? []) as Device[]) {
    const r = await apnsSend(d.token, d.sandbox, {
      aps: { alert: { title: `Test: ${m.title}`.slice(0, 120), body: m.body.slice(0, 240) }, sound: "default", "thread-id": "noodpakket" },
      lrenv: "noodpakket", kind: "message", url: "lrbeheer://noodpakket",
    }, "np-test");
    if (r.ok) sent++; else { failed++; errors[r.error] = (errors[r.error] ?? 0) + 1; }
  }
  return { test: true, sent, failed, errors };
}

// ---- toestand ----
async function getState<T>(key: string): Promise<T | null> {
  const { data } = await db.from("lrbeheer_state").select("value").eq("key", key).maybeSingle();
  return (data?.value ?? null) as T | null;
}
async function setState(key: string, value: unknown) {
  await db.from("lrbeheer_state").upsert({ key, value, updated_at: new Date().toISOString() });
}

// ---- bronnen ----
async function getJSON(url: string, github = false): Promise<unknown> {
  const headers: Record<string, string> = { "User-Agent": "lrbeheer-push", Accept: github ? "application/vnd.github+json" : "application/json" };
  if (github && env("GITHUB_TOKEN")) headers.Authorization = `Bearer ${env("GITHUB_TOKEN")}`;
  const r = await fetch(url, { headers, signal: AbortSignal.timeout(15000) });
  if (!r.ok) { await r.body?.cancel().catch(() => {}); throw new Error(`HTTP ${r.status}`); }
  return await r.json();
}

async function cron(forceBekendr = false) {
  const notices: Notice[] = [];
  const errors: string[] = [];
  const step = async (name: string, f: () => Promise<void>) => { try { await f(); } catch (e) { errors.push(`${name}: ${e instanceof Error ? e.message : "fout"}`); } };

  // LRvdLinden: store-check-logboek en nieuwe apps (openbare repo; de site zelf wordt niet aangeroepen)
  await step("store", async () => {
    const book = await getJSON("https://raw.githubusercontent.com/LRvdLinden/app.lrvdlinden/main/logs/store-check.json");
    const r = storeNotices(book, await getState<string>("store_last"));
    notices.push(...r.notices);
    if (r.newest) await setState("store_last", r.newest);
  });
  await step("apps", async () => {
    const apps = await getJSON("https://raw.githubusercontent.com/LRvdLinden/app.lrvdlinden/main/site/apps.json");
    const r = newAppNotices(apps, await getState<string[]>("apps_known"));
    notices.push(...r.notices);
    await setState("apps_known", r.ids);
  });
  // Deploys van beide sites (GitHub Actions)
  for (const [e, repo] of [["lrvdlinden", "LRvdLinden/app.lrvdlinden"], ["pixelforges", "LRvdLinden/pixelforges"]] as const) {
    await step(`deploy_${e}`, async () => {
      const d = await getJSON(`https://api.github.com/repos/${repo}/actions/runs?per_page=10`, true) as { workflow_runs?: unknown };
      const r = deployNotices(e, d.workflow_runs, await getState<number>(`deploy_${e}`));
      notices.push(...r.notices);
      if (r.newest !== null) await setState(`deploy_${e}`, r.newest);
    });
  }
  // PixelForges: wijziging van content.json (commit vanuit beheer)
  await step("content", async () => {
    const c = await getJSON("https://api.github.com/repos/LRvdLinden/pixelforges/commits?path=site/content.json&per_page=1", true);
    const r = contentNotice(c, await getState<string>("pf_content_sha"));
    if (r.notice) notices.push(r.notice);
    if (r.sha) await setState("pf_content_sha", r.sha);
  });
  // Tunr: perskit-downloads (direct) en elke dag om 20:00 het aantal nieuwe installaties van die dag
  await step("presskit", async () => {
    const last = await getState<number>("presskit_last");
    const { data, error } = await db.from("presskit_downloads").select("id, version").gt("id", last ?? 0).order("id").limit(50);
    if (error) throw new Error(error.code ?? "db");
    const rows = (data ?? []) as { id: number; version: string }[];
    if (last !== null) { const n = presskitNotice(last, rows); if (n) notices.push(n); }
    if (rows.length) await setState("presskit_last", rows[rows.length - 1].id);
    else if (last === null) {
      const { data: m } = await db.from("presskit_downloads").select("id").order("id", { ascending: false }).limit(1);
      await setState("presskit_last", Number(m?.[0]?.id ?? 0));
    }
  });
  await step("installs", async () => {
    const { day, hour } = amsterdam(new Date());
    if (hour < 20 || (await getState<string>("installs_day")) === day) return;
    const since = new Date(Date.now() - 24 * 3600_000).toISOString();
    const { data, error } = await db.from("installs").select("platform").gte("first_seen", since).limit(5000);
    if (error) throw new Error(error.code ?? "db");
    const by: Record<string, number> = {};
    for (const r of (data ?? []) as { platform: string }[]) by[r.platform] = (by[r.platform] ?? 0) + 1;
    const n = installsNotice(day, (data ?? []).length, by);
    if (n) notices.push(n);
    await setState("installs_day", day);
  });

  // Bekendr: downloads (elk uur)
  await step("bekendr", async () => {
    const { day, hour } = amsterdam(new Date());
    const stamp = `${day}T${hour}`;
    if (!forceBekendr && (await getState<string>("bekendr_hour")) === stamp) return;
    await setState("bekendr_hour", stamp);
    await bekendrSync(day);
  });

  // Noodpakket: downloads (elk uur)
  await step("noodpakket", async () => {
    const { day, hour } = amsterdam(new Date());
    const stamp = `${day}T${hour}`;
    if (!forceBekendr && (await getState<string>("noodpakket_hour")) === stamp) return;
    await setState("noodpakket_hour", stamp);
    await syncDownloads(NOODPAKKET_DL, day);
  });

  // Pairr: downloads (elk uur, alleen Apple)
  await step("pairr", async () => {
    const { day, hour } = amsterdam(new Date());
    const stamp = `${day}T${hour}`;
    if (!forceBekendr && (await getState<string>("pairr_hour")) === stamp) return;
    await setState("pairr_hour", stamp);
    await syncDownloads(PAIRR_DL, day);
  });

  // Standr: Apple-downloads (elk uur; de website telt zelf via standr_hit)
  await step("standr", async () => {
    const { day, hour } = amsterdam(new Date());
    const stamp = `${day}T${hour}`;
    if (!forceBekendr && (await getState<string>("standr_hour")) === stamp) return;
    await setState("standr_hour", stamp);
    await syncDownloads(STANDR_DL, day);
  });
  // Standr: nieuwe versie op Android of in de App Store → update-melding (elk uur)
  await step("standr_update", async () => {
    const { day, hour } = amsterdam(new Date());
    const stamp = `${day}T${hour}`;
    if (!forceBekendr && (await getState<string>("standr_update_hour")) === stamp) return;
    await setState("standr_update_hour", stamp);
    await standrUpdateCheck();
  });
  // Standr: nieuwe accounts → melding (elke run, dus binnen een paar minuten)
  await step("standr_accounts", async () => { await standrAccountsCheck(); });

  const res = await deliver(notices);
  if (errors.length) console.error("lrbeheer", "cron", errors.join("; "));
  const bekendr = errors.find((e) => e.startsWith("bekendr:"))?.slice(9).trim() ?? "ok";
  const noodpakket = errors.find((e) => e.startsWith("noodpakket:"))?.slice(12).trim() ?? "ok";
  const pairr = errors.find((e) => e.startsWith("pairr:"))?.slice(7).trim() ?? "ok";
  const standr = errors.find((e) => e.startsWith("standr:") || e.startsWith("standr_update:")) ?? "ok";
  return { notices: notices.length, ...res, errors: errors.length, bekendr, noodpakket, pairr, standr };
}

Deno.serve(async (req) => {
  const origin = req.headers.get("Origin");
  const web = !!origin && origin in WEB_ACTIONS;
  if (req.method === "OPTIONS") return web ? new Response(null, { status: 204, headers: corsFor(origin!) }) : json({ error: "forbidden" }, 403);
  if (req.method !== "POST") return json({ error: "method_not_allowed" }, 405);
  // geen browsers, behalve de web-beheren van Bekendr, Noodpakket en Pairr voor hun eigen acties; de apps en de cron sturen geen Origin
  if (origin && !web) return json({ error: "forbidden" }, 403);
  let body: Record<string, unknown>;
  try {
    const t = await req.text();
    if (t.length > 8192) return json({ error: "too_large" }, 413);
    const b = JSON.parse(t || "{}");
    if (!b || typeof b !== "object" || Array.isArray(b)) return json({ error: "bad_json" }, 400);
    body = b;
  } catch { return json({ error: "bad_json" }, 400); }
  const action = typeof body.action === "string" ? body.action : "";
  if (web && !WEB_ACTIONS[origin!](action)) return json({ error: "forbidden" }, 403);
  const cors: Record<string, string> = web ? corsFor(origin!) : {};

  try {
    if (action === "bekendr_login") {
      const user = typeof body.user === "string" ? body.user.trim() : "";
      const pass = typeof body.password === "string" ? body.password : "";
      const secret = await bekendrSecret();
      const okUser = await sameSecret(user, env("BEHEER_APP_USER"));
      const okPass = await sameSecret(pass, env("BEHEER_APP_PASSWORD"));
      if (!secret || !okUser || !okPass) {
        await new Promise((r) => setTimeout(r, 700));
        return json({ error: secret ? "unauthorized" : "not_configured" }, secret ? 401 : 503, cors);
      }
      return json({ ok: true, ...(await makeBekendrToken(secret)) }, 200, cors);
    }
    if (action === "bekendr_feedback") {
      if (web) return json({ error: "forbidden" }, 403, cors);
      const f = cleanFeedback(body);
      if (typeof f === "string") return json({ error: f }, 400);
      const device_hash = [...await hmac(await bekendrSecret() || "bekendr", `device|${f.device}`)].slice(0, 16).map((b) => b.toString(16).padStart(2, "0")).join("");
      const since = new Date(Date.now() - 3600_000).toISOString();
      const { count } = await db.from("lrbeheer_bekendr_feedback").select("id", { count: "exact", head: true }).eq("device_hash", device_hash).gte("at", since);
      if ((count ?? 0) >= 10) return json({ error: "too_many" }, 429);
      const { device: _d, ...rest } = f;
      const { error } = await db.from("lrbeheer_bekendr_feedback").insert({ ...rest, device_hash });
      if (error) throw new Error(error.message);
      return json({ ok: true });
    }
    if (action === "bekendr_feedback_list" || action === "bekendr_feedback_update") {
      if (!(await readBekendrToken(await bekendrSecret(), bearer(req.headers)))) return json({ error: "unauthorized" }, 401, cors);
      if (action === "bekendr_feedback_list") {
        const status = typeof body.status === "string" && (FEEDBACK_STATUS as readonly string[]).includes(body.status) ? body.status : null;
        let q = db.from("lrbeheer_bekendr_feedback")
          .select("id, at, notice_id, notice_title, notice_url, reason, message, platform, app_version, status, handled_at")
          .order("at", { ascending: false }).limit(200);
        if (status) q = q.eq("status", status);
        const { data, error } = await q;
        if (error) throw new Error(error.message);
        return json({ ok: true, items: data ?? [], open: await feedbackOpen() }, 200, cors);
      }
      const id = Number(body.id);
      if (!Number.isInteger(id) || id <= 0) return json({ error: "bad_id" }, 400, cors);
      if (body.delete === true) {
        const { error } = await db.from("lrbeheer_bekendr_feedback").delete().eq("id", id);
        if (error) throw new Error(error.message);
      } else {
        const status = String(body.status ?? "");
        if (!(FEEDBACK_STATUS as readonly string[]).includes(status)) return json({ error: "bad_status" }, 400, cors);
        const { error } = await db.from("lrbeheer_bekendr_feedback")
          .update({ status, handled_at: status === "afgehandeld" ? new Date().toISOString() : null }).eq("id", id);
        if (error) throw new Error(error.message);
      }
      return json({ ok: true, open: await feedbackOpen() }, 200, cors);
    }
    if (action === "bekendr_stats") {
      if (!(await readBekendrToken(await bekendrSecret(), bearer(req.headers)))) return json({ error: "unauthorized" }, 401, cors);
      return json(await bekendrStats(), 200, cors);
    }

    // ---- Noodpakket ----
    if (action === "noodpakket_login") {
      const user = typeof body.user === "string" ? body.user.trim() : "";
      const pass = typeof body.password === "string" ? body.password : "";
      const secret = await noodpakketSecret();
      const okUser = await sameSecret(user, env("BEHEER_APP_USER"));
      const okPass = await sameSecret(pass, env("BEHEER_APP_PASSWORD"));
      if (!secret || !okUser || !okPass) {
        await new Promise((r) => setTimeout(r, 700));
        return json({ error: secret ? "unauthorized" : "not_configured" }, secret ? 401 : 503, cors);
      }
      return json({ ok: true, ...(await makeScopedToken(secret, "noodpakket")) }, 200, cors);
    }
    if (action === "noodpakket_stats" || action === "noodpakket_send" || action === "noodpakket_message_delete") {
      if (!(await readScopedToken(await noodpakketSecret(), "noodpakket", bearer(req.headers)))) return json({ error: "unauthorized" }, 401, cors);
      if (action === "noodpakket_stats") return json(await noodpakketStats(), 200, cors);
      if (action === "noodpakket_send") {
        const m = cleanNpMessage(body);
        if (typeof m === "string") return json({ error: m }, 400, cors);
        if (body.test === true) return json({ ok: true, ...(await noodpakketTest(m)) }, 200, cors);
        // niet per ongeluk twee keer hetzelfde bericht binnen 10 minuten
        const since = new Date(Date.now() - 10 * 60_000).toISOString();
        const { count } = await db.from("lrbeheer_noodpakket_messages").select("id", { count: "exact", head: true })
          .eq("title", m.title).eq("body", m.body).gte("at", since);
        if ((count ?? 0) > 0) return json({ error: "duplicate" }, 409, cors);
        return json({ ok: true, ...(await noodpakketSend(m)) }, 200, cors);
      }
      const id = Number(body.id);
      if (!Number.isInteger(id) || id <= 0) return json({ error: "bad_id" }, 400, cors);
      const { error } = await db.from("lrbeheer_noodpakket_messages").update({ withdrawn: true }).eq("id", id);
      if (error) throw new Error(error.message);
      return json({ ok: true }, 200, cors);
    }
    if (action === "noodpakket_register") {
      const d = cleanNpRegister(body);
      if (typeof d === "string") return json({ error: d }, 400);
      const now = new Date().toISOString();
      const { error } = await db.from("lrbeheer_noodpakket_devices").upsert({ ...d, updated_at: now, last_seen: now });
      if (error) throw new Error(error.message);
      if (d.apns_token) await db.from("lrbeheer_noodpakket_devices").delete().eq("apns_token", d.apns_token).neq("device_id", d.device_id);
      return json({ ok: true });
    }
    if (action === "noodpakket_unregister") {
      const id = typeof body.device_id === "string" ? body.device_id : "";
      if (!/^[A-Za-z0-9-]{8,64}$/.test(id)) return json({ error: "bad_device_id" }, 400);
      await db.from("lrbeheer_noodpakket_devices").delete().eq("device_id", id);
      return json({ ok: true });
    }
    if (action === "noodpakket_messages") {
      const d = cleanNpRegister({ ...body, platform: "android" });
      if (typeof d === "string") return json({ error: d }, 400);
      const now = new Date().toISOString();
      await db.from("lrbeheer_noodpakket_devices").upsert({ ...d, updated_at: now, last_seen: now });
      const after = Number.isInteger(body.after) && (body.after as number) >= 0 ? body.after as number : 0;
      const since = new Date(Date.now() - NP_MESSAGE_DAYS * 86400_000).toISOString();
      const { data, error } = await db.from("lrbeheer_noodpakket_messages")
        .select("id, at, title, body, url, lang, platform").eq("withdrawn", false).gte("at", since).gt("id", after)
        .order("id", { ascending: true }).limit(20);
      if (error) throw new Error(error.message);
      const rows = (data ?? []) as { id: number; at: string; title: string; body: string; url: string; lang: string; platform: string }[];
      // eerste keer ophalen: geen oude berichten tonen, alleen onthouden waar we zijn
      if (after === 0) {
        const { data: top } = await db.from("lrbeheer_noodpakket_messages").select("id").order("id", { ascending: false }).limit(1);
        return json({ ok: true, messages: [], latest: Number(top?.[0]?.id ?? 0) });
      }
      const mine = rows.filter((m) => npTargets(m, d));
      const latest = rows.length ? rows[rows.length - 1].id : after;
      if (mine.length) {
        await db.rpc("lrbeheer_noodpakket_fetched", { ids: mine.map((m) => m.id) });
      }
      return json({ ok: true, messages: mine.slice(-5).map(({ id, at, title, body, url }) => ({ id, at, title, body, url })), latest });
    }

    // ---- Pairr ----
    if (action === "pairr_login") {
      const user = typeof body.user === "string" ? body.user.trim() : "";
      const pass = typeof body.password === "string" ? body.password : "";
      const secret = await pairrSecret();
      const okUser = await sameSecret(user, env("BEHEER_APP_USER"));
      const okPass = await sameSecret(pass, env("BEHEER_APP_PASSWORD"));
      if (!secret || !okUser || !okPass) {
        await new Promise((r) => setTimeout(r, 700));
        return json({ error: secret ? "unauthorized" : "not_configured" }, secret ? 401 : 503, cors);
      }
      return json({ ok: true, ...(await makeScopedToken(secret, "pairr")) }, 200, cors);
    }
    if (action === "pairr_stats") {
      if (!(await readScopedToken(await pairrSecret(), "pairr", bearer(req.headers)))) return json({ error: "unauthorized" }, 401, cors);
      return json(await pairrStats(), 200, cors);
    }

    // ---- Standr ----
    if (action === "standr_hit") {
      if (!web || origin !== STANDR_ORIGIN) return json({ error: "forbidden" }, 403);
      try { await standrHit(req, body); } catch (e) { console.error("lrbeheer", "standr_hit", e instanceof Error ? e.name : "fout"); }
      return new Response(null, { status: 204, headers: { ...cors, "Cache-Control": "no-store" } });
    }
    if (action === "standr_login") {
      const user = typeof body.user === "string" ? body.user.trim() : "";
      const pass = typeof body.password === "string" ? body.password : "";
      const secret = await standrSecret();
      const okUser = await sameSecret(user, env("BEHEER_APP_USER"));
      const okPass = await sameSecret(pass, env("BEHEER_APP_PASSWORD"));
      if (!secret || !okUser || !okPass) {
        await new Promise((r) => setTimeout(r, 700));
        return json({ error: secret ? "unauthorized" : "not_configured" }, secret ? 401 : 503, cors);
      }
      return json({ ok: true, ...(await makeScopedToken(secret, "standr")) }, 200, cors);
    }
    if (action === "standr_stats") {
      if (!(await readScopedToken(await standrSecret(), "standr", bearer(req.headers)))) return json({ error: "unauthorized" }, 401, cors);
      return json(await standrStats(), 200, cors);
    }
    if (STANDR_ACCOUNTS.includes(action)) {
      if (!(await readScopedToken(await standrSecret(), "standr", bearer(req.headers)))) return json({ error: "unauthorized" }, 401, cors);
      if (action === "standr_beheer_register") {
        const r = cleanStandrBeheerRegister(body);
        if (typeof r === "string") return json({ error: r }, 400, cors);
        const { error } = await db.from("lrbeheer_standrbeheer_devices").upsert({ ...r, updated_at: new Date().toISOString() });
        if (error) throw new Error(error.message);
        await db.from("lrbeheer_standrbeheer_devices").delete().eq("token", r.token).neq("device_id", r.device_id);
        return json({ ok: true, kinds: r.kinds }, 200, cors);
      }
      if (action === "standr_beheer_unregister") {
        const id = typeof body.device_id === "string" ? body.device_id : "";
        await db.from("lrbeheer_standrbeheer_devices").delete().eq("device_id", id);
        return json({ ok: true }, 200, cors);
      }
      if (!standrDb()) return json({ error: "not_configured" }, 503, cors);
      if (action === "standr_accounts_list") {
        const users = await standrUsers();
        const now = Date.now();
        const res = filterAccounts(users, body.search, body.filter, body.page, now);
        const counts = await standrReadingCounts(res.accounts.map((a) => a.id));
        return json({ ok: true, totals: accountTotals(users, now), ...res,
          accounts: res.accounts.map((a) => ({ ...a, readings: counts[a.id] ?? 0 })) }, 200, cors);
      }
      const id = body.id;
      if (!isUuid(id)) return json({ error: "bad_id" }, 400, cors);
      const user = await standrUser(id);
      if (!user) return json({ error: "not_found" }, 404, cors);
      if (action === "standr_account_block") {
        if (typeof body.blocked !== "boolean") return json({ error: "bad_blocked" }, 400, cors);
        // Blokkeren = ban (100 jaar): inloggen en tokens vernieuwen lukt niet meer. Een al uitgegeven toegangstoken blijft
        // tot het verloopt geldig (hoogstens een uur); daarna is het account echt dicht.
        const r = await standrAuth(`admin/users/${id}`, { method: "PUT", body: JSON.stringify({ ban_duration: body.blocked ? "876000h" : "none" }) });
        if (r.status !== 200) return json({ error: "block_failed" }, 502, cors);
        await accountEvent(body.blocked ? "Account geblokkeerd" : "Account gedeblokkeerd", id);
        return json({ ok: true, blocked: body.blocked }, 200, cors);
      }
      if (action === "standr_account_reset") {
        if (!user.email) return json({ error: "no_email" }, 400, cors);
        const redirect = encodeURIComponent("https://standr.lrvdlinden.app/account/bevestigen/");
        const r = await standrAuth(`recover?redirect_to=${redirect}`, { method: "POST", body: JSON.stringify({ email: user.email }) });
        if (r.status !== 200) return json({ error: recoverError(r.status, r.text) }, r.status === 429 ? 429 : 502, cors);
        await accountEvent("Wachtwoord-reset verstuurd", id);
        return json({ ok: true }, 200, cors);
      }
      // standr_account_delete: confirm moet exact het e-mailadres zijn; gegevens gaan mee (on delete cascade).
      const confirm = typeof body.confirm === "string" ? body.confirm.trim().toLowerCase() : "";
      if (!user.email || confirm !== user.email.toLowerCase()) return json({ error: "confirm_mismatch" }, 400, cors);
      const r = await standrAuth(`admin/users/${id}`, { method: "DELETE" });
      if (r.status !== 200 && r.status !== 204) return json({ error: "delete_failed" }, 502, cors);
      await accountEvent("Account verwijderd", id);
      return json({ ok: true }, 200, cors);
    }

    if (STANDR_CATALOG.includes(action)) {
      if (!(await readScopedToken(await standrSecret(), "standr", bearer(req.headers)))) return json({ error: "unauthorized" }, 401, cors);
      if (!standrDb()) return json({ error: "not_configured" }, 503, cors);
      if (action === "standr_catalog_list") return json({ ok: true, ...(await standrCatalogList()) }, 200, cors);
      if (action === "standr_catalog_save") {
        const row = cleanCatalogRow(body.row);
        if (typeof row === "string") return json({ error: row }, 400, cors);
        // nieuw tarief met een naam die in dat jaar al bestaat: dat bestaande tarief bijwerken (uniek op voorziening, naam, jaar)
        const given = body.row && typeof body.row === "object" ? (body.row as Record<string, unknown>).id : undefined;
        if (!given) {
          const same = await standrRest(`standr_catalog?select=id&utility=eq.${row.utility}&year=eq.${row.year}&name=ilike.${encodeURIComponent(row.name.replace(/[%_*,()]/g, ""))}`) as { id: string }[];
          if (same?.[0]?.id) row.id = same[0].id;
        }
        await standrRest("standr_catalog?on_conflict=id", {
          method: "POST", headers: { Prefer: "resolution=merge-duplicates,return=minimal" }, body: JSON.stringify([row]),
        });
        await catalogEvent("Tarief opgeslagen", `${row.name} (${row.utility}, ${row.year})`);
        return json({ ok: true, id: row.id }, 200, cors);
      }
      if (action === "standr_catalog_copy_year") {
        const from = Number(body.from_year), to = Number(body.to_year);
        if (!Number.isInteger(from) || !Number.isInteger(to) || from < 2020 || to > 2100 || from === to) return json({ error: "bad_year" }, 400, cors);
        const utility = typeof body.utility === "string" && (CATALOG_UTILITIES as readonly string[]).includes(body.utility) ? body.utility : undefined;
        const { rows } = await standrCatalogList();
        const existing = new Set(rows.filter((r) => r.year === to).map((r) => r.id));
        const copies = copyCatalogYear(rows.map((r) => {
          const c = cleanCatalogRow(r);
          return typeof c === "string" ? null : c;
        }).filter((r): r is CatalogRow => r !== null), from, to, existing, utility);
        if (copies.length) {
          await standrRest("standr_catalog?on_conflict=id", {
            method: "POST", headers: { Prefer: "resolution=ignore-duplicates,return=minimal" }, body: JSON.stringify(copies),
          });
        }
        await catalogEvent("Tarieven gekopieerd", `${copies.length} tarieven van ${from} naar ${to}${utility ? ` (${utility})` : ""}`);
        return json({ ok: true, copied: copies.length }, 200, cors);
      }
      // standr_catalog_toggle: nooit verwijderen, alleen aan of uit
      const id = typeof body.id === "string" ? body.id : "";
      if (!/^(stroom|gas|water|warmte):[a-z0-9-]{1,48}:\d{4}$/.test(id) || typeof body.active !== "boolean") return json({ error: "bad_id" }, 400, cors);
      await standrRest(`standr_catalog?id=eq.${encodeURIComponent(id)}`, {
        method: "PATCH", headers: { Prefer: "return=minimal" }, body: JSON.stringify({ active: body.active }),
      });
      await catalogEvent(body.active ? "Tarief aangezet" : "Tarief uitgezet", id);
      return json({ ok: true }, 200, cors);
    }
    if (STANDR_ADMIN.includes(action)) {
      if (!(await readScopedToken(await standrSecret(), "standr", bearer(req.headers)))) return json({ error: "unauthorized" }, 401, cors);
      if (action === "standr_push_overview") return json(await standrPushOverview(), 200, cors);
      if (action === "standr_push_settings") {
        for (const k of ["apple", "android"] as const) {
          const v = body[`auto_${k}`];
          if (typeof v === "boolean") await setState(`standr_auto_${k}`, v);
        }
        return json({ ok: true, auto: { apple: await standrAuto("apple"), android: await standrAuto("android") } }, 200, cors);
      }
      if (action === "standr_push_test") {
        const id = typeof body.device_id === "string" && /^[A-Za-z0-9-]{8,64}$/.test(body.device_id) ? body.device_id : null;
        return json({ ok: true, ...(await standrPushTest(id)) }, 200, cors);
      }
      if (action === "standr_send") {
        const m = cleanStandrMessage(body);
        if (typeof m === "string") return json({ error: m }, 400, cors);
        // niet per ongeluk twee keer hetzelfde bericht binnen 10 minuten
        const since = new Date(Date.now() - 10 * 60_000).toISOString();
        const { count } = await db.from("lrbeheer_standr_messages").select("id", { count: "exact", head: true })
          .eq("title", m.title).eq("body", m.body).gte("at", since);
        if ((count ?? 0) > 0) return json({ error: "duplicate" }, 409, cors);
        const msg: StandrMessage = m;
        return json({ ok: true, ...(await standrDeliver({ kind: "message", ...msg, version: "", build: 0 })) }, 200, cors);
      }
      const id = Number(body.id);
      if (!Number.isInteger(id) || id <= 0) return json({ error: "bad_id" }, 400, cors);
      const { error } = await db.from("lrbeheer_standr_messages").update({ cancelled: true }).eq("id", id);
      if (error) throw new Error(error.message);
      return json({ ok: true }, 200, cors);
    }
    if (action === "standr_register") {
      const d = cleanStandrRegister(body);
      if (typeof d === "string") return json({ error: d }, 400);
      if (d.platform === "android") return json({ error: "bad_platform" }, 400);
      const now = new Date().toISOString();
      const { error } = await db.from("lrbeheer_standr_devices").upsert({ ...d, last_seen: now });
      if (error) throw new Error(error.message);
      if (d.apns_token) await db.from("lrbeheer_standr_devices").delete().eq("apns_token", d.apns_token).neq("device_id", d.device_id);
      return json({ ok: true });
    }
    if (action === "standr_unregister") {
      const id = typeof body.device_id === "string" ? body.device_id : "";
      if (!/^[A-Za-z0-9-]{8,64}$/.test(id)) return json({ error: "bad_device_id" }, 400);
      await db.from("lrbeheer_standr_devices").delete().eq("device_id", id);
      return json({ ok: true });
    }
    if (action === "standr_messages") {
      const d = cleanStandrRegister({ ...body, platform: "android" });
      if (typeof d === "string") return json({ error: d }, 400);
      const now = new Date().toISOString();
      await db.from("lrbeheer_standr_devices").upsert({ ...d, last_seen: now });
      const after = Number.isInteger(body.after) && (body.after as number) >= 0 ? body.after as number : 0;
      // eerste keer ophalen: geen oude berichten tonen, alleen onthouden waar we zijn
      if (after === 0) {
        const { data: top } = await db.from("lrbeheer_standr_messages").select("id").order("id", { ascending: false }).limit(1);
        return json({ ok: true, messages: [], latest: Number(top?.[0]?.id ?? 0) });
      }
      const since = new Date(Date.now() - STANDR_MESSAGE_DAYS * 86400_000).toISOString();
      const { data, error } = await db.from("lrbeheer_standr_messages")
        .select("id, at, kind, platform, title, body, url, version, build").eq("cancelled", false).gte("at", since).gt("id", after)
        .in("platform", ["android", "all"]).order("id", { ascending: true }).limit(20);
      if (error) throw new Error(error.message);
      const rows = (data ?? []) as { id: number; at: string; kind: string; platform: string; title: string; body: string; url: string; version: string; build: number }[];
      const mine = rows.filter((m) => standrTargets(m, d));
      const { data: top } = await db.from("lrbeheer_standr_messages").select("id").order("id", { ascending: false }).limit(1);
      const latest = Math.max(after, Number(top?.[0]?.id ?? 0));
      if (mine.length) await db.rpc("lrbeheer_standr_fetched", { ids: mine.map((m) => m.id) });
      return json({
        ok: true,
        messages: mine.slice(-5).map(({ id, at, kind, title, body, url, version, build }) => ({ id, kind, title, body, url, version, build, created_at: at })),
        latest,
      });
    }

    if (action === "cron") {
      if (!(await sameSecret(req.headers.get("x-lrbeheer-cron"), env("LRBEHEER_CRON_SECRET")))) return json({ error: "unauthorized" }, 401);
      return json({ ok: true, ...(await cron(body.force_bekendr === true)) });
    }
    if (action === "notify") {
      const given = req.headers.get("x-lrbeheer-secret");
      const full = await sameSecret(given, env("LRBEHEER_NOTIFY_SECRET"));
      // lrvdlinden.app (contactformulier): sleutel afgeleid van de gedeelde beheer-inlog, alleen voor env lrvdlinden
      const site = !full && body.env === "lrvdlinden" &&
        await sameSecret(given, await siteNotifyKey(env("BEHEER_APP_PASSWORD"), "lrvdlinden"));
      if (!full && !site) return json({ error: "unauthorized" }, 401);
      const n = cleanNotify(body);
      if (typeof n === "string") return json({ error: n }, 400);
      return json({ ok: true, ...(await deliver([n])) });
    }

    if (!(await validToken(bearer(req.headers)))) return json({ error: "unauthorized" }, 401);
    switch (action) {
      case "register": {
        const r = cleanRegister(body);
        if (typeof r === "string") return json({ error: r }, 400);
        const { error } = await db.from("lrbeheer_devices").upsert({
          device_id: r.device_id, token: r.token, sandbox: r.sandbox, platform: r.platform, app_build: r.app_build,
          prefs: r.prefs, updated_at: new Date().toISOString(),
        });
        if (error) throw new Error(error.message);
        // hetzelfde token bij een ander device_id (app opnieuw geïnstalleerd) weghalen
        await db.from("lrbeheer_devices").delete().eq("token", r.token).neq("device_id", r.device_id);
        return json({ ok: true, prefs: r.prefs });
      }
      case "prefs": {
        const id = typeof body.device_id === "string" ? body.device_id : "";
        const { data, error } = await db.from("lrbeheer_devices").update({ prefs: cleanPrefs(body.prefs), updated_at: new Date().toISOString() }).eq("device_id", id).select("device_id");
        if (error) throw new Error(error.message);
        return data?.length ? json({ ok: true }) : json({ error: "not_registered" }, 404);
      }
      case "unregister": {
        await db.from("lrbeheer_devices").delete().eq("device_id", String(body.device_id ?? ""));
        return json({ ok: true });
      }
      case "test": {
        const { data } = await db.from("lrbeheer_devices").select("token, sandbox").eq("device_id", String(body.device_id ?? "")).maybeSingle();
        if (!data) return json({ error: "not_registered" }, 404);
        const r = await apnsSend(data.token, data.sandbox, payload({
          env: "lrvdlinden", kind: "store", key: "test", title: "LRbeheer", body: "Testmelding: pushmeldingen werken.", url: "lrbeheer://lrvdlinden",
        }));
        return r.ok ? json({ ok: true }) : json({ error: r.error }, 502);
      }
      case "history": {
        const { data, error } = await db.from("lrbeheer_events").select("at, env, kind, title, body, sent").order("at", { ascending: false }).limit(50);
        if (error) throw new Error(error.message);
        return json({ ok: true, events: data ?? [] });
      }
      default:
        return json({ error: "unknown_action" }, 400);
    }
  } catch (e) {
    console.error("lrbeheer", action, e instanceof Error ? e.name : "fout");
    return json({ error: "server_error" }, 500, cors);
  }
});
