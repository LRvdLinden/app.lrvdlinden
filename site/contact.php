<?php
// Contactformulier van lrvdlinden.app (/contact). Stuurt het bericht als mail naar het eigen postvak (Reply-To: de
// afzender), zodat het in beheer onder Berichten verschijnt, en stuurt een pushmelding naar LRbeheer.
// Antispam: honeypot-veld "website" (onzichtbaar), minimale invultijd en maximaal 5 berichten per uur per IP.
// Er wordt niets anders opgeslagen dan een gehashte IP-teller voor die limiet (een uur).

require __DIR__ . '/mail-lib.php';

header('Content-Type: application/json; charset=utf-8');
header('Cache-Control: no-store');
header('X-Content-Type-Options: nosniff');

$wantsJson = stripos($_SERVER['HTTP_ACCEPT'] ?? '', 'application/json') !== false;
function done(bool $ok, string $error = '', int $status = 200): void {
    global $wantsJson;
    if (!$wantsJson) { // zonder JavaScript: terug naar de pagina
        header('Content-Type: text/html; charset=utf-8');
        header('Location: /contact' . ($ok ? '?verzonden=1' : '?fout=' . rawurlencode($error)), true, 303);
        exit;
    }
    http_response_code($status);
    echo json_encode($ok ? ['ok' => true] : ['ok' => false, 'error' => $error]);
    exit;
}

if (($_SERVER['REQUEST_METHOD'] ?? '') !== 'POST') done(false, 'method', 405);

$f = fn(string $k, int $max) => trim(mb_substr((string)($_POST[$k] ?? ''), 0, $max));
$name = $f('name', 100);
$email = $f('email', 200);
$topic = $f('topic', 20);
$app = $f('app', 80);
$message = trim(str_replace(["\r\n", "\r"], "\n", (string)($_POST['message'] ?? '')));
$lang = ($_POST['lang'] ?? 'nl') === 'en' ? 'en' : 'nl';

// Honeypot ingevuld of te snel verstuurd: doen alsof het gelukt is, niets versturen
$started = (int)($_POST['t'] ?? 0);
if ($f('website', 200) !== '' || ($started > 0 && time() - intdiv($started, 1000) < 3)) done(true);

$topics = ['vraag' => ['Vraag over een app', 'Question about an app'], 'idee' => ['App-idee', 'App idea'],
    'info' => ['App-informatie of pers', 'App information or press'], 'anders' => ['Anders', 'Other']];
if (!isset($topics[$topic])) $topic = 'anders';
if ($name === '' || mb_strlen($message) < 10) done(false, 'missing', 400);
if (mb_strlen($message) > 5000) done(false, 'too_long', 400);
if (!filter_var($email, FILTER_VALIDATE_EMAIL) || preg_match('/[\r\n]/', $email . $name)) done(false, 'bad_email', 400);
if (preg_match_all('#https?://#i', $message) > 3) done(false, 'too_many_links', 400);

// Maximaal 5 berichten per uur per IP (alleen een hash van het IP, een uur bewaard)
try {
    $ipHash = substr(hash('sha256', ($_SERVER['REMOTE_ADDR'] ?? '') . '|lrvdlinden-contact'), 0, 24);
    $rate = mail_json_read('rate.json', []);
    $now = time();
    foreach ($rate as $k => $times) { $rate[$k] = array_values(array_filter((array)$times, fn($t) => $t > $now - 3600)); if (!$rate[$k]) unset($rate[$k]); }
    if (count($rate[$ipHash] ?? []) >= 5) done(false, 'rate_limited', 429);
    $rate[$ipHash][] = $now;
    mail_json_write('rate.json', $rate);
} catch (Throwable $e) {
}

$label = $topics[$topic][0];
$subject = "[lrvdlinden.app] $label" . ($app !== '' ? ": $app" : '');
$body = "Nieuw bericht via het contactformulier op lrvdlinden.app\n\n"
    . "Naam: $name\nE-mail: $email\nOnderwerp: $label\n" . ($app !== '' ? "App: $app\n" : '') . "Taal: " . strtoupper($lang) . "\n\n"
    . "$message\n";

try {
    $from = mail_config()['smtp']['from'] ?? '';
    mail_send(['to' => $from, 'toName' => 'LRvdLinden Apps', 'subject' => $subject, 'body' => $body,
        'replyTo' => $email, 'replyToName' => $name, 'fromName' => "$name via lrvdlinden.app",
        'headers' => ['X-LR-Contact' => '1', 'X-LR-Topic' => $topic, 'X-LR-App' => $app, 'X-LR-Lang' => $lang]]);
} catch (Throwable $e) {
    error_log('contact.php: versturen mislukt (' . $e->getMessage() . ')');
    done(false, 'send_failed', 502);
}

mail_notify("Nieuw bericht: $label" . ($app !== '' ? " ($app)" : ''), $name . ': ' . mb_substr(preg_replace('/\s+/', ' ', $message), 0, 140));
done(true);
