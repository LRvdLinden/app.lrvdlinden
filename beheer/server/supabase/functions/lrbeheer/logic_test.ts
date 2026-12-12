// deno test supabase/functions/lrbeheer/logic_test.ts
import { assert, assertEquals } from "jsr:@std/assert@1";
import {
  apnsResult, b64u, cleanNotify, siteNotifyKey, cleanPrefs, cleanRegister, contentNotice, defaultPrefs, deployNotices, hmac, installsNotice,
  newAppNotices, payload, readTunrToken, storeNotices, wants,
} from "./logic.ts";

const enc = new TextEncoder();
async function tunrToken(secret: string, v: number, e: number) {
  const p = b64u(enc.encode(JSON.stringify({ v, e, s: "admin" })));
  return `${p}.${b64u(await hmac(secret, p))}`;
}

Deno.test("Tunr-token: geldig, verlopen, verkeerde sleutel", async () => {
  const now = Date.now(), e = Math.floor(now / 1000) + 3600;
  const t = await tunrToken("geheim", 3, e);
  assertEquals(await readTunrToken("geheim", t, now), { v: 3, e });
  assertEquals(await readTunrToken("anders", t, now), null);
  assertEquals(await readTunrToken("geheim", t, (e + 1) * 1000), null);
  assertEquals(await readTunrToken("geheim", "x.y", now), null);
});

Deno.test("prefs: onbekend weg, ontbrekend aan", () => {
  const p = cleanPrefs({ lrvdlinden: { store: false, x: true }, foo: {} });
  assertEquals(p.lrvdlinden, { store: false, deploy: true, contact: true });
  assertEquals(p.tunr, defaultPrefs().tunr);
  assert(!wants({ lrvdlinden: { store: false } }, "lrvdlinden", "store"));
  assert(wants({}, "pixelforges", "contact"));
});

Deno.test("register: controle", () => {
  const ok = cleanRegister({ device_id: "ABCDEFGH-1234", apns_token: "A".repeat(64), platform: "ios", sandbox: true, app_build: 1 });
  assert(typeof ok !== "string");
  if (typeof ok !== "string") assertEquals(ok.token, "a".repeat(64));
  assertEquals(cleanRegister({ device_id: "x", apns_token: "a".repeat(64), platform: "ios" }), "bad_device_id");
  assertEquals(cleanRegister({ device_id: "ABCDEFGH", apns_token: "zz", platform: "ios" }), "bad_apns_token");
  assertEquals(cleanRegister({ device_id: "ABCDEFGH", apns_token: "a".repeat(64), platform: "android" }), "bad_platform");
});

Deno.test("store-check: eerste keer niets, daarna alleen nieuwe runs met wijzigingen", () => {
  const book = { runs: [
    { id: "3", time: "2026-11-05T20:46:55+00:00", mode: "nieuw", changed: false, lines: [] },
    { id: "2", time: "2026-11-05T20:46:08+00:00", mode: "bijwerken", changed: true, lines: ["Weekdot: versie 1.0.3"] },
    { id: "1", time: "2026-11-04T08:00:00+00:00", mode: "alles", changed: true, lines: ["Oud"] },
  ] };
  assertEquals(storeNotices(book, null), { notices: [], newest: "3" });
  const r = storeNotices(book, "1");
  assertEquals(r.notices.length, 1);
  assertEquals(r.notices[0].body, "Weekdot: versie 1.0.3");
  assertEquals(r.notices[0].env, "lrvdlinden");
  assertEquals(storeNotices(book, "3").notices.length, 0);
});

Deno.test("nieuwe apps", () => {
  const apps = { apps: [{ id: "a", name: "A" }, { id: "b", name: "B" }] };
  assertEquals(newAppNotices(apps, null).notices.length, 0);
  const r = newAppNotices(apps, ["a"]);
  assertEquals(r.notices.map((n) => n.body), ["B"]);
  assertEquals(r.ids, ["a", "b"]);
});

Deno.test("deploys: alleen afgeronde release-runs na de vorige", () => {
  const runs = [
    { id: 12, name: "Release site", status: "completed", conclusion: "failure", display_title: "Beheer: X bijgewerkt" },
    { id: 11, name: "Release site", status: "completed", conclusion: "success", display_title: "ok" },
    { id: 13, name: "Store-check", status: "completed", conclusion: "success" },
    { id: 14, name: "Release site", status: "in_progress" },
  ];
  assertEquals(deployNotices("pixelforges", runs, null).notices.length, 0);
  const r = deployNotices("pixelforges", runs, 10);
  assertEquals(r.notices.map((n) => n.title), ["pixelforges.nl is bijgewerkt", "Deploy van pixelforges.nl mislukt"]);
  assertEquals(r.newest, 13);
});

Deno.test("content.json-commit", () => {
  const c = [{ sha: "abc", commit: { message: "Bijgewerkt via beheer\n\nmeer" } }];
  assertEquals(contentNotice(c, null).notice, null);
  assertEquals(contentNotice(c, "abc").notice, null);
  assertEquals(contentNotice(c, "old").notice?.body, "Bijgewerkt via beheer");
});

