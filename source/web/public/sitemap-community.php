<?php
/**
 * sitemap-community.xml: every public post and public profile (from the API), so search engines
 * find new posts without a rebuild. Private, district-only, Vibhag and hidden posts are never in it.
 */
declare(strict_types=1);

$api = getenv('ABVP_API_URL') ?: 'https://api.abvpconnect.org/api/v1';
$site = 'https://abvpconnect.org';
$body = false;
if (function_exists('curl_init')) {
    $c = curl_init("$api/public/sitemap");
    curl_setopt_array($c, [CURLOPT_RETURNTRANSFER => true, CURLOPT_TIMEOUT => 8, CURLOPT_HTTPHEADER => ['Accept: application/json']]);
    $body = curl_exec($c);
    curl_close($c);
} elseif (ini_get('allow_url_fopen')) {
    $body = @file_get_contents("$api/public/sitemap", false, stream_context_create(['http' => ['timeout' => 8, 'header' => "Accept: application/json\r\n"]]));
}
$data = $body ? (json_decode((string) $body, true)['data'] ?? []) : [];

header('Content-Type: application/xml; charset=utf-8');
header('Cache-Control: public, max-age=3600');
echo '<?xml version="1.0" encoding="UTF-8"?>' . "\n";
echo '<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">' . "\n";
$row = function (string $loc, ?string $at, string $freq, string $pri): void {
    $lastmod = $at ? substr($at, 0, 10) : date('Y-m-d');
    echo '  <url><loc>' . htmlspecialchars($loc, ENT_XML1) . "</loc><lastmod>$lastmod</lastmod><changefreq>$freq</changefreq><priority>$pri</priority></url>\n";
};
foreach ($data['members'] ?? [] as $m) {
    $row("$site/people/" . rawurlencode((string) $m['member_id']), $m['updated_at'] ?? null, 'weekly', '0.6');
}
foreach ($data['posts'] ?? [] as $p) {
    $row("$site/community/post/" . (int) $p['id'], $p['updated_at'] ?? null, 'monthly', '0.5');
}
echo "</urlset>\n";
