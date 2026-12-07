<?php
// Run by both smoke tests. Prints one line and exits non-zero if PHP isn't
// thread-safe or an extension from manifest.json didn't load.
$manifest = json_decode(file_get_contents(getenv('PHP_EMBED_ROOT').'/manifest.json'), true);
$names = ['opcache' => 'Zend OPcache'];
$missing = array_values(array_filter($manifest['extensions'], fn ($e) => ! extension_loaded($names[$e] ?? $e)));
$ok = PHP_ZTS && $missing === [];
echo ($ok ? 'ok' : 'FAIL').' php '.PHP_VERSION.' sapi '.PHP_SAPI.' zts '.(PHP_ZTS ? 'yes' : 'no')
    .' extensions '.count(get_loaded_extensions())
    .($missing ? ' missing '.implode(',', $missing) : '')."\n";
if (! $ok && PHP_SAPI === 'cli') {
    exit(1);
}
if (! $ok && function_exists('http_response_code')) {
    http_response_code(500);
}
