<?php

/**
 * /.well-known/apple-app-site-association and /.well-known/assetlinks.json: the files iPhones and
 * Android phones read to open abvpconnect.org profile and post links straight in the ABVP Connect
 * app (like WhatsApp). Made by the API from admin → Settings → Website → App store links.
 */
$kind = ($_GET['kind'] ?? '') === 'android' ? 'android' : 'apple';
$api = getenv('ABVP_API_URL') ?: 'https://api.abvpconnect.org/api/v1';
$url = $api . '/app-association/' . $kind;

$body = false;
if (function_exists('curl_init')) {
    $c = curl_init($url);
    curl_setopt_array($c, [CURLOPT_RETURNTRANSFER => true, CURLOPT_TIMEOUT => 4, CURLOPT_CONNECTTIMEOUT => 2, CURLOPT_HTTPHEADER => ['Accept: application/json']]);
    $body = curl_exec($c);
    if ((int) curl_getinfo($c, CURLINFO_HTTP_CODE) !== 200) {
        $body = false;
    }
    curl_close($c);
} elseif (ini_get('allow_url_fopen')) {
    $body = @file_get_contents($url, false, stream_context_create(['http' => ['timeout' => 4]]));
}
$json = $body ? json_decode((string) $body, true) : null;
if (! is_array($json)) {
    $json = $kind === 'apple' ? ['applinks' => ['details' => []]] : [];
}

header('Content-Type: application/json');
header('Cache-Control: public, max-age=3600');
echo json_encode($json, JSON_UNESCAPED_SLASHES);
