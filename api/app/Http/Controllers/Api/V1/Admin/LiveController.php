<?php

namespace App\Http\Controllers\Api\V1\Admin;

use App\Http\Controllers\Controller;
use App\Models\Setting;
use App\Support\ApiException;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\Http;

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

    /**
     * POST /live/ping while someone watches in the app (every 30 s). Returns how many are watching:
     * YouTube's own live count when an API key is set (everyone, app and YouTube), else the
     * people watching inside the app.
     */
    public function ping(Request $request)
    {
        $data = $request->validate(['device' => ['required', 'string', 'min:8', 'max:64', 'regex:/^[A-Za-z0-9_-]+$/']]);
        $live = self::current();
        if (! $live) {
            return $this->ok(['viewers' => null, 'source' => null]);
        }
        // People in the app right now: each device counts once, gone after 70 s without a ping.
        $now = time();
        $watchers = array_filter((array) Cache::get('live.watchers', []), fn ($t) => $t > $now - 70);
        $watchers[$data['device']] = $now;
        Cache::put('live.watchers', $watchers, 300);

        $yt = $live['video_id'] ? self::youtubeViewers($live['video_id']) : null;

        return $this->ok($yt !== null
            ? ['viewers' => $yt, 'source' => 'youtube']
            : ['viewers' => count($watchers), 'source' => 'app']);
    }

    /** YouTube's concurrent viewers for a live video, checked at most every 30 s. Null without a key or on error. */
    public static function youtubeViewers(string $videoId): ?int
    {
        $key = Setting::allValues()['live.youtube_key_secret'] ?? null;
        if (! $key) {
            return null;
        }

        return Cache::remember("live.yt.$videoId", 30, function () use ($videoId, $key) {
            $res = rescue(fn () => Http::timeout(5)->get('https://www.googleapis.com/youtube/v3/videos', [
                'part' => 'liveStreamingDetails', 'id' => $videoId, 'key' => $key,
            ]), null, false);
            $n = $res?->successful() ? ($res->json('items.0.liveStreamingDetails.concurrentViewers')) : null;

            return is_numeric($n) ? (int) $n : null;
        });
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
            // Never sent back; only whether one is saved.
            'youtube_key_set' => ! empty($s['live.youtube_key_secret']),
        ]);
    }

    public function update(Request $request)
    {
        $this->authorizeIn('settings.manage');
        $data = $request->validate([
            'enabled' => ['required', 'boolean'],
            'url' => ['nullable', 'url', 'max:300'],
            'title' => ['nullable', 'string', 'max:120'],
            'youtube_key' => ['nullable', 'string', 'max:100'],
            'remove_youtube_key' => ['nullable', 'boolean'],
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
        if (! empty($data['remove_youtube_key'])) {
            Setting::putMany(['live.youtube_key_secret' => null], $request->user()->id);
        } elseif ($key = trim((string) ($data['youtube_key'] ?? ''))) {
            Setting::putMany(['live.youtube_key_secret' => $key], $request->user()->id);
        }
        Cache::forget('live.watchers');

        return $this->show();
    }
}
