<?php

namespace App\Http\Controllers\Api\V1\Admin;

use App\Http\Controllers\Controller;
use App\Models\Setting;
use App\Support\ApiException;
use Illuminate\Http\Request;

/**
 * Settings → YouTube Live. While a live link is on, the app shows a Live button in its bottom
 * menu and the website a Live link; switched off or empty, both disappear.
 */
class LiveController extends Controller
{
    /** What the app and website read (inside GET /site). Null when nothing is live. */
    public static function current(): ?array
    {
        $s = Setting::allValues();
        $url = $s['live.url'] ?? null;
        if (($s['live.enabled'] ?? '0') !== '1' || ! $url) {
            return null;
        }

        return ['title' => $s['live.title'] ?? null, 'url' => $url, 'video_id' => self::videoId($url)];
    }

    /** The YouTube video id from watch?v=, youtu.be/, /live/, /shorts/ or /embed/ links; null for a channel's /live page. */
    public static function videoId(string $url): ?string
    {
        $u = parse_url(trim($url));
        $host = strtolower(preg_replace('/^(www\.|m\.)/', '', $u['host'] ?? ''));
        $path = $u['path'] ?? '';
        if ($host === 'youtu.be') {
            $id = trim($path, '/');
        } else {
            parse_str($u['query'] ?? '', $q);
            $id = $q['v'] ?? (preg_match('#^/(live|shorts|embed)/([^/?]+)#', $path, $m) ? $m[2] : null);
        }

        return is_string($id) && preg_match('/^[A-Za-z0-9_-]{11}$/', $id) ? $id : null;
    }

    public function show()
    {
        $this->authorizeIn('settings.manage');
        $s = Setting::allValues();

        return $this->ok([
            'enabled' => ($s['live.enabled'] ?? '0') === '1',
            'url' => $s['live.url'] ?? null,
            'title' => $s['live.title'] ?? null,
            'video_id' => isset($s['live.url']) ? self::videoId($s['live.url']) : null,
        ]);
    }

    public function update(Request $request)
    {
        $this->authorizeIn('settings.manage');
        $data = $request->validate([
            'enabled' => ['required', 'boolean'],
            'url' => ['nullable', 'url', 'max:300'],
            'title' => ['nullable', 'string', 'max:120'],
        ]);
        $url = trim((string) ($data['url'] ?? '')) ?: null;
        if ($url) {
            $host = strtolower(preg_replace('/^(www\.|m\.)/', '', (string) parse_url($url, PHP_URL_HOST)));
            if (! in_array($host, ['youtube.com', 'youtu.be'], true)) {
                throw new ApiException('NOT_YOUTUBE', 'Paste a YouTube link (youtube.com or youtu.be).', 422);
            }
        }
        if ($data['enabled'] && ! $url) {
            throw new ApiException('LIVE_URL_REQUIRED', 'Paste the YouTube live link before switching Live on.', 422);
        }
        Setting::putMany([
            'live.enabled' => $data['enabled'] ? '1' : '0',
            'live.url' => $url,
            'live.title' => trim((string) ($data['title'] ?? '')) ?: null,
        ], $request->user()->id);

        return $this->show();
    }
}
