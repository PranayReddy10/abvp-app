<?php

namespace App\Services;

use App\Models\Ad;
use App\Models\User;
use Illuminate\Support\Carbon;
use Illuminate\Support\Facades\DB;

/** Per-person ad counts (for the daily limit) and the numbers behind admin insights. */
class AdStats
{
    public static function today(): string
    {
        return now('Asia/Kolkata')->toDateString();
    }

    private static function stateOf(?User $u): ?string
    {
        return $u?->prant ?: $u?->profile?->orgUnit?->ancestorOfType('state')?->name;
    }

    /** Adds one view or tap for this person today. */
    public static function record(Ad $ad, ?User $u, string $platform, string $what): void
    {
        if (! $u) {
            return;
        }
        $day = self::today();
        $col = $what === 'click' ? 'clicks' : 'views';
        $state = self::stateOf($u);
        DB::table('ad_views')->upsert(
            [['ad_id' => $ad->id, 'user_id' => $u->id, 'day' => $day, 'state' => $state, 'platform' => $platform, $col => 1]],
            ['ad_id', 'user_id', 'day'],
            [$col => DB::raw($col.' + 1'), 'platform' => $platform],
        );
    }

    /** How many times this person saw each ad today: [ad_id => views]. */
    public static function seenToday(?User $u): array
    {
        if (! $u) {
            return [];
        }

        return DB::table('ad_views')->where('user_id', $u->id)->where('day', self::today())
            ->pluck('views', 'ad_id')->map(fn ($v) => (int) $v)->all();
    }

    public static function network(string $placement, string $platform, string $what): void
    {
        $col = $what === 'click' ? 'clicks' : 'impressions';
        DB::table('ad_network_days')->upsert(
            [['day' => self::today(), 'placement' => $placement, 'platform' => $platform, $col => 1]],
            ['day', 'placement', 'platform'],
            [$col => DB::raw($col.' + 1')],
        );
    }

    /** The list of days from $days ago to today, as Y-m-d. */
    private static function range(int $days): array
    {
        $out = [];
        $end = Carbon::parse(self::today());
        for ($i = $days - 1; $i >= 0; $i--) {
            $out[] = $end->copy()->subDays($i)->toDateString();
        }

        return $out;
    }

    private static function ctr(int $views, int $clicks): float
    {
        return $views > 0 ? round($clicks / $views * 100, 1) : 0.0;
    }

    /** Everything on the admin Ads insights panel for the last $days days. */
    public static function overview(int $days): array
    {
        $days_ = self::range($days);
        $from = $days_[0];
        $rows = DB::table('ad_views')->join('ads', 'ads.id', '=', 'ad_views.ad_id')->where('ad_views.day', '>=', $from);

        $byDay = (clone $rows)->selectRaw('ad_views.day as day, (ads.owner_id IS NOT NULL) as paid, SUM(ad_views.views) v, SUM(ad_views.clicks) c')
            ->groupBy('ad_views.day', 'paid')->get();
        $net = DB::table('ad_network_days')->where('day', '>=', $from)
            ->selectRaw('day, SUM(impressions) v, SUM(clicks) c')->groupBy('day')->get()->keyBy(fn ($r) => (string) $r->day);

        $series = [];
        foreach ($days_ as $d) {
            $own = $byDay->first(fn ($r) => (string) $r->day === $d && ! $r->paid);
            $paid = $byDay->first(fn ($r) => (string) $r->day === $d && $r->paid);
            $g = $net[$d] ?? null;
            $series[] = [
                'day' => $d,
                'own' => (int) ($own->v ?? 0),
                'paid' => (int) ($paid->v ?? 0),
                'google' => (int) ($g->v ?? 0),
                'clicks' => (int) ($own->c ?? 0) + (int) ($paid->c ?? 0) + (int) ($g->c ?? 0),
            ];
        }

        $sum = fn (string $k) => array_sum(array_column($series, $k));
        $people = (int) (clone $rows)->distinct()->count('ad_views.user_id');
        $clicksOwn = (int) (clone $rows)->sum('ad_views.clicks');
        $netClicks = (int) DB::table('ad_network_days')->where('day', '>=', $from)->sum('clicks');
        $earned = (int) Ad::whereNotNull('owner_id')->whereNotNull('paid_at')->where('paid_at', '>=', Carbon::parse($from, 'Asia/Kolkata')->startOfDay())
            ->whereNull('refunded_at')->sum('amount');

        $top = (clone $rows)->selectRaw('ads.id, ads.advertiser, ads.kind, ads.owner_id, SUM(ad_views.views) v, SUM(ad_views.clicks) c, COUNT(DISTINCT ad_views.user_id) p')
            ->groupBy('ads.id', 'ads.advertiser', 'ads.kind', 'ads.owner_id')->orderByDesc('v')->limit(10)->get()
            ->map(fn ($r) => [
                'id' => $r->id, 'name' => $r->advertiser, 'paid' => $r->owner_id !== null,
                'kind' => $r->owner_id !== null ? (Promotions::KINDS[$r->kind][0] ?? $r->kind) : 'Your ad',
                'views' => (int) $r->v, 'people' => (int) $r->p, 'clicks' => (int) $r->c, 'ctr' => self::ctr((int) $r->v, (int) $r->c),
            ])->values();

        return [
            'days' => $days,
            'totals' => [
                'views' => $sum('own') + $sum('paid'),
                'own_views' => $sum('own'),
                'paid_views' => $sum('paid'),
                'google_views' => $sum('google'),
                'people' => $people,
                'clicks' => $clicksOwn,
                'google_clicks' => $netClicks,
                'ctr' => self::ctr($sum('own') + $sum('paid'), $clicksOwn),
                'earned_rupees' => intdiv($earned, 100),
                'live_promotions' => Ad::live()->whereNotNull('owner_id')->where('review_status', 'approved')->count(),
                'live_own' => Ad::live()->whereNull('owner_id')->count(),
            ],
            'series' => $series,
            'top' => $top,
            'states' => self::breakdown(clone $rows, 'state'),
            'platforms' => self::breakdown(clone $rows, 'platform'),
        ];
    }