Deno.test("installaties en payload", () => {
  assertEquals(installsNotice("2026-11-06", 0, {}), null);
  const n = installsNotice("2026-11-06", 3, { ios: 2, android: 1 })!;
  assertEquals(n.title, "Tunr: 3 nieuwe installaties");
  const p = payload(n);
  assertEquals(p.lrenv, "tunr");
  assertEquals(p.aps["thread-id"], "tunr");
});

Deno.test("notify en APNs-uitkomst", () => {
  assertEquals(cleanNotify({ env: "x", kind: "deploy", title: "t" }), "bad_env");
  assertEquals(cleanNotify({ env: "pixelforges", kind: "x", title: "t" }), "bad_kind");
  const n = cleanNotify({ env: "pixelforges", kind: "contact", title: "Nieuwe aanvraag", url: "javascript:alert(1)" });
  assert(typeof n !== "string" && n.url === "lrbeheer://pixelforges");
  assertEquals(apnsResult(200, ""), { ok: true });
  assertEquals(apnsResult(400, "DeviceTokenNotForTopic"), { ok: false, invalid: false, error: "apns_DeviceTokenNotForTopic" });
  assertEquals(apnsResult(410, "Unregistered"), { ok: false, invalid: true, error: "apns_Unregistered" });
});

// ---- Bekendr ----
import {
  androidStep, apkReleases, appleDaysToFetch, bekendrSummary, makeBekendrToken, parseSalesReport, readBekendrToken, salesDevice, salesKind,
} from "./logic.ts";

Deno.test("Bekendr-token: geldig, verlopen, verkeerde sleutel", async () => {
  const now = Date.now();
  const { token, expires } = await makeBekendrToken("geheim", now);
  assert(expires > now / 1000);
  assertEquals(await readBekendrToken("geheim", token, now), true);
  assertEquals(await readBekendrToken("anders", token, now), false);
  assertEquals(await readBekendrToken("geheim", token, (expires + 1) * 1000), false);
  assertEquals(await readBekendrToken("", token, now), false);
  assertEquals(await readBekendrToken("geheim", "x.y", now), false);
});

Deno.test("Verkoopoverzicht: soorten en apparaten", () => {
  assertEquals(salesKind("1F"), "download");
  assertEquals(salesKind("F1"), "download");
  assertEquals(salesKind("3T"), "redownload");
  assertEquals(salesKind("7"), "update");
  assertEquals(salesKind("IA1"), null);
  assertEquals(salesDevice("Desktop", "F1"), "Mac");
  assertEquals(salesDevice("iPad", "1F"), "iPad");
  assertEquals(salesDevice("iPod touch", "1"), "iPhone");
});

Deno.test("Verkoopoverzicht: alleen Bekendr, opgeteld per apparaat", () => {
  const head = ["Provider", "SKU", "Title", "Product Type Identifier", "Units", "Apple Identifier", "Device", "Parent Identifier"].join("\t");
  const row = (title: string, type: string, units: string, device: string, parent = "") =>
    ["APPLE", "sku", title, type, units, "123", device, parent].join("\t");
  const tsv = [head, row("Bekendr", "1F", "3", "iPhone"), row("Bekendr", "1F", "2", "iPhone"), row("Bekendr", "1F", "1", "iPad"),
    row("Bekendr", "F1", "4", "Desktop"), row("Bekendr", "7F", "5", "iPhone"), row("Andere app", "1F", "9", "iPhone"),
    row("Bekendr", "IA1", "1", "iPhone", "parent")].join("\n");
  const rows = parseSalesReport(tsv, { title: "Bekendr" });
  const get = (d: string, k: string) => rows.find((r) => r.device === d && r.kind === k)?.units ?? 0;
  assertEquals(get("iPhone", "download"), 5);
  assertEquals(get("iPad", "download"), 1);
  assertEquals(get("Mac", "download"), 4);
  assertEquals(get("iPhone", "update"), 5);
  assertEquals(rows.length, 4);
  assertEquals(parseSalesReport(tsv, { appleId: "999" }).length, 0);
});

Deno.test("Android: releases en dagteller", () => {
  const r = apkReleases([
    { tag_name: "android-1.0.0-build7", published_at: "2026-11-09T10:00:00Z", assets: [{ name: "Bekendr.apk", download_count: 4 }, { name: "Bekendr-1.0.0-build7.apk", download_count: 2 }, { name: "notes.txt", download_count: 9 }] },
    { tag_name: "android-1.0.0-build4", published_at: "2026-11-08T10:00:00Z", assets: [{ name: "Bekendr-1.0.0-build4.apk", download_count: 3 }] },
    { tag_name: "v-ander", assets: [] },
  ]);
  assertEquals(r.map((x) => x.downloads), [6, 3]);
  let s = androidStep(null, "2026-11-09", 9);
  assertEquals(s.today, 0);
  s = androidStep(s.state, "2026-11-09", 12);
  assertEquals(s.today, 3);
  s = androidStep(s.state, "2026-11-10", 13);
  assertEquals(s.today, 1);
  assertEquals(s.state.base, 12);
});

