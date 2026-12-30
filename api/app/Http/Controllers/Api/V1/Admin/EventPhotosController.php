<?php

namespace App\Http\Controllers\Api\V1\Admin;

use App\Http\Controllers\Controller;
use App\Models\Setting;
use App\Support\ApiException;
use Illuminate\Http\Request;

/**
 * Settings → Event photos (Kwikpic). With a Kwikpic group link switched on, the app and website
 * show a "Find my photos" button. It opens the Kwikpic page inside the app, where the person takes
 * a selfie and Kwikpic finds their photos. No face data passes through ABVP Connect.
 */
class EventPhotosController extends Controller
{
    /** What the app and website read (inside GET /site). Null when switched off. */
    public static function current(): ?array
    {
        $s = Setting::allValues();
        $url = $s['photos.url'] ?? null;
        if (($s['photos.enabled'] ?? '0') !== '1' || ! $url) {
            return null;
        }

        return ['title' => $s['photos.title'] ?? null, 'url' => $url];
    }

    /** kwikpic.in, kwikpic.com and their subdomains, or Kwikpic's share links (kwikpic-in.app.link), over https. */
    public static function isKwikpic(string $url): bool
    {
        $u = parse_url(trim($url));
        $host = strtolower($u['host'] ?? '');

        return ($u['scheme'] ?? '') === 'https'
            && ((bool) preg_match('/(^|\.)kwikpic\.(in|com)$/', $host) || (bool) preg_match('/^kwikpic[a-z0-9-]*\.app\.link$/', $host));
    }

    /**
     * Kwikpic share links (kwikpic-in.app.link/…?groupCode=X) open the Kwikpic app or the Play
     * Store / App Store on phones. The same group on Kwikpic's website opens in any browser, so
     * the in-app browser can show it: turn share links into that web address.
     */
    public static function webLink(string $url): string
    {
        $u = parse_url(trim($url));
        if (! preg_match('/\.app\.link$/', strtolower($u['host'] ?? ''))) {
            return trim($url);
        }
        parse_str($u['query'] ?? '', $q);
        $code = is_string($q['groupCode'] ?? null) ? $q['groupCode'] : '';

        return preg_match('/^[A-Za-z0-9]{4,20}$/', $code)
            ? 'https://www.kwikpic.in/auth/login?uCode='.$code.'&groupCode='.$code
            : trim($url);
    }

    public function show()
    {
        $this->authorizeIn('settings.manage');
        $s = Setting::allValues();

        return $this->ok([
            'enabled' => ($s['photos.enabled'] ?? '0') === '1',
            'url' => $s['photos.url'] ?? null,
            'title' => $s['photos.title'] ?? null,
        ]);
    }

    public function update(Request $request)
    {
        $this->authorizeIn('settings.manage');
        $data = $request->validate([
            'enabled' => ['required', 'boolean'],
            'url' => ['nullable', 'string', 'max:500'],
            'title' => ['nullable', 'string', 'max:120'],
        ]);
        $url = trim((string) ($data['url'] ?? '')) ?: null;
        if ($url && ! self::isKwikpic($url)) {
            throw new ApiException('NOT_KWIKPIC', 'Paste the Kwikpic group link (https://kwikpic-in.app.link/… or kwikpic.in).', 422);
        }
        if ($url) {
            $url = self::webLink($url);
        }
        if ($data['enabled'] && ! $url) {
            throw new ApiException('PHOTOS_URL_REQUIRED', 'Paste the Kwikpic group link before switching it on.', 422);
        }
        Setting::putMany([
            'photos.enabled' => $data['enabled'] ? '1' : '0',
            'photos.url' => $url,
            'photos.title' => trim((string) ($data['title'] ?? '')) ?: null,
        ], $request->user()->id);

        return $this->show();
    }
}
