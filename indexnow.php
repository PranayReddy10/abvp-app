<?php
/** https://abvpconnect.org/<key>.txt – proves to IndexNow search engines that we own the site. */
declare(strict_types=1);
$asked = isset($_GET['k']) ? (string) $_GET['k'] : '';
$api = getenv('ABVP_API_URL') ?: 'https://api.abvpconnect.org/api/v1';
$key = '';
$body = function_exists('curl_init') ? (function () use ($api) {
    $c = curl_init("$api/public/sitemap");
    curl_setopt_array($c, [CURLOPT_RETURNTRANSFER => true, CURLOPT_TIMEOUT => 15, CURLOPT_HTTPHEADER => ['Accept: application/json']]);
    $b = curl_exec($c);
    curl_close($c);
    return $b;
})() : @file_get_contents("$api/public/sitemap");
if ($body) {
    $key = (string) (json_decode((string) $body, true)['data']['indexnow_key'] ?? '');
}
if ($key === '' || ! hash_equals($key, $asked)) {
    http_response_code(404);
    exit;
}
header('Content-Type: text/plain; charset=utf-8');
echo $key;
