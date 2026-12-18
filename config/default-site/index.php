<?php
/**
 * Rhino LAMP status page. ./rhino install copies it to www/. Replace it there with your own site.
 * Shows versions, extensions and connectivity to each service.
 */
declare(strict_types=1);

// In production, only show details to private/local networks (LAN, VPN, Docker host).
$ip = $_SERVER['REMOTE_ADDR'] ?? '';
$isPrivate = filter_var($ip, FILTER_VALIDATE_IP, FILTER_FLAG_NO_PRIV_RANGE | FILTER_FLAG_NO_RES_RANGE) === false;
if ((getenv('APP_ENV') ?: 'production') === 'production' && !$isPrivate) {
    header('Content-Type: text/plain');
    exit("Rhino LAMP is running.\n");
}

function check(callable $fn): array {
    $t = microtime(true);
    try {
        $v = $fn();
        return ['ok' => true, 'detail' => (string)$v, 'ms' => round((microtime(true) - $t) * 1000, 1)];
    } catch (Throwable $e) {
        return ['ok' => false, 'detail' => $e->getMessage(), 'ms' => null];
    }
}
$env = fn(string $k): string => (string)(getenv($k) ?: '');

$checks = [
    'MySQL' => check(function () use ($env) {
        $pdo = new PDO("mysql:host={$env('MYSQL_HOST')};dbname={$env('MYSQL_DATABASE')};charset=utf8mb4",
            $env('MYSQL_USER'), $env('MYSQL_PASSWORD'), [PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION, PDO::ATTR_TIMEOUT => 3]);
        return $pdo->query('SELECT VERSION()')->fetchColumn();
    }),
    'Redis' => check(function () use ($env) {
        $r = new Redis();
        $r->connect($env('REDIS_HOST'), 6379, 2.0);
        if ($env('REDIS_PASSWORD') !== '') $r->auth($env('REDIS_PASSWORD'));
        return $r->info('server')['redis_version'] ?? 'connected';
    }),
    'PostgreSQL' => check(function () use ($env) {
        $pdo = new PDO("pgsql:host={$env('POSTGRES_HOST')};dbname={$env('POSTGRES_DB')};connect_timeout=3",
            $env('POSTGRES_USER'), $env('POSTGRES_PASSWORD'), [PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION]);
        return $pdo->query('SHOW server_version')->fetchColumn();
    }),
    'Python API' => check(function () {
        $ctx = stream_context_create(['http' => ['timeout' => 3]]);
        $body = @file_get_contents('http://app:8000/health', false, $ctx);
        if ($body === false) throw new RuntimeException('Not running (enable the "python" profile)');
        return json_decode($body, true)['status'] ?? 'ok';
    }),
];

$wanted = ['apcu', 'bcmath', 'calendar', 'curl', 'exif', 'gd', 'gettext', 'gmp', 'igbinary', 'imagick', 'intl',
    'ldap', 'mbstring', 'mysqli', 'Zend OPcache', 'openssl', 'pcntl', 'pdo_mysql', 'pdo_pgsql', 'pdo_sqlite', 'pgsql',
    'redis', 'soap', 'sockets', 'sodium', 'uuid', 'xsl', 'zip'];
