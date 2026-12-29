<?php

namespace App\Http\Controllers\Api\V1\Admin;

use App\Http\Controllers\Controller;
use App\Models\MemberProfile;
use App\Models\MembershipApplication as Application;
use App\Models\OrgUnit;
use App\Services\AccessControl;
use App\Support\ApiException;
use Illuminate\Http\Request;
use Illuminate\Support\Carbon;
use Illuminate\Support\Facades\DB;

/**
 * Area-by-area comparison (Prants at national level, Vibhags inside a Prant, and so on) plus
 * trends, blood groups, platforms and when members post. Grouping is done in PHP so the same
 * code runs on MySQL and SQLite.
 */
class PrantInsightsController extends Controller
{
    public function __invoke(Request $request, AccessControl $access)
    {
        $request->validate([
            'days' => ['nullable', 'integer', 'in:7,30,90,365'],
            'unit_id' => ['nullable', 'integer', 'exists:org_units,id'],
        ]);
        $user = $request->user();
        $this->authorizeIn('analytics.view');
        $scope = $request->filled('unit_id') ? OrgUnit::find($request->integer('unit_id')) : $access->primaryScope($user);
        if (! $scope || ! $access->canIn($user, 'analytics.view', $scope)) {
            throw new ApiException('FORBIDDEN_SCOPE', 'That area is outside your scope.', 403);
        }

        $days = $request->integer('days', 30);
        $from = now()->subDays($days)->startOfDay();
        $prevFrom = (clone $from)->subDays($days);

        // Every unit in scope → the child area it sits in.
        $areas = OrgUnit::where('parent_id', $scope->id)->orderBy('name')->get(['id', 'name', 'type', 'path']);
        $units = OrgUnit::within($scope)->get(['id', 'path']);
        $areaOf = [];
        foreach ($units as $u) {
            foreach ($areas as $a) {
                if (str_starts_with($u->path, $a->path)) {
                    $areaOf[$u->id] = $a->id;
                    break;
                }
            }
        }

        $profiles = MemberProfile::whereIn('org_unit_id', $units->pluck('id'))
            ->leftJoin('users', 'users.id', '=', 'member_profiles.user_id')
            ->get(['member_profiles.user_id', 'member_profiles.org_unit_id', 'member_profiles.membership_status',
                'member_profiles.approved_at', 'member_profiles.gender', 'member_profiles.blood_group',
                'member_profiles.created_at', 'users.last_seen_at']);
        $approved = $profiles->where('membership_status', MemberProfile::STATUS_APPROVED);
        $userArea = $approved->mapWithKeys(fn ($p) => [$p->user_id => $areaOf[$p->org_unit_id] ?? null]);
        $userIds = $approved->pluck('user_id');

        $posts = DB::table('posts')->whereIn('user_id', $userIds)->where('created_at', '>=', $prevFrom)
            ->get(['id', 'user_id', 'created_at']);
        $inPeriod = fn ($at) => Carbon::parse($at)->gte($from);
        $postsNow = $posts->filter(fn ($p) => $inPeriod($p->created_at));
        $likes = DB::table('post_likes')->whereIn('post_id', $postsNow->pluck('id'))->count();
        $comments = DB::table('post_comments')->whereIn('user_id', $userIds)->where('created_at', '>=', $from)->get(['user_id', 'created_at']);
        $pending = Application::whereIn('org_unit_id', $units->pluck('id'))->where('status', Application::SUBMITTED)->get(['org_unit_id']);

        // Per-area rows.
        $rows = $areas->map(function ($a) use ($approved, $areaOf, $from, $prevFrom, $postsNow, $comments, $userArea, $pending) {
            $mine = $approved->filter(fn ($p) => ($areaOf[$p->org_unit_id] ?? null) === $a->id);
            $new = $mine->filter(fn ($p) => $p->approved_at && $p->approved_at->gte($from))->count();
            $prev = $mine->filter(fn ($p) => $p->approved_at && $p->approved_at->gte($prevFrom) && $p->approved_at->lt($from))->count();
            $active = $mine->filter(fn ($p) => $p->last_seen_at && Carbon::parse($p->last_seen_at)->gte(now()->subDays(7)))->count();
            $posts = $postsNow->filter(fn ($p) => ($userArea[$p->user_id] ?? null) === $a->id)->count();
            $cmts = $comments->filter(fn ($c) => ($userArea[$c->user_id] ?? null) === $a->id)->count();
            $total = $mine->count();

            return [
                'id' => $a->id,
                'name' => $a->name,
                'type' => $a->type,
                'members' => $total,
                'new' => $new,
                'growth' => $prev ? round(($new - $prev) / $prev * 100) : ($new ? null : 0),
                'active_7d' => $active,
                'active_rate' => $total ? round($active / $total * 100) : null,
                'posts' => $posts,
                'comments' => $cmts,
                'pending' => $pending->filter(fn ($x) => ($areaOf[$x->org_unit_id] ?? null) === $a->id)->count(),
                'female' => $mine->where('gender', 'female')->count(),
                'male' => $mine->where('gender', 'male')->count(),
                'has_children' => OrgUnit::where('parent_id', $a->id)->exists(),
            ];
        })->sortByDesc('members')->values();

        // Day (or week, for a year) buckets.
        $byWeek = $days > 90;
        $bucket = fn (Carbon $d) => $byWeek ? $d->copy()->startOfWeek()->toDateString() : $d->toDateString();
        $series = [];
        for ($d = $from->copy(); $d->lte(now()); $d->addDays($byWeek ? 7 : 1)) {
            $series[$bucket($d)] = ['date' => $bucket($d), 'members' => 0, 'posts' => 0, 'comments' => 0];
        }
        foreach ($approved as $p) {
            if ($p->approved_at && $p->approved_at->gte($from) && isset($series[$k = $bucket($p->approved_at)])) {
                $series[$k]['members']++;
            }
        }
        foreach ($postsNow as $p) {
            if (isset($series[$k = $bucket(Carbon::parse($p->created_at))])) {
                $series[$k]['posts']++;
            }
        }
        foreach ($comments as $c) {
            if (isset($series[$k = $bucket(Carbon::parse($c->created_at))])) {
                $series[$k]['comments']++;
            }
        }

        // When members post: weekday × 3-hour slot (India time).
        $heat = array_fill(0, 7, array_fill(0, 8, 0));
        foreach ($postsNow as $p) {
            $t = Carbon::parse($p->created_at)->timezone('Asia/Kolkata');
            $heat[$t->dayOfWeekIso - 1][intdiv($t->hour, 3)]++;
        }

        $blood = collect(['A+', 'A-', 'B+', 'B-', 'O+', 'O-', 'AB+', 'AB-'])
            ->map(fn ($g) => ['label' => $g, 'count' => $approved->where('blood_group', $g)->count()]);
        $platforms = DB::table('user_platforms')->whereIn('user_id', $userIds)->select('platform', DB::raw('count(*) as n'))
            ->groupBy('platform')->pluck('n', 'platform');
        $prevNew = $approved->filter(fn ($p) => $p->approved_at && $p->approved_at->gte($prevFrom) && $p->approved_at->lt($from))->count();
        $new = $approved->filter(fn ($p) => $p->approved_at && $p->approved_at->gte($from))->count();
        $active7 = $approved->filter(fn ($p) => $p->last_seen_at && Carbon::parse($p->last_seen_at)->gte(now()->subDays(7)))->count();
        $active1 = $approved->filter(fn ($p) => $p->last_seen_at && Carbon::parse($p->last_seen_at)->gte(now()->subDay()))->count();

        return $this->ok([
            'scope' => ['id' => $scope->id, 'name' => $scope->name, 'type' => $scope->type, 'label' => $scope->label() ?: $scope->name],
            'area_type' => $areas->first()?->type,
            'days' => $days,
            'summary' => [
                'members' => $approved->count(),
                'new' => $new,
                'growth' => $prevNew ? round(($new - $prevNew) / $prevNew * 100) : null,
                'active_1d' => $active1,
                'active_7d' => $active7,
                'posts' => $postsNow->count(),
                'comments' => $comments->count(),
                'likes' => $likes,
                'pending' => $pending->count(),
                'blood_given' => $blood->sum('count'),
            ],
            'areas' => $rows,
            'series' => array_values($series),
            'by_week' => $byWeek,
            'heatmap' => $heat,
            'blood_groups' => $blood->values(),
            'gender' => [
                ['label' => 'Female', 'count' => $approved->where('gender', 'female')->count()],
                ['label' => 'Male', 'count' => $approved->where('gender', 'male')->count()],
                ['label' => 'Other', 'count' => $approved->where('gender', 'other')->count()],
                ['label' => 'Not given', 'count' => $approved->filter(fn ($p) => ! $p->gender)->count()],
            ],
            'platforms' => [
                ['label' => 'Android', 'count' => (int) ($platforms['android'] ?? 0)],
                ['label' => 'iPhone', 'count' => (int) ($platforms['ios'] ?? 0)],
                ['label' => 'Website', 'count' => (int) ($platforms['web'] ?? $platforms['website'] ?? 0)],
            ],
        ]);
    }
}
