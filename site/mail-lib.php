<?php
// Mail-hulpmiddelen voor contact.php en inbox.php: SMTP (versturen), IMAP (postvak lezen) en MIME (tekst uit een mail).
// Alleen voor include; nooit rechtstreeks aanroepen. Geen externe bibliotheken nodig (sockets + openssl).
// Instellingen komen uit .mail-config.php (door de release gemaakt uit de GitHub-secrets IMAP_* en SMTP_*).

if (basename($_SERVER['SCRIPT_FILENAME'] ?? '') === basename(__FILE__)) { http_response_code(404); exit; }

function mail_config(): array {
    $f = __DIR__ . '/.mail-config.php';
    $c = is_file($f) ? include $f : null;
    if (!is_array($c)) throw new RuntimeException('mail_not_configured');
    return $c;
}

/** Map voor de inbox-gegevens (status per gesprek, verstuurde antwoorden, limieten). Niet via het web bereikbaar. */
function mail_data_dir(): string {
    $d = __DIR__ . '/.inbox-data';
    if (!is_dir($d)) @mkdir($d, 0700, true);
    if (!is_file("$d/.htaccess")) @file_put_contents("$d/.htaccess", "Require all denied\nDeny from all\n");
    return $d;
}

function mail_json_read(string $name, $default) {
    $f = mail_data_dir() . "/$name";
    if (!is_file($f)) return $default;
    $v = json_decode((string)@file_get_contents($f), true);
    return is_array($v) ? $v : $default;
}

function mail_json_write(string $name, $value): void {
    $f = mail_data_dir() . "/$name";
    $tmp = "$f.tmp" . getmypid();
    file_put_contents($tmp, json_encode($value, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES), LOCK_EX);
    rename($tmp, $f);
}

// ---------------------------------------------------------------- versturen (SMTP)

function mail_encode_header(string $s): string {
    $s = str_replace(["\r", "\n"], ' ', $s);
    return preg_match('/[^\x20-\x7E]/', $s) ? '=?UTF-8?B?' . base64_encode($s) . '?=' : $s;
}

function mail_address(string $email, string $name = ''): string {
    $email = trim(str_replace(["\r", "\n", '<', '>'], '', $email));
    $name = trim(str_replace(["\r", "\n", '"'], ' ', $name));
    return $name !== '' ? mail_encode_header($name) . " <$email>" : $email;
}

function mail_domain(string $email): string {
    $p = strrchr($email, '@');
    return $p ? strtolower(substr($p, 1)) : 'lrvdlinden.app';
}

/**
 * Bouwt en verstuurt één tekstmail. $m: to, toName, subject, body, replyTo, replyToName, fromName, inReplyTo,
 * references, headers (extra, naam => waarde). Geeft de Message-ID en het volledige bericht terug.
 */
