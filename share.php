<?php
/**
 * Shared post links (abvpconnect.org/community/post/123) for WhatsApp, Facebook, X, LinkedIn,
 * Telegram and search engines. Those crawlers do not run JavaScript, so this fills the post's
 * title, text and photo into the page's meta tags, then serves the normal website (people still
 * land on the post inside the app as usual). Only posts meant for all members show their content;
 * the API decides that. If the API cannot be reached, the plain site page is served.
 */
declare(strict_types=1);

$api = getenv('ABVP_API_URL') ?: 'https://api.abvpconnect.org/api/v1';
$id = isset($_GET['post']) ? (int) $_GET['post'] : 0;
// Member numbers look like ABVP-TS-HYD-000123; usernames like @sumanth.neriya.
$event = isset($_GET['event']) ? (int) $_GET['event'] : 0;
$member = isset($_GET['member']) && preg_match('/^(@[A-Za-z0-9._]{3,30}|[A-Za-z0-9-]{3,40})$/', (string) $_GET['member']) ? (string) $_GET['member'] : '';
$html = (string) @file_get_contents(__DIR__ . '/index.html');

function fetch_json(string $url): ?array
{
    $body = false;
    if (function_exists('curl_init')) {
        $c = curl_init($url);
        curl_setopt_array($c, [CURLOPT_RETURNTRANSFER => true, CURLOPT_TIMEOUT => 4, CURLOPT_CONNECTTIMEOUT => 2,
            CURLOPT_HTTPHEADER => ['Accept: application/json'], CURLOPT_FOLLOWLOCATION => false]);
        $body = curl_exec($c);
        $code = (int) curl_getinfo($c, CURLINFO_HTTP_CODE);
        curl_close($c);
        if ($code !== 200) {
            $body = false;
        }
    } elseif (ini_get('allow_url_fopen')) {
        $ctx = stream_context_create(['http' => ['timeout' => 4, 'header' => "Accept: application/json\r\n"]]);
        $body = @file_get_contents($url, false, $ctx);
    }
    $json = $body ? json_decode((string) $body, true) : null;

    return is_array($json) && ($json['success'] ?? false) ? ($json['data'] ?? null) : null;
}

function e(string $s): string
{
    return htmlspecialchars($s, ENT_QUOTES | ENT_HTML5, 'UTF-8');
}

/** Replace the content of <meta property|name="$key" ...>, or add the tag if it is missing. */
function set_meta(string $html, string $attr, string $key, string $value): string
{
    $re = '/<meta\s+' . $attr . '="' . preg_quote($key, '/') . '"\s+content="[^"]*"\s*\/?>/i';
    $tag = '<meta ' . $attr . '="' . $key . '" content="' . e($value) . '" />';
    $out = preg_replace($re, $tag, $html, 1, $n);

    return $n ? $out : str_replace('</head>', "    $tag\n  </head>", $html);
}