Deno.test("Apple-dagen en overzicht", () => {
  assertEquals(appleDaysToFetch("2026-11-09", ["2026-11-08"], 3), ["2026-11-07", "2026-11-06"]);
  const sum = bekendrSummary([
    { day: "2026-11-08", source: "apple", device: "iPhone", kind: "download", units: 3 },
    { day: "2026-11-08", source: "apple", device: "Mac", kind: "download", units: 1 },
    { day: "2026-11-07", source: "apple", device: "iPad", kind: "update", units: 8 },
    { day: "2026-11-09", source: "android", device: "Android", kind: "download", units: 2 },
  ], "2026-11-09", 3);
  assertEquals(sum.apple.totals, { download: 4, redownload: 0, update: 8 });
  assertEquals(sum.apple.by_device, { iPhone: 3, Mac: 1 });
  assertEquals(sum.apple.last_day, "2026-11-08");
  assertEquals(sum.days.map((d) => d.day), ["2026-11-07", "2026-11-08", "2026-11-09"]);
  assertEquals(sum.days[1].iPhone, 3);
  assertEquals(sum.days[2].android, 2);
});

import { cleanFeedback } from "./logic.ts";
Deno.test("Feedback: controle", () => {
  const base = { notice_id: "gmb-2026-1", notice_title: "Dakkapel", notice_url: "https://zoek.officielebekendmakingen.nl/gmb-2026-1.html", reason: "locatie", message: "", platform: "ios", app_version: "1.0.0 (1)", device: "0F8A2C3E-1111-2222-3333-444455556666" };
  const ok = cleanFeedback(base);
  assert(typeof ok !== "string");
  assertEquals(cleanFeedback({ ...base, reason: "spam" }), "bad_reason");
  assertEquals(cleanFeedback({ ...base, reason: "anders", message: "" }), "message_required");
  assertEquals(cleanFeedback({ ...base, device: "x" }), "bad_device");
  const evil = cleanFeedback({ ...base, notice_url: "https://evil.example/x" });
  assert(typeof evil !== "string" && evil.notice_url === "");
  const plat = cleanFeedback({ ...base, platform: "windows" });
  assert(typeof plat !== "string" && plat.platform === "onbekend");
});

// ---- Noodpakket ----
import {
  androidBuilds, apkReleases as apk, cleanNpMessage, cleanNpRegister, makeScopedToken, npPayload, npTargets, readScopedToken,
} from "./logic.ts";

Deno.test("Noodpakket-token: eigen scope, niet uitwisselbaar met Bekendr", async () => {
  const now = Date.now();
  const { token, expires } = await makeScopedToken("geheim", "noodpakket", now);
  assertEquals(await readScopedToken("geheim", "noodpakket", token, now), true);
  assertEquals(await readScopedToken("geheim", "bekendr", token, now), false);
  assertEquals(await readScopedToken("geheim", "noodpakket", token, (expires + 1) * 1000), false);
  assertEquals(await readScopedToken("", "noodpakket", token, now), false);
});

Deno.test("Noodpakket-aanmelding: iPhone met token, Android zonder", () => {
  const tok = "ab".repeat(32);
  const ios = cleanNpRegister({ device_id: "ABCDEF12-3456", platform: "ios", apns_token: tok.toUpperCase(), lang: "en", app_version: "1.0.0" });
  assert(typeof ios !== "string");
  assertEquals(ios.apns_token, tok);
  assertEquals(ios.lang, "en");
  const and = cleanNpRegister({ device_id: "ABCDEF12-3456", platform: "android", apns_token: "x" });
  assert(typeof and !== "string" && and.apns_token === null && and.lang === "nl");
  assertEquals(cleanNpRegister({ device_id: "kort", platform: "ios", apns_token: tok }), "bad_device_id");
  assertEquals(cleanNpRegister({ device_id: "ABCDEF12-3456", platform: "ios", apns_token: "123" }), "bad_apns_token");
  assertEquals(cleanNpRegister({ device_id: "ABCDEF12-3456", platform: "macos" }), "bad_platform");
});

Deno.test("Noodpakket-bericht: lengtes, doelgroep en link", () => {
  assertEquals(cleanNpMessage({ title: "Hi" }), "bad_title");
  assertEquals(cleanNpMessage({ title: "Storm op komst", body: "x".repeat(401) }), "bad_body");
  assertEquals(cleanNpMessage({ title: "Storm op komst", url: "http://x.nl" }), "bad_url");
  const m = cleanNpMessage({ title: " Storm op komst ", body: "Loop je pakket na.", lang: "nl", platform: "apple", url: "https://www.knmi.nl" });
  assert(typeof m !== "string");
  assertEquals(m.title, "Storm op komst");
  assertEquals(cleanNpMessage({ title: "Storm op komst", lang: "de", platform: "pc" }), { title: "Storm op komst", body: "", lang: "all", platform: "all", url: "" });
  assert(npTargets({ lang: "nl", platform: "apple" }, { lang: "nl", platform: "ipados" }));
  assert(!npTargets({ lang: "nl", platform: "apple" }, { lang: "nl", platform: "android" }));
  assert(!npTargets({ lang: "en", platform: "all" }, { lang: "nl", platform: "android" }));
  assert(npTargets({ lang: "all", platform: "android" }, { lang: "en", platform: "android" }));
  const p = npPayload({ id: 7, title: "T", body: "B", url: "" });
  assertEquals(p.np_message, 7);
  assert(!("url" in p));
});

