<?php
/**
 * sitemap-community.xml – built live on every request, so new members, posts and events appear
 * at once: every public profile, every public post (with its photo), and published events.
 * Private profiles, district-only, Vibhag, hidden and waiting posts are never listed.
 */
declare(strict_types=1);

$api = getenv('ABVP_API_URL') ?: 'https://api.abvpconnect.org/api/v1';
$body = false;
if (function_exists('curl_init')) {
    $c = curl_init("$api/public/sitemap");
    curl_setopt_array($c, [CURLOPT_RETURNTRANSFER => true, CURLOPT_TIMEOUT => 15, CURLOPT_HTTPHEADER => ['Accept: application/json']]);
    $body = curl_exec($c);
    curl_close($c);
} elseif (ini_get('allow_url_fopen')) {
    $body = @file_get_contents("$api/public/sitemap", false, stream_context_create(['http' => ['timeout' => 15, 'header' => "Accept: application/json\r\n"]]));
}
$data = $body ? (json_decode((string) $body, true)['data'] ?? []) : [];

header('Content-Type: application/xml; charset=utf-8');
header('Cache-Control: public, max-age=900');
$x = fn ($s) => htmlspecialchars((string) $s, ENT_XML1 | ENT_QUOTES, 'UTF-8');
echo '<?xml version="1.0" encoding="UTF-8"?>' . "\n";
echo '<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9" xmlns:image="http://www.google.com/schemas/sitemap-image/1.1">' . "\n";
$row = function (array $e, string $freq, string $pri) use ($x): void {
    $lastmod = ! empty($e['updated_at']) ? substr((string) $e['updated_at'], 0, 10) : date('Y-m-d');
    echo '  <url><loc>' . $x($e['loc']) . "</loc><lastmod>$lastmod</lastmod><changefreq>$freq</changefreq><priority>$pri</priority>";
    if (! empty($e['image'])) {
        echo '<image:image><image:loc>' . $x($e['image']) . '</image:loc>' . (! empty($e['title']) ? '<image:title>' . $x($e['title']) . '</image:title>' : '') . '</image:image>';
    }
    echo "</url>\n";
};
foreach ($data['events'] ?? [] as $e) { $row($e, 'daily', '0.9'); }
foreach ($data['members'] ?? [] as $m) { $row($m, 'weekly', '0.6'); }
foreach ($data['posts'] ?? [] as $p) { $row($p, 'monthly', '0.5'); }
echo "</urlset>\n";