function mail_send(array $m): array {
    $c = mail_config()['smtp'] ?? [];
    foreach (['host', 'port', 'user', 'pass', 'from'] as $k) if (empty($c[$k])) throw new RuntimeException('smtp_not_configured');
    $from = $c['from'];
    $mid = '<' . bin2hex(random_bytes(12)) . '.' . time() . '@' . mail_domain($from) . '>';
    $h = [];
    $h[] = 'Date: ' . date(DATE_RFC2822);
    $h[] = 'From: ' . mail_address($from, $m['fromName'] ?? 'LRvdLinden Apps');
    $h[] = 'To: ' . mail_address($m['to'], $m['toName'] ?? '');
    if (!empty($m['replyTo'])) $h[] = 'Reply-To: ' . mail_address($m['replyTo'], $m['replyToName'] ?? '');
    $h[] = 'Subject: ' . mail_encode_header($m['subject']);
    $h[] = "Message-ID: $mid";
    if (!empty($m['inReplyTo'])) $h[] = 'In-Reply-To: ' . preg_replace('/[\r\n]/', '', $m['inReplyTo']);
    if (!empty($m['references'])) $h[] = 'References: ' . preg_replace('/[\r\n]/', ' ', $m['references']);
    foreach ($m['headers'] ?? [] as $k => $v) $h[] = preg_replace('/[^A-Za-z0-9-]/', '', $k) . ': ' . mail_encode_header((string)$v);
    $h[] = 'MIME-Version: 1.0';
    $h[] = 'Content-Type: text/plain; charset=UTF-8';
    $h[] = 'Content-Transfer-Encoding: base64';
    $body = str_replace(["\r\n", "\r"], "\n", (string)$m['body']);
    $raw = implode("\r\n", $h) . "\r\n\r\n" . rtrim(chunk_split(base64_encode(str_replace("\n", "\r\n", $body)), 76, "\r\n")) . "\r\n";

    $port = (int)$c['port'];
    $ctx = stream_context_create(['ssl' => ['verify_peer' => true, 'verify_peer_name' => true, 'SNI_enabled' => true]]);
    $sock = @stream_socket_client(($port === 465 ? 'ssl://' : 'tcp://') . $c['host'] . ":$port", $errno, $errstr, 20,
        STREAM_CLIENT_CONNECT, $ctx);
    if (!$sock) throw new RuntimeException('smtp_connect');
    stream_set_timeout($sock, 30);
    $read = function () use ($sock): array {
        $code = 0; $text = '';
        while (($line = fgets($sock, 2048)) !== false) {
            $text .= $line; $code = (int)substr($line, 0, 3);
            if (strlen($line) < 4 || $line[3] !== '-') break;
        }
        return [$code, $text];
    };
    $cmd = function (string $c, array $ok) use ($sock, $read): string {
        if ($c !== '') fwrite($sock, $c . "\r\n");
        [$code, $text] = $read();
        if (!in_array($code, $ok, true)) throw new RuntimeException('smtp_' . $code);
        return $text;
    };
    $ehlo = 'lrvdlinden.app';
    $cmd('', [220]);
    $caps = $cmd("EHLO $ehlo", [250]);
    if ($port !== 465 && stripos($caps, 'STARTTLS') !== false) {
        $cmd('STARTTLS', [220]);
        if (!stream_socket_enable_crypto($sock, true, STREAM_CRYPTO_METHOD_TLSv1_2_CLIENT | STREAM_CRYPTO_METHOD_TLSv1_3_CLIENT)) {
            throw new RuntimeException('smtp_tls');
        }
        $cmd("EHLO $ehlo", [250]);
    }
    $cmd('AUTH LOGIN', [334]);
    $cmd(base64_encode($c['user']), [334]);
    $cmd(base64_encode($c['pass']), [235]);
    $cmd('MAIL FROM:<' . $from . '>', [250]);
    $cmd('RCPT TO:<' . str_replace(['<', '>', "\r", "\n"], '', $m['to']) . '>', [250, 251]);
    $cmd('DATA', [354]);
    $data = preg_replace('/^\./m', '..', $raw);
    $cmd($data . "\r\n.", [250]);
    @fwrite($sock, "QUIT\r\n");
    fclose($sock);
    return ['messageId' => $mid, 'raw' => $raw];
}

// ---------------------------------------------------------------- postvak (IMAP)

final class MiniImap {
    private $sock;
    private int $tag = 0;

    public function __construct() {
        $c = mail_config()['imap'] ?? [];
        foreach (['host', 'port', 'user', 'pass'] as $k) if (empty($c[$k])) throw new RuntimeException('imap_not_configured');
        $port = (int)$c['port'];
        $ctx = stream_context_create(['ssl' => ['verify_peer' => true, 'verify_peer_name' => true, 'SNI_enabled' => true]]);
        $plain = $port === 143 || ($c['tls'] ?? '') === 'none';
        $this->sock = @stream_socket_client(($plain ? 'tcp://' : 'ssl://') . $c['host'] . ":$port", $errno, $errstr, 20,
            STREAM_CLIENT_CONNECT, $ctx);
        if (!$this->sock) throw new RuntimeException('imap_connect');
        stream_set_timeout($this->sock, 40);
        fgets($this->sock, 4096); // begroeting
        if ($port === 143) {
            $this->cmd('STARTTLS');
            if (!stream_socket_enable_crypto($this->sock, true, STREAM_CRYPTO_METHOD_TLSv1_2_CLIENT | STREAM_CRYPTO_METHOD_TLSv1_3_CLIENT)) {
                throw new RuntimeException('imap_tls');
            }
        }
        $this->cmd('LOGIN ' . $this->quote($c['user']) . ' ' . $this->quote($c['pass']));
    }