    /** One ad: totals, day by day, states and platforms. */
    public static function forAd(Ad $ad, int $days): array
    {
        $days_ = self::range($days);
        $rows = DB::table('ad_views')->where('ad_id', $ad->id)->where('day', '>=', $days_[0]);
        $daily = (clone $rows)->selectRaw('day, SUM(views) v, SUM(clicks) c, COUNT(*) p')->groupBy('day')->get()
            ->keyBy(fn ($r) => (string) $r->day);
        $series = array_map(fn ($d) => [
            'day' => $d,
            'views' => (int) ($daily[$d]->v ?? 0),
            'people' => (int) ($daily[$d]->p ?? 0),
            'clicks' => (int) ($daily[$d]->c ?? 0),
        ], $days_);
        $views = (int) (clone $rows)->sum('views');
        $clicks = (int) (clone $rows)->sum('clicks');
        $people = (int) (clone $rows)->distinct()->count('user_id');
        $paid = $ad->owner_id !== null;
        $cpm = $paid ? (int) $ad->cpm : 0; // paise per 1,000 views

        return [
            'id' => $ad->id,
            'name' => $ad->advertiser,
            'paid' => $paid,
            'kind' => $paid ? (Promotions::KINDS[$ad->kind][0] ?? $ad->kind) : 'Your ad',
            'days' => $days,
            'totals' => [
                'views' => $views,
                'people' => $people,
                'clicks' => $clicks,
                'ctr' => self::ctr($views, $clicks),
                'per_person' => $people > 0 ? round($views / $people, 1) : 0,
                'all_time_views' => (int) $ad->impressions,
                'all_time_clicks' => (int) $ad->clicks,
                'goal_views' => $ad->max_views,
                'paid_rupees' => $paid ? intdiv((int) $ad->amount, 100) : null,
                'spent_rupees' => $paid && $cpm > 0 ? (int) min(intdiv((int) $ad->amount, 100), (int) round($ad->impressions * $cpm / 100000)) : null,
            ],
            'series' => $series,
            'states' => self::breakdown(clone $rows, 'state'),
            'platforms' => self::breakdown(clone $rows, 'platform'),
        ];
    }

    private static function breakdown($q, string $col): array
    {
        return $q->selectRaw("COALESCE(ad_views.$col, '') k, SUM(ad_views.views) v, COUNT(DISTINCT ad_views.user_id) p")
            ->groupBy('k')->orderByDesc('v')->limit(12)->get()
            ->map(fn ($r) => ['name' => $r->k !== '' ? $r->k : 'Unknown', 'views' => (int) $r->v, 'people' => (int) $r->p])->values()->all();
    }
}