Deno.test("Noodpakket: APK-releases met v-tags en Android-builds", () => {
  const rel = [
    { tag_name: "v1.0.1", published_at: "2026-11-12T08:00:00Z", assets: [{ name: "noodpakket.apk", download_count: 5 }] },
    { tag_name: "v1.0.0", published_at: "2026-11-11T08:00:00Z", assets: [{ name: "noodpakket.apk", download_count: 3 }, { name: "x.txt", download_count: 9 }] },
    { tag_name: "android-1", published_at: "2026-11-10T08:00:00Z", assets: [] },
  ];
  const r = apk(rel, "v");
  assertEquals(r.map((x) => x.tag), ["v1.0.1", "v1.0.0"]);
  assertEquals(r[1].downloads, 3);
  assertEquals(apk(rel).map((x) => x.tag), ["android-1"]);
  const b = androidBuilds([
    { id: 2, name: "Android", display_title: "Build", status: "completed", conclusion: "success", created_at: "2026-11-12T08:00:00Z", html_url: "u", head_branch: "main" },
    { id: 1, name: "Website", status: "completed", conclusion: "success", created_at: "2026-11-12T09:00:00Z" },
    { id: 3, name: "Android", status: "queued", conclusion: null, created_at: "2026-11-12T10:00:00Z" },
  ]);
  assertEquals(b.map((x) => x.id), [3, 2]);
  assertEquals(b[0].conclusion, null);
});

// ---- Pairr ----
import { openIssues } from "./logic.ts";

Deno.test("Pairr-token: eigen scope", async () => {
  const now = Date.now();
  const { token } = await makeScopedToken("geheim", "pairr", now);
  assertEquals(await readScopedToken("geheim", "pairr", token, now), true);
  assertEquals(await readScopedToken("geheim", "noodpakket", token, now), false);
});

Deno.test("Pairr-meldingen: alleen open issues, geen pull requests, nieuwste eerst", () => {
  const raw = [
    { number: 1, state: "open", title: "Oud", html_url: "https://github.com/x/y/issues/1", created_at: "2026-11-01T10:00:00Z", comments: 2, labels: [{ name: "bug" }] },
    { number: 2, state: "open", title: "PR", pull_request: {}, created_at: "2026-11-05T10:00:00Z" },
    { number: 3, state: "closed", title: "Dicht", created_at: "2026-11-06T10:00:00Z" },
    { number: 4, state: "open", title: "Nieuw", html_url: "javascript:alert(1)", created_at: "2026-11-10T10:00:00Z" },
  ];
  const r = openIssues(raw);
  assertEquals(r.map((i) => i.number), [4, 1]);
  assertEquals(r[0].url, "");
  assertEquals(r[1].labels, ["bug"]);
  assertEquals(openIssues(null), []);
});

// ---- Omzet ----
import { parseEcbRates, parseSalesRevenue, revenueSummary, toEur } from "./logic.ts";

Deno.test("Omzet: per valuta, alleen de app zelf, match op SKU of titel met toevoeging", () => {
  const h = ["Provider", "SKU", "Title", "Units", "Developer Proceeds", "Currency of Proceeds", "Product Type Identifier", "Apple Identifier", "Parent Identifier", "Device"].join("\t");
  const row = (sku: string, title: string, units: string, proc: string, cur: string, type = "1F", parent = "") =>
    ["APPLE", sku, title, units, proc, cur, type, "123", parent, "iPhone"].join("\t");
  const tsv = [h,
    row("app.lrvdlinden.pairr", "Pairr: koppelcodes", "3", "0.59", "EUR"),
    row("app.lrvdlinden.pairr", "Pairr: koppelcodes", "2", "0.70", "USD"),
    row("app.lrvdlinden.pairr", "Pairr: koppelcodes", "-1", "0.59", "EUR"),
    row("app.lrvdlinden.pairr", "Pairr: koppelcodes", "4", "0", "EUR", "7F"),
    row("iap.x", "Extra", "1", "2.00", "EUR", "IA1", "app.lrvdlinden.pairr"),
    row("andere.app", "Anders", "9", "1.00", "EUR"),
  ].join("\n");
  const r = parseSalesRevenue(tsv, { title: "Pairr", sku: "app.lrvdlinden.pairr" });
  assertEquals(r.find((x) => x.currency === "EUR"), { currency: "EUR", units: 2, proceeds: 1.18 });
  assertEquals(r.find((x) => x.currency === "USD"), { currency: "USD", units: 2, proceeds: 1.4 });
  assertEquals(r.length, 2);
  // zonder SKU-kolom: titel "Pairr: …" telt alleen als er een SKU-match gevraagd is
  assertEquals(parseSalesRevenue(tsv.replaceAll("app.lrvdlinden.pairr\t", "x\t"), { title: "Pairr", sku: "app.lrvdlinden.pairr" }).length, 2);
  assertEquals(parseSalesRevenue(tsv, { title: "Pairr" }).length, 0);
  // downloads tellen ook met dezelfde match
  assertEquals(parseSalesReport(tsv, { title: "Pairr", sku: "app.lrvdlinden.pairr" }).find((x) => x.kind === "download")?.units, 4);
});

