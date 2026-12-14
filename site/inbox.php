<?php
// Berichten in beheer (web-beheer en LRbeheer): het postvak van lrvdlinden.app via IMAP, gegroepeerd per gesprek
// (afzender + onderwerp), met antwoorden via SMTP. Staat achter dezelfde .htaccess-login als beheer.html.
//
//   GET  inbox.php?action=list                       → {ok, threads:[…], counts:{new,open,waiting,closed,all}}
//   GET  inbox.php?action=thread&id=<id>             → {ok, thread, messages:[{dir,name,email,date,subject,body}]}
//   POST inbox.php {action:"reply", id, body}        → antwoord sturen naar de afzender
//   POST inbox.php {action:"status", id, status}     → open | closed
//   POST inbox.php {action:"compose", to, toName?, subject, body} → nieuw bericht; wordt een eigen gesprek ({ok, id})
//
// Status per gesprek (nieuw/open/wacht op antwoord/afgehandeld) en verstuurde antwoorden staan in .inbox-data/ op de
// server (niet via het web bereikbaar). E-mailadressen en berichten komen nooit in logs.

require __DIR__ . '/mail-lib.php';

header('Content-Type: application/json; charset=utf-8');
header('Cache-Control: no-store');
header('X-Content-Type-Options: nosniff');

function out(array $d, int $status = 200): void { http_response_code($status); echo json_encode($d, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES); exit; }
function fail(string $e, int $status = 400): void { out(['ok' => false, 'error' => $e], $status); }

if (($_SERVER['HTTP_X_LR_BEHEER'] ?? '') !== '1') fail('forbidden', 403);
$method = $_SERVER['REQUEST_METHOD'] ?? 'GET';
$in = $method === 'POST' ? (json_decode((string)file_get_contents('php://input'), true) ?: []) : $_GET;
$action = (string)($in['action'] ?? 'list');

const MAX_MESSAGES = 300;

/** Alle berichten (alleen kopregels) uit het postvak plus de eigen antwoorden, gegroepeerd per gesprek. */
function load_threads(MiniImap $imap, array &$uidsByThread, array &$metaByUid): array {
    $own = strtolower(mail_config()['smtp']['from'] ?? '');
    $imap->select('INBOX');
    $uids = array_slice($imap->uids(), -MAX_MESSAGES);
    $heads = $imap->headers($uids);
    $state = mail_json_read('state.json', []);
    $sent = mail_json_read('sent.json', []);
    $threads = [];
    foreach ($heads as $uid => $m) {
        $h = mime_headers($m['headers']);
        $from = mime_address($h['from'] ?? '');
        $reply = mime_address($h['reply-to'] ?? '');
        $isForm = ($h['x-lr-contact'] ?? '') === '1';
        $who = ($isForm || ($from['email'] === $own && $reply['email'] !== '')) && $reply['email'] !== '' ? $reply : $from;
        if ($who['email'] === '' || $who['email'] === $own) continue;
        $subject = mime_decode_header($h['subject'] ?? '');
        $id = mail_thread_id($who['email'], $subject);
        $time = strtotime($h['date'] ?? '') ?: 0;
        $seen = in_array('\\Seen', $m['flags'], true);
        $metaByUid[$uid] = ['messageId' => $h['message-id'] ?? '', 'references' => $h['references'] ?? '', 'time' => $time];
        $uidsByThread[$id][] = $uid;
        $t = &$threads[$id];
        $t ??= ['id' => $id, 'email' => $who['email'], 'name' => $who['name'] ?: preg_replace('/ via lrvdlinden\.app$/', '', $from['name']),
            'subject' => mail_norm_subject($subject) ?: '(geen onderwerp)', 'topic' => '', 'app' => '', 'form' => false,
            'count' => 0, 'unread' => 0, 'last' => 0, 'lastIn' => 0, 'lastOut' => 0];
        $t['count']++;
        if (!$seen) $t['unread']++;
        if ($isForm) { $t['form'] = true; $t['topic'] = $h['x-lr-topic'] ?? $t['topic']; $t['app'] = mime_decode_header($h['x-lr-app'] ?? $t['app']); }
        $t['last'] = max($t['last'], $time); $t['lastIn'] = max($t['lastIn'], $time);
        unset($t);
    }
    foreach ($sent as $s) {
        // zelf begonnen gesprek (nieuw bericht) waar nog geen antwoord op is
        if (!isset($threads[$s['thread']]) && !empty($s['to'])) {
            $threads[$s['thread']] = ['id' => $s['thread'], 'email' => $s['to'], 'name' => $s['toName'] ?? '',
                'subject' => mail_norm_subject($s['subject']) ?: '(geen onderwerp)', 'topic' => '', 'app' => '', 'form' => false, 'started' => true,
                'count' => 0, 'unread' => 0, 'last' => 0, 'lastIn' => 0, 'lastOut' => 0];
        }
        if (!isset($threads[$s['thread']])) continue;
        $t = &$threads[$s['thread']];
        $t['count']++; $t['last'] = max($t['last'], $s['time']); $t['lastOut'] = max($t['lastOut'], $s['time']);
        unset($t);
    }
    foreach ($threads as $id => &$t) {
        $st = $state[$id] ?? [];
        $closed = ($st['status'] ?? '') === 'closed' && ($st['at'] ?? 0) >= $t['lastIn'];
        $t['status'] = $closed ? 'closed' : ($t['unread'] > 0 ? 'new' : ($t['lastOut'] >= $t['lastIn'] ? 'waiting' : 'open'));
        foreach (['last', 'lastIn', 'lastOut'] as $k) $t[$k] = $t[$k] ? gmdate('c', $t[$k]) : null;
    }
    unset($t);
    usort($threads, fn($a, $b) => strcmp((string)$b['last'], (string)$a['last']));
    return $threads;
}