/** Plain HTML of what the page shows, for crawlers and for the first paint. */
function prerender(array $d): string
{
    $h = '<main style="max-width:760px;margin:0 auto;padding:96px 20px 40px;font-family:system-ui,sans-serif;line-height:1.55">';
    $h .= '<h1>' . e((string) $d['title']) . '</h1>';
    if (($d['kind'] ?? '') === 'profile' && $d['public']) {
        $bits = array_filter([! empty($d['username']) ? '@' . $d['username'] : null, $d['member_id'] ?? null, $d['place'] ?? null]);
        $h .= '<p>' . e(implode(' · ', $bits)) . '</p>';
        $h .= '<p><strong>' . (int) ($d['posts_count'] ?? 0) . '</strong> posts · <strong>' . (int) ($d['followers'] ?? 0) . '</strong> followers · <strong>' . (int) ($d['following'] ?? 0) . '</strong> following</p>';
        if (! empty($d['roles'])) {
            $h .= '<p><strong>Responsibilities:</strong> ' . e(implode('; ', $d['roles'])) . '</p>';
        }
        if (! empty($d['bio'])) {
            $h .= '<p>' . e((string) $d['bio']) . '</p>';
        }
        if (! empty($d['recent_posts'])) {
            $h .= '<h2>Posts</h2><ul>';
            foreach ($d['recent_posts'] as $p) {
                $h .= '<li><a href="/community/post/' . (int) $p['id'] . '">' . e((string) $p['text']) . '</a></li>';
            }
            $h .= '</ul>';
        }
        $h .= '<p>' . e((string) $d['author']) . ' is a member of Akhil Bharatiya Vidyarthi Parishad on ABVP Connect.</p>';
    } elseif (($d['kind'] ?? '') === 'event' && $d['public']) {
        $h .= '<p>' . e((string) $d['description']) . '</p>';
    } else {
        if (! empty($d['text'])) {
            $h .= '<p>' . e((string) $d['text']) . '</p>';
        } else {
            $h .= '<p>' . e((string) $d['description']) . '</p>';
        }
        if (! empty($d['author']) && ! empty($d['author_url'])) {
            $h .= '<p>Posted by <a href="' . e(str_replace('https://abvpconnect.org', '', (string) $d['author_url'])) . '">' . e((string) $d['author']) . (! empty($d['username']) ? ' (@' . e((string) $d['username']) . ')' : '') . '</a>'
                . (isset($d['likes']) ? ' · ' . (int) $d['likes'] . ' likes · ' . (int) $d['comments'] . ' comments' : '') . '</p>';
        }
        foreach ($d['tags'] ?? [] as $tag) {
            $h .= '<a href="/community?tag=' . e(rawurlencode((string) $tag)) . '">#' . e((string) $tag) . '</a> ';
        }
    }
    $h .= '<p><a href="/community">ABVP Connect community</a> · <a href="/events">Events</a> · <a href="/">Home</a></p></main>';

    return $h;
}

$d = $id > 0 ? fetch_json("$api/share/posts/$id")
    : ($event > 0 ? fetch_json("$api/share/events/$event")
    : ($member !== '' ? fetch_json("$api/share/members/" . rawurlencode($member)) : null));