Deno.test("Omzet: ECB-koersen en overzicht", () => {
  const rates = parseEcbRates("<Cube currency='USD' rate='1.0800'/><Cube currency='GBP' rate='0.8500'/>");
  assertEquals(rates.EUR, 1);
  assertEquals(toEur(1.08, "USD", rates), 1);
  assertEquals(toEur(5, "XXX", rates), null);
  const s = revenueSummary([
    { day: "2026-11-12", currency: "EUR", units: 2, proceeds: 1.18, proceeds_eur: 1.18 },
    { day: "2026-11-11", currency: "USD", units: 2, proceeds: 1.4, proceeds_eur: 1.3 },
    { day: "2026-10-01", currency: "EUR", units: 1, proceeds: 0.59, proceeds_eur: 0.59 },
    { day: "2026-11-12", currency: "XXX", units: 1, proceeds: 3, proceeds_eur: null },
  ], "2026-11-12");
  assertEquals(s.total_eur, 3.07);
  assertEquals(s.month_eur, 2.48);
  assertEquals(s.units, 6);
  assertEquals(s.unconverted, 1);
  assertEquals(s.days.length, 30);
  assertEquals(s.days[29], { day: "2026-11-12", eur: 1.18, units: 2 });
  assertEquals(s.by_currency.EUR, { units: 3, proceeds: 1.77 });
});

Deno.test("siteNotifyKey: hex, per omgeving, leeg zonder wachtwoord", async () => {
  const a = await siteNotifyKey("geheim", "lrvdlinden");
  assertEquals(a.length, 64);
  assertEquals(await siteNotifyKey("geheim", "lrvdlinden"), a);
  assertEquals((await siteNotifyKey("geheim", "pixelforges")) === a, false);
  assertEquals(await siteNotifyKey("", "lrvdlinden"), "");
  assertEquals(typeof cleanNotify({ env: "lrvdlinden", kind: "contact", title: "t" }), "object");
});

// ---- Standr ----
import {
  apkInfo, cleanPath, cleanStandrHit, deviceClass, isBot, refHost, standrSalt, standrSummary, visitorHash,
} from "./logic.ts";

const IPHONE = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_1 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.1 Mobile/15E148 Safari/604.1";
const IPAD = "Mozilla/5.0 (iPad; CPU OS 18_1 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.1 Mobile/15E148 Safari/604.1";
const MAC = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.1 Safari/605.1.15";
const PIXEL = "Mozilla/5.0 (Linux; Android 15; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0 Mobile Safari/537.36";

Deno.test("Standr: bots en apparaten", () => {
  assert(isBot("Mozilla/5.0 (compatible; Googlebot/2.1; +http://www.google.com/bot.html)"));
  assert(isBot("curl/8.4.0"));
  assert(isBot(""));
  assert(!isBot(IPHONE));
  assertEquals(deviceClass(IPHONE), "mobile");
  assertEquals(deviceClass(PIXEL), "mobile");
  assertEquals(deviceClass(IPAD), "tablet");
  assertEquals(deviceClass(MAC), "desktop");
});

Deno.test("Standr: pad en verwijzer opschonen", () => {
  assertEquals(cleanPath("/"), "/");
  assertEquals(cleanPath("/privacy?x=1#cookies"), "/privacy/");
  assertEquals(cleanPath("/Android/index.html"), "/android/");
  assertEquals(cleanPath("/download/standr.apk"), "/download/standr.apk");
  assertEquals(cleanPath("https://evil.example/"), "");
  assertEquals(cleanPath("/<script>"), "");
  assertEquals(cleanPath("/" + "a".repeat(200)), "");
  assertEquals(refHost("https://www.google.nl/search?q=standr"), "google");
  assertEquals(refHost("https://standr.lrvdlinden.app/privacy/"), "");
  assertEquals(refHost("https://l.facebook.com/l.php?u=x"), "facebook.com");
  assertEquals(refHost("javascript:alert(1)"), "");
  assertEquals(refHost(""), "");
});

Deno.test("Standr: tel controleren", () => {
  assertEquals(cleanStandrHit({ kind: "view", path: "/", ref: "https://tweakers.net/x" }, IPHONE), { kind: "view", path: "/", ref: "tweakers.net", device: "mobile" });
  assertEquals(cleanStandrHit({ kind: "apk", path: "/android/", ref: "https://x.nl" }, MAC), { kind: "apk", path: "/android/", ref: "", device: "desktop" });
  assertEquals(cleanStandrHit({ kind: "hack", path: "/" }, IPHONE), "bad_kind");
  assertEquals(cleanStandrHit({ kind: "view", path: "x" }, IPHONE), "bad_path");
  assertEquals(cleanStandrHit({ kind: "view", path: "/" }, "Googlebot/2.1"), "bot");
});

Deno.test("Standr: bezoekershash wisselt per dag en bevat geen IP", async () => {
  const a = await visitorHash(await standrSalt("geheim", "2026-12-12"), "203.0.113.5", IPHONE);
  const b = await visitorHash(await standrSalt("geheim", "2026-12-12"), "203.0.113.5", IPHONE);
  const c = await visitorHash(await standrSalt("geheim", "2026-12-13"), "203.0.113.5", IPHONE);
  assertEquals(a, b);
  assert(a !== c);
  assertEquals(a.length, 32);
  assert(!a.includes("203"));
});