/** Tekst van een antwoord zonder het geciteerde vorige bericht. */
function strip_quote(string $t): string {
    $lines = explode("\n", $t); $out = [];
    foreach ($lines as $l) {
        if (preg_match('/^\s*(Op|On|Am|Le)\s.{4,200}(schreef|wrote|schrieb|a écrit).{0,40}:\s*$/i', $l)) break;
        if (preg_match('/^-{2,}\s*(Original Message|Oorspronkelijk bericht|Origineel bericht)/i', $l)) break;
        if (preg_match('/^(Van|From):\s.+/i', $l) && count($out) > 2) break;
        $out[] = $l;
    }
    while ($out && preg_match('/^\s*>?\s*$/', end($out))) array_pop($out);
    $text = implode("\n", array_filter($out, fn($l) => !str_starts_with(ltrim($l), '>')));
    return trim($text) !== '' ? trim($text) : trim($t);
}

try {
    if ($action === 'list') {
        $imap = new MiniImap(); $u = []; $meta = [];
        $threads = load_threads($imap, $u, $meta);
        $imap->close();
        $counts = ['new' => 0, 'open' => 0, 'waiting' => 0, 'closed' => 0, 'all' => count($threads)];
        foreach ($threads as $t) $counts[$t['status']]++;
        out(['ok' => true, 'threads' => $threads, 'counts' => $counts, 'address' => mail_config()['smtp']['from'] ?? '']);
    }

    if ($action === 'compose') {
        if ($method !== 'POST') fail('method', 405);
        $to = strtolower(trim((string)($in['to'] ?? '')));
        if (!filter_var($to, FILTER_VALIDATE_EMAIL) || strlen($to) > 200) fail('bad_to');
        $toName = trim(preg_replace('/[\r\n\x00-\x1F]/', ' ', (string)($in['toName'] ?? '')));
        $toName = mb_substr($toName, 0, 120);
        $subject = trim(preg_replace('/[\r\n\x00-\x1F]/', ' ', (string)($in['subject'] ?? '')));
        if ($subject === '' || mb_strlen($subject) > 200) fail('bad_subject');
        $body = trim(str_replace(["\r\n", "\r"], "\n", (string)($in['body'] ?? '')));
        if ($body === '') fail('bad_body');
        if (mb_strlen($body) > 20000) fail('too_long');
        $sig = "\n\n--\nLéon van der Linden\nLRvdLinden Apps · https://lrvdlinden.app";
        $r = mail_send(['to' => $to, 'toName' => $toName, 'subject' => $subject, 'body' => $body . $sig,
            'fromName' => 'Léon van der Linden (LRvdLinden Apps)']);
        try { $imap = new MiniImap(); $imap->appendSent($r['raw']); $imap->close(); } catch (Throwable $e) {}
        $id = mail_thread_id($to, $subject);
        $sent = mail_json_read('sent.json', []);
        $sent[] = ['thread' => $id, 'time' => time(), 'subject' => $subject, 'body' => $body . $sig, 'messageId' => $r['messageId'],
            'to' => $to, 'toName' => $toName];
        mail_json_write('sent.json', array_slice($sent, -2000));
        $state = mail_json_read('state.json', []);
        $state[$id] = ['status' => 'open', 'at' => time()];
        mail_json_write('state.json', $state);
        out(['ok' => true, 'id' => $id]);
    }

    $id = preg_replace('/[^a-f0-9]/', '', (string)($in['id'] ?? ''));
    if ($id === '') fail('bad_id');

    if ($action === 'thread') {
        $imap = new MiniImap(); $u = []; $meta = [];
        $threads = load_threads($imap, $u, $meta);
        $thread = current(array_filter($threads, fn($t) => $t['id'] === $id));
        if (!$thread) { $imap->close(); fail('not_found', 404); }
        $msgs = [];
        foreach (array_slice($u[$id] ?? [], -30) as $uid) {
            $raw = $imap->raw($uid);
            $h = mime_headers(preg_split('/\r?\n\r?\n/', $raw, 2)[0] ?? '');
            $from = mime_address($h['from'] ?? '');
            $body = mime_readable($raw);
            if (($h['x-lr-contact'] ?? '') === '1') {
                // formulierbericht: alleen het bericht zelf, de gegevens staan al in de kop
                $parts = explode("\n\n", $body, 3);
                $body = trim($parts[2] ?? $body);
            } else {
                $body = strip_quote($body);
            }
            $msgs[] = ['dir' => 'in', 'name' => $thread['name'] ?: $from['name'], 'email' => $thread['email'],
                'date' => gmdate('c', strtotime($h['date'] ?? '') ?: 0), 'subject' => mime_decode_header($h['subject'] ?? ''), 'body' => $body];
        }
        $imap->markSeen($u[$id] ?? []);
        $imap->close();
        foreach (mail_json_read('sent.json', []) as $s) {
            if ($s['thread'] === $id) $msgs[] = ['dir' => 'out', 'name' => 'LRvdLinden Apps', 'email' => '', 'date' => gmdate('c', $s['time']),
                'subject' => $s['subject'], 'body' => $s['body']];
        }
        usort($msgs, fn($a, $b) => strcmp($a['date'], $b['date']));
        $thread['unread'] = 0;
        if ($thread['status'] === 'new') $thread['status'] = 'open';
        out(['ok' => true, 'thread' => $thread, 'messages' => $msgs]);
    }

    if ($method !== 'POST') fail('method', 405);

    if ($action === 'status') {
        $status = (string)($in['status'] ?? '');
        if (!in_array($status, ['open', 'closed'], true)) fail('bad_status');
        $state = mail_json_read('state.json', []);
        $state[$id] = ['status' => $status, 'at' => time()];
        mail_json_write('state.json', $state);
        out(['ok' => true]);
    }

    if ($action === 'reply') {
        $body = trim(str_replace(["\r\n", "\r"], "\n", (string)($in['body'] ?? '')));
        if ($body === '') fail('bad_body');
        if (mb_strlen($body) > 20000) fail('too_long');
        $imap = new MiniImap(); $u = []; $meta = [];
        $threads = load_threads($imap, $u, $meta);
        $thread = current(array_filter($threads, fn($t) => $t['id'] === $id));
        if (!$thread) { $imap->close(); fail('not_found', 404); }
        $last = null;
        foreach ($u[$id] ?? [] as $uid) if (!$last || $meta[$uid]['time'] >= $meta[$last]['time']) $last = $uid;
        $refs = $last ? trim($meta[$last]['references'] . ' ' . $meta[$last]['messageId']) : '';
        $ownLast = '';
        if (!$last) foreach (mail_json_read('sent.json', []) as $s) if ($s['thread'] === $id && !empty($s['messageId'])) $ownLast = $s['messageId'];
        $subject = 'Re: ' . $thread['subject'];
        $sig = "\n\n--\nLéon van der Linden\nLRvdLinden Apps · https://lrvdlinden.app";
        $r = mail_send(['to' => $thread['email'], 'toName' => $thread['name'], 'subject' => $subject, 'body' => $body . $sig,
            'fromName' => 'Léon van der Linden (LRvdLinden Apps)', 'inReplyTo' => $last ? $meta[$last]['messageId'] : $ownLast, 'references' => $refs ?: $ownLast]);
        try { $imap->appendSent($r['raw']); } catch (Throwable $e) {}
        $imap->close();
        $sent = mail_json_read('sent.json', []);
        $sent[] = ['thread' => $id, 'time' => time(), 'subject' => $subject, 'body' => $body . $sig, 'messageId' => $r['messageId'],
            'to' => $thread['email'], 'toName' => $thread['name']];
        mail_json_write('sent.json', array_slice($sent, -2000));
        $state = mail_json_read('state.json', []);
        $state[$id] = ['status' => 'open', 'at' => time()];
        mail_json_write('state.json', $state);
        out(['ok' => true]);
    }

    fail('bad_action');
} catch (Throwable $e) {
    $code = $e->getMessage();
    error_log('inbox.php: ' . $action . ' mislukt (' . preg_replace('/[^a-z0-9_]/', '', $code) . ')');
    fail(preg_match('/^(imap|smtp|mail)_[a-z0-9_]+$/', $code) ? $code : 'server_error', 502);
}