    public function quote(string $s): string { return '"' . addcslashes($s, "\"\\") . '"'; }

    /** Voert een commando uit en geeft de regels terug; letterlijke blokken ({n}) staan als string in de regel-array. */
    public function cmd(string $c, ?string $literal = null): array {
        $t = 'A' . (++$this->tag);
        if ($literal !== null) {
            fwrite($this->sock, "$t $c {" . strlen($literal) . "}\r\n");
            $cont = fgets($this->sock, 4096);
            if ($cont === false || $cont[0] !== '+') throw new RuntimeException('imap_append');
            fwrite($this->sock, $literal . "\r\n");
        } else {
            fwrite($this->sock, "$t $c\r\n");
        }
        $out = [];
        while (true) {
            $line = fgets($this->sock, 65536);
            if ($line === false) throw new RuntimeException('imap_closed');
            if (preg_match('/\{(\d+)\}\r\n$/', $line, $m)) {
                $n = (int)$m[1]; $buf = '';
                while (strlen($buf) < $n) {
                    $chunk = fread($this->sock, min(65536, $n - strlen($buf)));
                    if ($chunk === false || $chunk === '') throw new RuntimeException('imap_closed');
                    $buf .= $chunk;
                }
                $out[] = ['line' => $line, 'literal' => $buf];
                continue;
            }
            if (strncmp($line, "$t ", strlen($t) + 1) === 0) {
                if (!preg_match("/^$t OK/i", $line)) throw new RuntimeException('imap_' . strtolower(trim(substr($line, strlen($t) + 1, 20))));
                return $out;
            }
            $out[] = ['line' => $line, 'literal' => null];
        }
    }

    public function select(string $box = 'INBOX'): void { $this->cmd('SELECT ' . $this->quote($box)); }

    /** UID's van de berichten, oudste eerst. */
    public function uids(): array {
        $u = [];
        foreach ($this->cmd('UID SEARCH ALL') as $r) {
            if (preg_match('/^\* SEARCH(.*)$/i', trim($r['line']), $m)) foreach (preg_split('/\s+/', trim($m[1])) as $x) if ($x !== '') $u[] = (int)$x;
        }
        sort($u);
        return $u;
    }

    /** Kopregels en vlaggen van een reeks UID's: [uid => ['flags'=>[], 'headers'=>raw]]. */
    public function headers(array $uids): array {
        if (!$uids) return [];
        $res = []; $cur = null;
        $rows = $this->cmd('UID FETCH ' . implode(',', $uids) . ' (UID FLAGS BODY.PEEK[HEADER.FIELDS (FROM REPLY-TO TO SUBJECT DATE MESSAGE-ID IN-REPLY-TO REFERENCES X-LR-CONTACT X-LR-TOPIC X-LR-APP)])');
        foreach ($rows as $r) {
            if (preg_match('/^\* \d+ FETCH \(/i', $r['line'])) {
                preg_match('/UID (\d+)/i', $r['line'], $mu);
                preg_match('/FLAGS \(([^)]*)\)/i', $r['line'], $mf);
                $cur = isset($mu[1]) ? (int)$mu[1] : null;
                if ($cur !== null) $res[$cur] = ['flags' => isset($mf[1]) ? preg_split('/\s+/', trim($mf[1])) : [], 'headers' => (string)$r['literal']];
            } elseif ($cur !== null && $r['literal'] !== null && $res[$cur]['headers'] === '') {
                $res[$cur]['headers'] = $r['literal'];
            } elseif ($cur !== null && $r['literal'] === null && preg_match('/FLAGS \(([^)]*)\)/i', $r['line'], $mf)) {
                $res[$cur]['flags'] = preg_split('/\s+/', trim($mf[1])); // FLAGS na het letterlijke blok
            }
        }
        return $res;
    }

    /** Volledig bericht (zonder het als gelezen te markeren). */
    public function raw(int $uid): string {
        foreach ($this->cmd("UID FETCH $uid (BODY.PEEK[])") as $r) if ($r['literal'] !== null) return $r['literal'];
        return '';
    }