Deno.test("Standr: samenvatting", () => {
  const rows = [
    { day: "2026-12-12", kind: "visitor", dim: "total", key: "", units: 5 },
    { day: "2026-12-12", kind: "view", dim: "total", key: "", units: 9 },
    { day: "2026-12-12", kind: "view", dim: "path", key: "/", units: 6 },
    { day: "2026-12-12", kind: "view", dim: "path", key: "/android/", units: 3 },
    { day: "2026-12-12", kind: "view", dim: "ref", key: "", units: 7 },
    { day: "2026-12-12", kind: "view", dim: "ref", key: "google", units: 2 },
    { day: "2026-12-12", kind: "visitor", dim: "device", key: "mobile", units: 4 },
    { day: "2026-12-12", kind: "visitor", dim: "device", key: "desktop", units: 1 },
    { day: "2026-12-12", kind: "apk", dim: "total", key: "", units: 2 },
    { day: "2026-12-12", kind: "apk", dim: "path", key: "/android/", units: 2 },
    { day: "2026-12-06", kind: "visitor", dim: "total", key: "", units: 3 },
    { day: "2026-10-01", kind: "visitor", dim: "total", key: "", units: 10 },
    { day: "2026-10-01", kind: "view", dim: "path", key: "/oud/", units: 10 },
  ];
  const s = standrSummary(rows, "2026-12-12");
  assertEquals(s.totals.visitors, { today: 5, d7: 8, d30: 8, d365: 18 });
  assertEquals(s.totals.views.today, 9);
  assertEquals(s.totals.apk.d30, 2);
  assertEquals(s.pages, [{ key: "/", count: 6 }, { key: "/android/", count: 3 }]);
  assertEquals(s.referrers[0], { key: "direct", count: 7 });
  assertEquals(s.devices, [{ key: "mobile", count: 4 }, { key: "tablet", count: 0 }, { key: "desktop", count: 1 }]);
  assertEquals(s.days.length, 400);
  assertEquals(s.days.at(-1), { day: "2026-12-12", visitors: 5, views: 9, apk: 2, appstore: 0 });
});

Deno.test("Standr: standr.json", () => {
  assertEquals(apkInfo({ version: "1.0.0", code: 8, size: 10, sha256: "A".repeat(64), date: "2026-12-12" }),
    { version: "1.0.0", code: 8, size: 10, sha256: "a".repeat(64), date: "2026-12-12" });
  assertEquals(apkInfo({ code: 1 }), null);
});

import {
  cleanStandrMessage, cleanStandrRegister, compareVersions, newestReadyVersion, standrNeedsUpdate, standrPayload, standrTargets, standrUpdateText,
} from "./logic.ts";

Deno.test("Standr: versies vergelijken", () => {
  assertEquals(compareVersions("1.0.10", "1.0.9"), 1);
  assertEquals(compareVersions("1.0", "1.0.0"), 0);
  assertEquals(compareVersions("1.2.0", "1.10.0"), -1);
  assertEquals(compareVersions("", "1.0.0"), -1);
});

Deno.test("Standr: wie heeft de update nodig", () => {
  assert(standrNeedsUpdate({ app_version: "1.0.0", build: 9 }, { version: "1.0.0", build: 10 }));
  assert(!standrNeedsUpdate({ app_version: "1.0.0", build: 10 }, { version: "1.0.0", build: 10 }));
  assert(!standrNeedsUpdate({ app_version: "1.1.0", build: 3 }, { version: "1.0.5", build: 40 }));
  assert(standrNeedsUpdate({ app_version: "", build: 0 }, { version: "1.0.1", build: 2 }));
});

Deno.test("Standr: doelgroep per platform en versie", () => {
  const upd = { platform: "android", kind: "update", version: "1.0.0", build: 11 };
  assert(standrTargets(upd, { platform: "android", app_version: "1.0.0", build: 10 }));
  assert(!standrTargets(upd, { platform: "android", app_version: "1.0.0", build: 11 }));
  assert(!standrTargets(upd, { platform: "ios", app_version: "1.0.0", build: 1 }));
  const msg = { platform: "all", kind: "message", version: "", build: 0 };
  assert(standrTargets(msg, { platform: "ipados", app_version: "9.9", build: 99 }));
  assert(!standrTargets({ ...msg, platform: "ios" }, { platform: "android", app_version: "", build: 0 }));
});

Deno.test("Standr: tekst en payload van de update-melding", () => {
  const t = standrUpdateText("1.0.1", 12);
  assertEquals(t.title, "Nieuwe versie van Standr");
  assertEquals(t.body, "Versie 1.0.1 (12) staat klaar. Tik om bij te werken.");
  const p = standrPayload({ id: 5, kind: "update", ...t, url: "https://apps.apple.com/app/id123" }) as Record<string, unknown>;
  assertEquals((p.aps as { alert: { title: string } }).alert.title, t.title);
  assertEquals(p.kind, "update");
  assertEquals(p.url, "https://apps.apple.com/app/id123");
});

