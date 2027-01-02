<?php

namespace App\Http\Controllers\Api\V1\Admin;

use App\Http\Controllers\Controller;
use App\Models\HelpRequest;
use App\Models\MemberProfile;
use App\Models\OrgUnit;
use App\Models\Post;
use App\Models\User;
use App\Services\AccessControl;
use App\Support\ApiException;
use Carbon\CarbonPeriod;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

/**
 * Analysis → App usage: how many people use ABVP Connect each day, new sign-ups, posts and
 * comments per day, where people use it, the busiest districts and the most liked posts.
 * Admins below national level see only members of their own area.
 */
class UsageController extends Controller
{
    private const TZ = 'Asia/Kolkata';

    public function __invoke(Request $request, AccessControl $access)
    {
        $request->validate(['days' => ['nullable', 'integer', 'in:1,3,7,30,90'], 'unit_id' => ['nullable', 'integer', 'exists:org_units,id']]);
        $this->authorizeIn('analytics.view');
        $user = $request->user();
        $scope = $request->filled('unit_id') ? OrgUnit::find($request->integer('unit_id')) : $access->primaryScope($user);
        if (! $access->canIn($user, 'analytics.view', $scope)) {
            throw new ApiException('FORBIDDEN_SCOPE', 'That area is outside your scope.', 403);
        }
        $national = ! $scope || $scope->type === 'national';
        $unitIds = $national ? null : OrgUnit::within($scope)->pluck('id');
        // Everyone in the area (users without a profile only count at national level).
        $people = fn ($q, string $col = 'user_id') => $national ? $q : $q->whereIn($col, MemberProfile::whereIn('org_unit_id', $unitIds)->select('user_id'));

        $days = $request->integer('days', 30);
        $from = now(self::TZ)->subDays($days - 1)->startOfDay();
        $fromUtc = $from->copy()->utc();
        $today = now(self::TZ)->toDateString();
        $byDay = fn ($q, string $col) => $q->get([$col])->groupBy(fn ($r) => \Carbon\Carbon::parse($r->{$col})->timezone(self::TZ)->toDateString())->map->count();

        $active = Schema::hasTable('user_active_days')
            ? $people(DB::table('user_active_days')->where('day', '>=', $from->toDateString()))->selectRaw('day, count(*) as n')->groupBy('day')->pluck('n', 'day')->mapWithKeys(fn ($n, $d) => [substr((string) $d, 0, 10) => (int) $n])
            : collect();
        $signups = $byDay($people(User::where('created_at', '>=', $fromUtc)->where('status', '!=', 'deleted'), 'id'), 'created_at');
        $posts = $byDay($people(Post::where('created_at', '>=', $fromUtc)->where(fn ($q) => $q->whereNull('repost_of_id')->orWhereNotNull('body'))), 'created_at');
        $comments = $byDay($people(DB::table('post_comments')->where('created_at', '>=', $fromUtc)), 'created_at');
        $tickets = Schema::hasTable('help_requests') ? $byDay($people(HelpRequest::where('created_at', '>=', $fromUtc)), 'created_at') : collect();

        $series = [];
        foreach (CarbonPeriod::create($from, now(self::TZ)->startOfDay()) as $d) {
            $k = $d->toDateString();
            $series[] = ['day' => $k, 'active' => $active[$k] ?? 0, 'signups' => $signups[$k] ?? 0, 'posts' => $posts[$k] ?? 0, 'comments' => $comments[$k] ?? 0, 'tickets' => $tickets[$k] ?? 0];
        }

        $activeSince = fn (int $n) => Schema::hasTable('user_active_days')
            ? $people(DB::table('user_active_days')->where('day', '>=', now(self::TZ)->subDays($n - 1)->toDateString()))->distinct()->count('user_id') : 0;

        // The busiest districts: people active in the period, and posts written.
        $activeIds = Schema::hasTable('user_active_days') ? $people(DB::table('user_active_days')->where('day', '>=', $from->toDateString()))->distinct()->pluck('user_id') : collect();
        $byUnit = MemberProfile::whereIn('user_id', $activeIds)->whereNotNull('org_unit_id')->selectRaw('org_unit_id, count(*) as n')->groupBy('org_unit_id')->pluck('n', 'org_unit_id');
        $postsByUnit = MemberProfile::join('posts', 'posts.user_id', '=', 'member_profiles.user_id')->where('posts.created_at', '>=', $fromUtc)
            ->when(! $national, fn ($q) => $q->whereIn('member_profiles.org_unit_id', $unitIds))
            ->selectRaw('member_profiles.org_unit_id, count(*) as n')->groupBy('member_profiles.org_unit_id')->pluck('n', 'org_unit_id');
        $units = OrgUnit::whereIn('id', $byUnit->keys()->merge($postsByUnit->keys())->unique())->get(['id', 'name', 'type'])->keyBy('id');
        $top = $units->map(fn ($u) => ['id' => $u->id, 'name' => $u->name, 'type' => $u->type, 'active' => (int) ($byUnit[$u->id] ?? 0), 'posts' => (int) ($postsByUnit[$u->id] ?? 0)])
            ->sortByDesc(fn ($r) => $r['active'] * 3 + $r['posts'])->take(10)->values();

        $topPosts = $people(Post::with('author.profile')->whereNull('hidden_at')->where('created_at', '>=', $fromUtc))
            ->orderByRaw('likes_count + comments_count * 2 desc')->limit(5)->get()
            ->map(fn (Post $p) => ['id' => $p->id, 'body' => \Illuminate\Support\Str::limit((string) $p->body, 90), 'author' => $p->author?->profile?->full_name ?: $p->author?->name, 'likes' => $p->likes_count, 'comments' => $p->comments_count, 'photos' => count($p->photos ?? []), 'video' => ! empty($p->videos)]);

        $platforms = Schema::hasTable('user_platforms')
            ? $people(DB::table('user_platforms')->where('last_seen_at', '>=', now()->subDays($days)))->selectRaw('platform, count(*) as n')->groupBy('platform')->pluck('n', 'platform')
            : collect();

        // Which app versions people are on (Android and iPhone), newest first.
        $versions = collect();
        if (Schema::hasTable('user_platforms') && Schema::hasColumn('user_platforms', 'app_build')) {
            $rows = $people(DB::table('user_platforms')->whereIn('platform', ['android', 'ios'])->where('last_seen_at', '>=', now()->subDays($days)))
                ->selectRaw('platform, app_build, max(app_version) as app_version, count(*) as n')->groupBy('platform', 'app_build')->get();
            $versions = $rows->groupBy(fn ($r) => $r->app_build === null ? 'old' : (string) $r->app_build)->map(function ($g, $key) {
                $first = $g->first();

                return [
                    'build' => $key === 'old' ? null : (int) $key,
                    'label' => $key === 'old' ? 'Unknown (very old app)' : \App\Services\Security::versionLabel((int) $key, $g->pluck('app_version')->filter()->first()),
                    'android' => (int) $g->where('platform', 'android')->sum('n'),
                    'ios' => (int) $g->where('platform', 'ios')->sum('n'),
                ];
            })->sortByDesc(fn ($r) => $r['build'] ?? -1)->values();
        }

        return $this->ok([
            'scope' => $scope ? ['id' => $scope->id, 'name' => $scope->name] : null,
            'days' => $days,
            'totals' => [
                'people' => $national ? User::where('status', '!=', 'deleted')->count() : MemberProfile::whereIn('org_unit_id', $unitIds)->count(),
                'active_today' => Schema::hasTable('user_active_days') ? $people(DB::table('user_active_days')->where('day', $today))->count() : 0,
                'active_7d' => $activeSince(7),
                'active_30d' => $activeSince(30),
                'signups' => array_sum(array_column($series, 'signups')),
                'posts' => array_sum(array_column($series, 'posts')),
                'comments' => array_sum(array_column($series, 'comments')),
                'tickets' => array_sum(array_column($series, 'tickets')),
            ],
            'series' => $series,
            'platforms' => collect(\App\Services\Security::PLATFORMS)->map(fn ($label, $k) => ['platform' => $k, 'label' => $label, 'people' => (int) ($platforms[$k] ?? 0)])->filter(fn ($r) => $r['people'] > 0)->sortByDesc('people')->values(),
            'app_versions' => $versions,
            'top_units' => $top,
            'top_posts' => $topPosts,
        ]);
    }
}
