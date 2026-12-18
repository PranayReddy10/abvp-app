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
    public function index(\Illuminate\Http\Request $request)
    {
        $set = self::settings();
        $viewer = $request->user();
        $state = $viewer?->prant ?: $viewer?->profile?->orgUnit?->ancestorOfType('state')?->name;
        $ads = $set['enabled']
            ? Ad::live()->with('post.author.profile', 'subject.profile')->orderByDesc('id')->limit(60)->get()
                ->filter(fn (Ad $a) => \App\Services\Promotions::servesTo($a, $state))
                ->take(30)->map->present()->values()
            : collect();
        $promo = \App\Services\Promotions::settings();

        return $this->ok([
            'enabled' => $set['enabled'],
            'feed_every' => $set['feed_every'],
            'reels_every' => $set['reels_every'],
            'admob' => $set['enabled'] && $set['admob']['enabled'] ? $set['admob'] : ['enabled' => false],
            'ads' => $ads,
            // Where the app shows "Promote" buttons that open ads.abvpconnect.org.
            'promotions' => [
                'enabled' => $promo['enabled'],
                'ios_button' => $promo['enabled'] && $promo['ios_button'],
                'url' => config('abvp.ads_url'),
            ],
        ]);
    }

    public function impression(Ad $ad)
    {
        if ($ad->owner_id !== null) {
            \App\Services\Promotions::countView($ad);

            return $this->ok(null);
        }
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