Deno.test("Standr: aanmelden en berichten controleren", () => {
  const ok = cleanStandrRegister({ device_id: "ABCDEF12-3456", platform: "ios", apns_token: "ab".repeat(32), sandbox: true, app_version: "1.0.0", build: 3 });
  assert(typeof ok !== "string");
  assertEquals(cleanStandrRegister({ device_id: "x", platform: "ios" }), "bad_device_id");
  assertEquals(cleanStandrRegister({ device_id: "ABCDEF12-3456", platform: "ios", apns_token: "zz" }), "bad_apns_token");
  const a = cleanStandrRegister({ device_id: "ABCDEF12-3456", platform: "android", build: "x" });
  assert(typeof a !== "string" && a.build === 0 && a.apns_token === null);
  assertEquals(cleanStandrMessage({ title: "Hi", body: "" }), "bad_title");
  assertEquals(cleanStandrMessage({ title: "Hallo daar", body: "x", url: "http://x.nl" }), "bad_url");
  const m = cleanStandrMessage({ title: "Hallo daar", body: "x", platform: "android" });
  assert(typeof m !== "string" && m.platform === "android");
});

Deno.test("Standr: nieuwste App Store-versie (READY_FOR_DISTRIBUTION)", () => {
  const raw = {
    data: [
      { id: "v1", attributes: { versionString: "1.0.0", appVersionState: "READY_FOR_DISTRIBUTION", platform: "IOS" }, relationships: { build: { data: { id: "b1" } } } },
      { id: "v2", attributes: { versionString: "1.0.2", appVersionState: "WAITING_FOR_REVIEW", platform: "IOS" }, relationships: { build: { data: { id: "b3" } } } },
      { id: "v3", attributes: { versionString: "1.0.1", appStoreState: "READY_FOR_SALE", platform: "IOS" }, relationships: { build: { data: { id: "b2" } } } },
    ],
    included: [
      { type: "builds", id: "b1", attributes: { version: "1" } },
      { type: "builds", id: "b2", attributes: { version: "7" } },
      { type: "builds", id: "b3", attributes: { version: "9" } },
    ],
  };
  assertEquals(newestReadyVersion(raw), { version: "1.0.1", build: 7, id: "v3" });
  assertEquals(newestReadyVersion({ data: [] }), null);
});

// ---- Standr: tarievencatalogus ----
import { catalogId, catalogSlug, cleanCatalogRow, copyCatalogYear, type CatalogRow } from "./logic.ts";

Deno.test("catalogSlug: accenten, spaties en tekens", () => {
  assertEquals(catalogSlug("Brabant Water"), "brabant-water");
  assertEquals(catalogSlug("Énergie  Direct!"), "energie-direct");
  assertEquals(catalogSlug("---"), "leverancier");
  assertEquals(catalogId("water", "Vitens", 2027), "water:vitens:2027");
});

Deno.test("cleanCatalogRow: geldig tarief krijgt een id", () => {
  const r = cleanCatalogRow({ utility: "water", name: " Vitens ", year: 2027, unit_price: "1.38", fixed_per_year: 58.53, extra_tax_per_unit: 0.601 });
  if (typeof r === "string") throw new Error(r);
  assertEquals(r.id, "water:vitens:2027");
  assertEquals(r.name, "Vitens");
  assertEquals(r.unit_price, 1.38);
  assertEquals(r.active, true);
  assertEquals(r.grid_per_year, 0);
});

Deno.test("cleanCatalogRow: weigert foute invoer", () => {
  assertEquals(cleanCatalogRow({ utility: "olie", name: "X", year: 2026 }), "bad_utility");
  assertEquals(cleanCatalogRow({ utility: "gas", name: "", year: 2026 }), "bad_name");
  assertEquals(cleanCatalogRow({ utility: "gas", name: "x".repeat(61), year: 2026 }), "bad_name");
  assertEquals(cleanCatalogRow({ utility: "gas", name: "X", year: 2019 }), "bad_year");
  assertEquals(cleanCatalogRow({ utility: "gas", name: "X", year: 2026, unit_price: -1 }), "bad_unit_price");
  assertEquals(cleanCatalogRow({ utility: "gas", name: "X", year: 2026, unit_price: "abc" }), "bad_unit_price");
  assertEquals(cleanCatalogRow({ utility: "gas", name: "X", year: 2026, id: "stroom:x:2026" }), "bad_id");
  assertEquals(cleanCatalogRow({ utility: "gas", name: "X", year: 2026, id: "gas:x:2027" }), "bad_id");
  assertEquals(cleanCatalogRow({ utility: "gas", name: "X", year: 2026, id: "DROP TABLE" }), "bad_id");
});

Deno.test("copyCatalogYear: nieuw jaar, bestaande overslaan, filter per voorziening", () => {
  const base = cleanCatalogRow({ utility: "warmte", name: "Ennatuurlijk", year: 2026, unit_price: 40.97 }) as CatalogRow;
  const water = cleanCatalogRow({ utility: "water", name: "Vitens", year: 2026, unit_price: 1.34 }) as CatalogRow;
  const out = copyCatalogYear([base, water], 2026, 2027, new Set(["water:vitens:2027"]));
  assertEquals(out.map((r) => r.id), ["warmte:ennatuurlijk:2027"]);
  assertEquals(out[0].unit_price, 40.97);
  assertEquals(copyCatalogYear([base, water], 2026, 2027, new Set(), "water").map((r) => r.id), ["water:vitens:2027"]);
  // zelfde naam in het doeljaar met een ander id (bv. uit de seed) wordt ook overgeslagen
  const other = { ...water, year: 2027, id: "water:vitens-nv:2027" };
  assertEquals(copyCatalogYear([water, other], 2026, 2027, new Set(["water:vitens-nv:2027"])).length, 0);
});

