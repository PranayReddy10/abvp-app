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
            // The same ad is shown to one person at most this many times a day.
            'per_person_daily' => max(1, min(20, (int) ($s['ads.per_person_daily'] ?? 3))),
            // 0: Google only fills slots when no own ad or promotion is left; N: every Nth slot is Google.
            'google_every' => max(0, min(10, (int) ($s['ads.google_every'] ?? 0))),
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
        $promo = \App\Services\Promotions::settings();
        // Ads whose button opens Promote: only where buying is allowed. Never in the iPhone
        // app unless admin allowed it there (Apple rules on paying outside the app).
        $platform = \App\Services\Security::platform($request);
        $promoteOk = $promo['enabled'] && ($platform !== 'ios' || $promo['ios_button']);
        $cap = $set['per_person_daily'];
        $seen = \App\Services\AdStats::seenToday($viewer);
        $day = \App\Services\AdStats::today();
        $ads = $set['enabled']
            ? Ad::live()->with('post.author.profile', 'subject.profile')->orderByDesc('id')->limit(60)->get()
                ->filter(fn (Ad $a) => \App\Services\Promotions::servesTo($a, $state))
                ->filter(fn (Ad $a) => ($seen[$a->id] ?? 0) < $cap)
                ->filter(fn (Ad $a) => $promoteOk || ! $a->opensPromote())
                // Paid promotions first, then your own ads; inside each group a different order
                // per person and day, so everyone does not get the same ad first.
                ->sortBy(fn (Ad $a) => [$a->owner_id === null ? 1 : 0, crc32($a->id.'.'.($viewer?->id ?? 0).'.'.$day)])
                ->take(30)
                ->map(fn (Ad $a) => [...$a->present(), 'paid' => $a->owner_id !== null, 'left_today' => $cap - ($seen[$a->id] ?? 0)])
                ->values()
            : collect();

        return $this->ok([
            'enabled' => $set['enabled'],
            'feed_every' => $set['feed_every'],
            'reels_every' => $set['reels_every'],
            'per_person_daily' => $cap,
            'google_every' => $set['google_every'],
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

    public function impression(\Illuminate\Http\Request $request, Ad $ad)
    {
        \App\Services\AdStats::record($ad, $request->user(), \App\Services\Security::platform($request), 'view');
        if ($ad->owner_id !== null) {
            \App\Services\Promotions::countView($ad);

            return $this->ok(null);
        }
        $ad->increment('impressions');

        return $this->ok(null);
    }

    public function click(\Illuminate\Http\Request $request, Ad $ad)
    {
        \App\Services\AdStats::record($ad, $request->user(), \App\Services\Security::platform($request), 'click');
        $ad->increment('clicks');

        return $this->ok(null);
    }

    /** A Google AdMob ad was shown or tapped in the app (counted for admin insights). */
    public function network(\Illuminate\Http\Request $request)
    {
        $d = $request->validate(['placement' => ['required', 'in:feed,reels'], 'event' => ['required', 'in:impression,click']]);
        \App\Services\AdStats::network($d['placement'], \App\Services\Security::platform($request), $d['event'] === 'click' ? 'click' : 'view');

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