    public function markSeen(array $uids): void { if ($uids) $this->cmd('UID STORE ' . implode(',', $uids) . ' +FLAGS.SILENT (\\Seen)'); }

    /** Map voor verzonden mail (\Sent), of null. */
    public function sentFolder(): ?string {
        $names = [];
        foreach ($this->cmd('LIST "" "*"') as $r) {
            if (preg_match('/^\* LIST \(([^)]*)\) (?:"[^"]*"|NIL) (.+)$/i', trim($r['line']), $m)) {
                $name = trim($m[2], '"');
                if (stripos($m[1], '\\Sent') !== false) return $name;
                $names[] = $name;
            }
        }
        foreach (['Sent', 'INBOX.Sent', 'Sent Items', 'Sent Messages', 'Verzonden', 'INBOX.Verzonden'] as $n) if (in_array($n, $names, true)) return $n;
        return null;
    }

    public function appendSent(string $raw): void {
        $f = $this->sentFolder();
        if ($f !== null) $this->cmd('APPEND ' . $this->quote($f) . ' (\\Seen)', $raw);
    }

    public function close(): void { try { $this->cmd('LOGOUT'); } catch (Throwable $e) {} @fclose($this->sock); }
}

// ---------------------------------------------------------------- MIME

function mime_decode_header(string $s): string {
    $s = preg_replace('/\r?\n[ \t]+/', ' ', $s);
    if (function_exists('iconv_mime_decode')) {
        $d = @iconv_mime_decode($s, ICONV_MIME_DECODE_CONTINUE_ON_ERROR, 'UTF-8');
        if ($d !== false) return $d;
    }
    return $s;
}

/** Kopregels als [naam-in-kleine-letters => waarde] (eerste voorkomen). */
function mime_headers(string $raw): array {
    $raw = preg_replace('/\r?\n[ \t]+/', ' ', $raw);
    $h = [];
    foreach (preg_split('/\r?\n/', $raw) as $line) {
        if (preg_match('/^([A-Za-z0-9-]+):\s*(.*)$/', $line, $m)) {
            $k = strtolower($m[1]);
            if (!isset($h[$k])) $h[$k] = trim($m[2]);
        }
    }
    return $h;
}

/** E-mailadres en naam uit een From/Reply-To-regel. */
function mime_address(string $v): array {
    $v = mime_decode_header($v);
    if (preg_match('/^\s*"?([^"<]*?)"?\s*<([^>]+)>/', $v, $m)) return ['email' => strtolower(trim($m[2])), 'name' => trim($m[1])];
    if (preg_match('/[^\s<>,;"]+@[^\s<>,;"]+/', $v, $m)) return ['email' => strtolower($m[0]), 'name' => ''];
    return ['email' => '', 'name' => trim($v)];
}

function mime_param(string $header, string $name): string {
    if (preg_match('/' . $name . '\s*=\s*"([^"]*)"/i', $header, $m)) return $m[1];
    if (preg_match('/' . $name . '\s*=\s*([^;\s]+)/i', $header, $m)) return $m[1];
    return '';
}

function mime_body(string $body, string $enc, string $charset): string {
    $enc = strtolower(trim($enc));
    if ($enc === 'base64') $body = (string)base64_decode(preg_replace('/\s+/', '', $body));
    elseif ($enc === 'quoted-printable') $body = quoted_printable_decode($body);
    $charset = strtoupper(trim($charset)) ?: 'UTF-8';
    if ($charset !== 'UTF-8' && $charset !== 'US-ASCII') {
        $c = @iconv($charset, 'UTF-8//TRANSLIT', $body);
        if ($c !== false) $body = $c;
    } elseif (!mb_check_encoding($body, 'UTF-8')) {
        $body = mb_convert_encoding($body, 'UTF-8', 'ISO-8859-1');
    }
    return $body;
}

