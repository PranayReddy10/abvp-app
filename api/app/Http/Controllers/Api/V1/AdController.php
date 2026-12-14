<?php

namespace App\Http\Controllers\Api\V1;

use App\Http\Controllers\Controller;
use App\Models\Ad;
use App\Models\Setting;
use App\Services\MediaStorage;

/**
 * Ads between Community posts and reels. Your own sponsored posts come first; when there are
 * none for a slot, the app can fill it with a Google AdMob ad (if switched on in admin).
 */
class AdController extends Controller
{
    /** Admin settings with defaults. */
    public static function settings(): array
    {
        $s = Setting::allValues();
        $every = fn (string $k, int $d) => max(2, min(30, (int) ($s[$k] ?? $d)));

        return [
            'enabled' => ($s['ads.enabled'] ?? '0') === '1',
            'feed_every' => $every('ads.feed_every', 5),
            'reels_every' => $every('ads.reels_every', 4),
            'admob' => [
                'enabled' => ($s['ads.admob_enabled'] ?? '0') === '1',
                'android_feed' => $s['ads.admob_android_feed'] ?? null,
                'android_reels' => $s['ads.admob_android_reels'] ?? null,
                'ios_feed' => $s['ads.admob_ios_feed'] ?? null,
                'ios_reels' => $s['ads.admob_ios_reels'] ?? null,
            ],
        ];
    }

    /** What the app and website need to place ads. */
    public function index()
    {
        $set = self::settings();
        $ads = $set['enabled']
            ? Ad::live()->orderByDesc('id')->limit(30)->get()->map->present()->values()
            : collect();

        return $this->ok([
            'enabled' => $set['enabled'],
            'feed_every' => $set['feed_every'],
            'reels_every' => $set['reels_every'],
            'admob' => $set['enabled'] && $set['admob']['enabled'] ? $set['admob'] : ['enabled' => false],
            'ads' => $ads,
        ]);
    }

    public function impression(Ad $ad)
    {
        $ad->increment('impressions');

        return $this->ok(null);
    }

    public function click(Ad $ad)
    {
        $ad->increment('clicks');

        return $this->ok(null);
    }

    /** The ad's photo or video, through a signed link. */
    public function media(Ad $ad)
    {
        $disk = $ad->media_path ? MediaStorage::read($ad->media_path) : null;
        abort_unless($disk !== null, 404);
        if (! MediaStorage::isLocal($disk)) {
            return redirect()->away($disk->temporaryUrl($ad->media_path, now()->addMinutes(120)));
        }

        return response()->file($disk->path($ad->media_path), ['Cache-Control' => 'private, max-age=1800']);
    }
}