import {
  accountNoticeText, accountTotals, accountView, cleanStandrBeheerRegister, ENVS, filterAccounts, isBlocked, isUuid, KINDS,
  newAccountsSince, recoverError, type StandrUser,
} from "./logic.ts";

const NOW = Date.parse("2026-12-12T12:00:00Z");
const U = (n: number, extra: Partial<StandrUser> = {}): StandrUser => ({
  id: `00000000-0000-4000-8000-${String(n).padStart(12, "0")}`,
  email: `persoon${n}@voorbeeld.test`,
  created_at: new Date(NOW - n * 86400000).toISOString(),
  ...extra,
});

Deno.test("standr: omgeving en soort account", () => {
  assert((ENVS as readonly string[]).includes("standr"));
  assertEquals(KINDS.standr, ["account"]);
});

Deno.test("accounts: weergave, blokkade en totalen", () => {
  const a = U(1, { user_metadata: { name: "Anna", app: "ios" }, email_confirmed_at: "2026-12-11T10:00:00Z" });
  const v = accountView(a);
  assertEquals(v.first_name, "Anna");
  assertEquals(v.app, "ios");
  assertEquals(v.confirmed, true);
  assertEquals(accountView(U(2, { user_metadata: { first_name: "Bob", app: "evil" } })).app, "");
  assert(isBlocked(U(3, { banned_until: "2126-01-01T00:00:00Z" }), NOW));
  assert(!isBlocked(U(3, { banned_until: "2020-01-01T00:00:00Z" }), NOW));
  assert(!isBlocked(U(3, { banned_until: null }), NOW));
  const t = accountTotals([a, U(10), U(3, { banned_until: "2126-01-01T00:00:00Z" })], NOW);
  assertEquals(t, { all: 3, confirmed: 1, new_7d: 2, blocked: 1 });
});

Deno.test("accounts: zoeken, filteren en pagina's", () => {
  const users = Array.from({ length: 30 }, (_, i) => U(i + 1, i === 4 ? { user_metadata: { first_name: "Zoë" } } : {}));
  const all = filterAccounts(users, "", "all", 1, NOW);
  assertEquals(all.count, 30);
  assertEquals(all.pages, 2);
  assertEquals(all.accounts.length, 25);
  assertEquals(all.accounts[0].email, "persoon1@voorbeeld.test"); // nieuwste eerst
  assertEquals(filterAccounts(users, "", "all", 2, NOW).accounts.length, 5);
  assertEquals(filterAccounts(users, "zoë", "all", 1, NOW).count, 1);
  assertEquals(filterAccounts(users, "PERSOON12@", "all", 1, NOW).count, 1);
  assertEquals(filterAccounts(users, "", "unconfirmed", 1, NOW).count, 30);
  assertEquals(filterAccounts(users, "", "blocked", 1, NOW).count, 0);
  assertEquals(filterAccounts(users, "", "raar", 1, NOW).filter, "all");
});

Deno.test("accounts: nieuwe accounts en meldingstekst", () => {
  const users = [U(1), U(2), U(3)];
  const first = newAccountsSince(users, null);
  assertEquals(first.fresh, 0); // eerste keer alleen onthouden
  assertEquals(first.newest, users[0].created_at);
  assertEquals(newAccountsSince(users, users[2].created_at!).fresh, 2);
  assertEquals(newAccountsSince(users, users[0].created_at!).fresh, 0);
  const one = accountNoticeText(1, 12);
  assertEquals(one.title, "Nieuw Standr-account");
  assertEquals(one.body, "Er is een nieuw account aangemaakt (totaal 12).");
  assert(!one.body.includes("@"));
  assertEquals(accountNoticeText(3, 15).body, "Er zijn 3 nieuwe accounts aangemaakt (totaal 15).");
});

Deno.test("accounts: id, registratie StandrBeheer en resetfouten", () => {
  assert(isUuid("00000000-0000-4000-8000-000000000001"));
  assert(!isUuid("1; drop table"));
  assert(!isUuid(42));
  const tok = "ab".repeat(32);
  const ok = cleanStandrBeheerRegister({ device_id: "device-1234", apns_token: tok.toUpperCase(), platform: "macos", sandbox: true, kinds: { account: false, x: true } });
  assert(typeof ok !== "string");
  if (typeof ok !== "string") {
    assertEquals(ok.token, tok);
    assertEquals(ok.kinds, { account: false });
    assertEquals(ok.sandbox, true);
  }
  assertEquals(cleanStandrBeheerRegister({ device_id: "x", apns_token: tok, platform: "ios" }), "bad_device_id");
  assertEquals(cleanStandrBeheerRegister({ device_id: "device-1234", apns_token: "zz", platform: "ios" }), "bad_apns_token");
  assertEquals(cleanStandrBeheerRegister({ device_id: "device-1234", apns_token: tok, platform: "android" }), "bad_platform");
  assertEquals(recoverError(429, ""), "rate_limited");
  assertEquals(recoverError(500, '{"msg":"Error sending recovery email"}'), "smtp_missing");
  assertEquals(recoverError(400, '{"msg":"bad"}'), "reset_failed");
});