$loaded = array_map('strtolower', get_loaded_extensions());
$opcache = function_exists('opcache_get_status') ? (opcache_get_status(false) ?: []) : [];
?><!doctype html>
<html lang="en">
<head>
<meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Rhino LAMP</title>
<style>
:root{--bg:#f5f6f8;--card:#fff;--line:#e4e7ec;--text:#101828;--muted:#667085;--ok:#067647;--okbg:#ecfdf3;--bad:#b42318;--badbg:#fef3f2;--brand:#e0761c}
*{box-sizing:border-box}body{margin:0;font:14px/1.5 system-ui,-apple-system,"Segoe UI",Roboto,sans-serif;background:var(--bg);color:var(--text)}
header{background:#141a23;color:#fff;padding:20px 32px;display:flex;justify-content:space-between;align-items:center}
header b{font-size:17px}header span{color:#9aa4b2;font-size:13px}
main{max-width:1100px;margin:24px auto;padding:0 24px;display:grid;gap:16px;grid-template-columns:repeat(auto-fit,minmax(320px,1fr))}
section{background:var(--card);border:1px solid var(--line);border-radius:8px}
h2{font-size:14px;margin:0;padding:14px 16px;border-bottom:1px solid var(--line)}
table{width:100%;border-collapse:collapse}td{padding:8px 16px;border-bottom:1px solid var(--line);vertical-align:top}tr:last-child td{border:0}
td:first-child{color:var(--muted);width:42%}.mono{font-family:ui-monospace,Consolas,monospace;font-size:12.5px}
.b{display:inline-block;padding:1px 8px;border-radius:10px;font-size:12px;font-weight:600}.ok{background:var(--okbg);color:var(--ok)}.no{background:var(--badbg);color:var(--bad)}
.ext{display:flex;flex-wrap:wrap;gap:6px;padding:14px 16px}.wide{grid-column:1/-1}a{color:#1d5fd1}
</style>
</head>
<body>
<header><div><b>Rhino LAMP</b><br><span>RhinoPCTec development and hosting stack</span></div><span><?= htmlspecialchars(php_uname('n')) ?></span></header>
<main>
<section><h2>Server</h2><table>
<tr><td>PHP</td><td class="mono"><?= PHP_VERSION ?></td></tr>
<tr><td>Web server</td><td class="mono"><?= htmlspecialchars(explode(' ', $_SERVER['SERVER_SOFTWARE'] ?? 'Apache')[0]) ?></td></tr>
<tr><td>Environment</td><td><?= htmlspecialchars(getenv('APP_ENV') ?: 'production') ?></td></tr>
<tr><td>OPcache / JIT</td><td><?= !empty($opcache['opcache_enabled']) ? '<span class="b ok">On</span> ' . (!empty($opcache['jit']['on']) ? '<span class="b ok">JIT</span>' : '') : '<span class="b no">Off</span>' ?></td></tr>
<tr><td>Memory limit</td><td class="mono"><?= ini_get('memory_limit') ?></td></tr>
<tr><td>Upload limit</td><td class="mono"><?= ini_get('upload_max_filesize') ?></td></tr>
<tr><td>Timezone</td><td class="mono"><?= date_default_timezone_get() ?></td></tr>
</table></section>
<section><h2>Services</h2><table>
<?php foreach ($checks as $name => $c): ?>
<tr><td><?= $name ?></td><td><?= $c['ok'] ? '<span class="b ok">Connected</span> <span class="mono">' . htmlspecialchars($c['detail']) . '</span>' : '<span class="b no">Unavailable</span><br><span style="color:var(--muted);font-size:12px">' . htmlspecialchars($c['detail']) . '</span>' ?></td></tr>
<?php endforeach; ?>
</table></section>
<section class="wide"><h2>PHP extensions</h2><div class="ext">
<?php foreach ($wanted as $e): $on = in_array(strtolower($e), $loaded, true); ?>
<span class="b <?= $on ? 'ok' : 'no' ?>"><?= $e ?></span>
<?php endforeach; ?>
</div></section>
<section class="wide"><h2>Links</h2><table>
<tr><td>Python API</td><td><a href="/api/status">/api/status</a> &middot; <a href="/api/docs">/api/docs</a> (docs shown when APP_ENV is not production)</td></tr>
<tr><td>phpMyAdmin</td><td>Port <?= htmlspecialchars($env('PMA_PORT')) ?>, <?= $env('PMA_BIND') === '127.0.0.1' ? 'on the server only' : 'open to your network' ?></td></tr>
</table></section>
</main>
</body>
</html>