if ($d && $member !== '' && ! empty($d['public']) && ! empty($d['username']) && $member !== '@' . $d['username']) {
    // /people/ABVP-… (and old usernames) move to the one address: abvpconnect.org/@username.
    header('Location: ' . $d['url'], true, 301);
    header('Cache-Control: public, max-age=3600');
    exit;
}
if ($d && $html !== '') {
    $title = $d['title'] . ' · ABVP Connect';
    $html = preg_replace('/<title>.*?<\/title>/s', '<title>' . e($title) . '</title>', $html, 1);
    $html = set_meta($html, 'name', 'description', $d['description']);
    $html = preg_replace('/<link rel="canonical" href="[^"]*"\s*\/?>/', '<link rel="canonical" href="' . e($d['url']) . '" />', $html, 1);
    foreach ([
        'og:type' => ! $d['public'] ? 'website' : (($d['kind'] ?? '') === 'profile' ? 'profile' : (($d['kind'] ?? '') === 'event' ? 'website' : (! empty($d['video']) && ($d['video']['kind'] ?? '') === 'file' ? 'video.other' : 'article'))),
        'og:url' => $d['url'],
        'og:title' => $d['title'],
        'og:description' => $d['description'],
        'og:image' => $d['image'],
        'og:image:alt' => $d['image_alt'] ?? 'ABVP Connect',
    ] as $k => $v) {
        $html = set_meta($html, 'property', $k, (string) $v);
    }
    // Our own photos have no fixed size: drop the 1200x630 hints that belong to the default card.
    if ($d['image'] !== 'https://abvpconnect.org/og-image.jpg') {
        $html = preg_replace('/\s*<meta property="og:image:(width|height)" content="\d+"\s*\/?>/', '', $html);
    }
    $extra = '';
    if (! empty($d['public'])) {
        // All photos of the post (Facebook and others show a carousel), after the first one.
        foreach (array_slice($d['images'] ?? [], 1, 9) as $img) {
            $extra .= '    <meta property="og:image" content="' . e((string) $img) . '" />' . "\n";
        }
        if (! empty($d['video']) && ($d['video']['kind'] ?? '') === 'file') {
            foreach (['og:video' => $d['video']['url'], 'og:video:secure_url' => $d['video']['url'], 'og:video:type' => 'video/mp4'] as $k => $v) {
                $extra .= '    <meta property="' . $k . '" content="' . e((string) $v) . '" />' . "\n";
            }
        }
        if (($d['kind'] ?? '') === 'profile' && ! empty($d['username'])) {
            $extra .= '    <meta property="profile:username" content="' . e((string) $d['username']) . '" />' . "\n";
        }
        foreach ($d['tags'] ?? [] as $tag) {
            $extra .= '    <meta property="article:tag" content="' . e((string) $tag) . '" />' . "\n";
        }
    }
    if ($extra !== '') {
        $html = str_replace('</head>', $extra . '  </head>', $html);
    }
    foreach (['twitter:card' => ($d['kind'] ?? '') === 'profile' ? 'summary' : 'summary_large_image', 'twitter:title' => $d['title'], 'twitter:description' => $d['description'], 'twitter:image' => $d['image']] as $k => $v) {
        $html = set_meta($html, 'name', $k, (string) $v);
    }
    // Readable content in the page itself (replaced by the app once it loads), so search engines
    // see the real profile, post or event and never an empty shell.
    $html = preg_replace('/<div id="root">.*?<\/noscript>\s*<\/div>/s', '<div id="root">' . str_replace(['\\', '$'], ['\\\\', '\\$'], prerender($d)) . '</div>', $html, 1);
    if (! $d['public'] || (($d['kind'] ?? '') === 'profile' && empty($d['indexable']))) {
        $html = set_meta($html, 'name', 'robots', 'noindex, follow');
    }
    if ($d['public']) {
        if (($d['kind'] ?? '') === 'event') {
            $ev = $d['event'];
            $ld = [
                '@context' => 'https://schema.org',
                '@type' => 'Event',
                'name' => $ev['name'],
                'url' => $d['url'],
                'description' => $d['description'],
                'image' => [$d['image']],
                'startDate' => $ev['start'],
                'endDate' => $ev['end'],
                'eventStatus' => 'https://schema.org/EventScheduled',
                'eventAttendanceMode' => 'https://schema.org/OfflineEventAttendanceMode',
                'location' => ['@type' => 'Place', 'name' => $ev['venue'], 'address' => ['@type' => 'PostalAddress', 'streetAddress' => $ev['venue'], 'addressCountry' => 'IN']]
                    + ($ev['lat'] !== null ? ['geo' => ['@type' => 'GeoCoordinates', 'latitude' => $ev['lat'], 'longitude' => $ev['lng']]] : []),
                'organizer' => ['@type' => 'Organization', 'name' => 'Akhil Bharatiya Vidyarthi Parishad', 'url' => 'https://abvpconnect.org/'],
            ];
            $html = str_replace('</head>', '    <script type="application/ld+json">' . json_encode($ld, JSON_UNESCAPED_SLASHES | JSON_UNESCAPED_UNICODE | JSON_HEX_TAG) . "</script>\n  </head>", $html);
            goto send;
        }
        if (($d['kind'] ?? '') === 'profile') {
            // Google's "profile page" format, as Instagram and X use it.
            $ld = [
                '@context' => 'https://schema.org',
                '@type' => 'ProfilePage',
                'url' => $d['url'],
                'name' => $d['title'],
                'dateModified' => $d['published_at'],
                'mainEntity' => array_filter([
                    '@type' => 'Person',
                    'name' => $d['author'],
                    'alternateName' => ! empty($d['username']) ? '@' . $d['username'] : null,
                    'identifier' => $d['member_id'],
                    'url' => $d['url'],
                    'description' => $d['bio'] ?? $d['description'],
                    'image' => $d['image'],
                    'memberOf' => ['@type' => 'Organization', 'name' => 'Akhil Bharatiya Vidyarthi Parishad', 'url' => 'https://abvpconnect.org/'],
                    'interactionStatistic' => [
                        ['@type' => 'InteractionCounter', 'interactionType' => 'https://schema.org/FollowAction', 'userInteractionCount' => (int) ($d['followers'] ?? 0)],
                    ],
                    'agentInteractionStatistic' => ['@type' => 'InteractionCounter', 'interactionType' => 'https://schema.org/WriteAction', 'userInteractionCount' => (int) ($d['posts_count'] ?? 0)],
                ], fn ($v) => $v !== null),
            ];
            $html = str_replace('</head>', '    <script type="application/ld+json">' . json_encode($ld, JSON_UNESCAPED_SLASHES | JSON_UNESCAPED_UNICODE | JSON_HEX_TAG) . "</script>\n  </head>", $html);
            goto send;
        }
        $html = set_meta($html, 'property', 'article:published_time', (string) $d['published_at']);
        // Google's "social media posting" format: author, text, photos, video, likes and comments.
        $video = $d['video'] ?? null;
        $ld = array_filter([
            '@context' => 'https://schema.org',
            '@type' => 'SocialMediaPosting',
            'url' => $d['url'],
            'mainEntityOfPage' => $d['url'],
            'headline' => $d['title'],
            'text' => $d['text'] ?? $d['description'],
            'image' => ! empty($d['images']) ? $d['images'] : [$d['image']],
            'datePublished' => $d['published_at'],
            'dateModified' => $d['modified_at'] ?? $d['published_at'],
            'keywords' => ! empty($d['tags']) ? implode(', ', $d['tags']) : null,
            'author' => array_filter(['@type' => 'Person', 'name' => $d['author'], 'alternateName' => ! empty($d['username']) ? '@' . $d['username'] : null, 'url' => $d['author_url'] ?? null]),
            'publisher' => ['@type' => 'Organization', 'name' => 'ABVP Connect', 'url' => 'https://abvpconnect.org/', 'logo' => 'https://abvpconnect.org/img/abvp-logo-r.png?v=3'],
            'video' => $video ? array_filter([
                '@type' => 'VideoObject',
                'name' => $d['title'],
                'description' => $d['description'],
                'thumbnailUrl' => $video['thumb_url'] ?? $d['image'],
                'uploadDate' => $d['published_at'],
                'contentUrl' => ($video['kind'] ?? '') === 'file' ? $video['url'] : null,
                'embedUrl' => ! empty($video['youtube_id']) ? 'https://www.youtube.com/embed/' . $video['youtube_id'] : null,
                'interactionStatistic' => ['@type' => 'InteractionCounter', 'interactionType' => 'https://schema.org/WatchAction', 'userInteractionCount' => (int) ($d['views'] ?? 0)],
            ]) : null,
            'interactionStatistic' => [
                ['@type' => 'InteractionCounter', 'interactionType' => 'https://schema.org/LikeAction', 'userInteractionCount' => (int) ($d['likes'] ?? 0)],
                ['@type' => 'InteractionCounter', 'interactionType' => 'https://schema.org/CommentAction', 'userInteractionCount' => (int) ($d['comments'] ?? 0)],
            ],
        ], fn ($v) => $v !== null);
        $html = str_replace('</head>', '    <script type="application/ld+json">' . json_encode($ld, JSON_UNESCAPED_SLASHES | JSON_UNESCAPED_UNICODE | JSON_HEX_TAG) . "</script>\n  </head>", $html);
    }
}

send:
header('Content-Type: text/html; charset=utf-8');
header('Cache-Control: public, max-age=300');
header('X-Content-Type-Options: nosniff');
echo $html;