/** Zoekt in een MIME-deel de beste tekst: text/plain, anders text/html zonder opmaak. */
function mime_text(string $raw, int $depth = 0): array {
    $parts = preg_split('/\r?\n\r?\n/', $raw, 2);
    $h = mime_headers($parts[0]);
    $body = $parts[1] ?? '';
    $ct = $h['content-type'] ?? 'text/plain';
    $type = strtolower(trim(explode(';', $ct)[0]));
    if (str_starts_with($type, 'multipart/') && $depth < 6) {
        $b = mime_param($ct, 'boundary');
        if ($b === '') return ['plain' => '', 'html' => ''];
        $plain = ''; $html = '';
        foreach (preg_split('/\r?\n--' . preg_quote($b, '/') . '(?:--)?\r?\n?/', "\n" . $body) as $i => $p) {
            if ($i === 0 || trim($p) === '') continue;
            $disp = strtolower(mime_headers(preg_split('/\r?\n\r?\n/', $p, 2)[0])['content-disposition'] ?? '');
            if (str_starts_with($disp, 'attachment')) continue;
            $r = mime_text($p, $depth + 1);
            if ($plain === '' && $r['plain'] !== '') $plain = $r['plain'];
            if ($html === '' && $r['html'] !== '') $html = $r['html'];
        }
        return ['plain' => $plain, 'html' => $html];
    }
    $text = mime_body($body, $h['content-transfer-encoding'] ?? '', mime_param($ct, 'charset'));
    if ($type === 'text/html') return ['plain' => '', 'html' => $text];
    if ($type === 'text/plain' || $type === '') return ['plain' => $text, 'html' => ''];
    return ['plain' => '', 'html' => ''];
}

function html_to_text(string $html): string {
    $html = preg_replace('#<(script|style|head)[^>]*>.*?</\1>#is', '', $html);
    $html = preg_replace('#<br\s*/?>#i', "\n", $html);
    $html = preg_replace('#</(p|div|tr|li|h[1-6]|blockquote)>#i', "\n", $html);
    $t = html_entity_decode(strip_tags($html), ENT_QUOTES | ENT_HTML5, 'UTF-8');
    $t = preg_replace("/[ \t]+/", ' ', $t);
    return trim(preg_replace("/\n\s*\n\s*\n+/", "\n\n", $t));
}

/** Leesbare tekst van een volledige mail. */
function mime_readable(string $raw): string {
    $r = mime_text($raw);
    $t = $r['plain'] !== '' ? $r['plain'] : html_to_text($r['html']);
    $t = str_replace(["\r\n", "\r"], "\n", $t);
    return trim($t);
}

/** Onderwerp zonder Re:/Fwd:/[lrvdlinden.app] ervoor, voor het groeperen van een gesprek. */
function mail_norm_subject(string $s): string {
    $s = mime_decode_header($s);
    do {
        $prev = $s;
        $s = preg_replace('/^\s*(re|fw|fwd|aw|wg|antw|doorst)\s*(\[\d+\])?\s*:\s*/i', '', $s);
        $s = preg_replace('/^\s*\[lrvdlinden\.app\]\s*/i', '', $s);
    } while ($s !== $prev);
    return trim($s);
}

function mail_thread_id(string $email, string $subject): string {
    return substr(hash('sha256', strtolower(trim($email)) . '|' . mb_strtolower(mail_norm_subject($subject))), 0, 16);
}

// ---------------------------------------------------------------- pushmelding (LRbeheer)

/** Melding naar LRbeheer via de centrale functie lrbeheer (actie notify). Faalt stil: het formulier werkt altijd. */
function mail_notify(string $title, string $body, string $url = 'lrbeheer://lrvdlinden/inbox'): void {
    try {
        $n = mail_config()['notify'] ?? [];
        if (empty($n['url']) || empty($n['key'])) return;
        $payload = json_encode(['action' => 'notify', 'env' => 'lrvdlinden', 'kind' => 'contact', 'title' => $title,
            'body' => $body, 'url' => $url], JSON_UNESCAPED_UNICODE);
        $ctx = stream_context_create(['http' => ['method' => 'POST', 'timeout' => 4, 'ignore_errors' => true,
            'header' => "Content-Type: application/json\r\nx-lrbeheer-secret: {$n['key']}\r\n", 'content' => $payload]]);
        @file_get_contents($n['url'], false, $ctx);
    } catch (Throwable $e) {
    }
}
