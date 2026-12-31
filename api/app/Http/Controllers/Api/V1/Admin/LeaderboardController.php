<?php

namespace App\Http\Controllers\Api\V1\Admin;

use App\Http\Controllers\Controller;
use App\Models\MemberProfile;
use App\Models\OrgUnit;
use App\Services\AccessControl;
use App\Support\ApiException;
use Illuminate\Http\Request;
use Illuminate\Support\Carbon;
use Illuminate\Support\Facades\DB;

/**
 * The most active vibhags or jilas in the admin's area: posts and members joined in the period.
 * Score = posts + 3 × members joined. Grouping is done in PHP so it runs on MySQL and SQLite.
 */
class LeaderboardController extends Controller
{
    public function __invoke(Request $request, AccessControl $access)
    {
        $request->validate([
            'level' => ['nullable', 'in:vibhag,district'],
            'days' => ['nullable', 'integer', 'in:7,30,90,365'],
            'unit_id' => ['nullable', 'integer', 'exists:org_units,id'],
        ]);
        $user = $request->user();
        $this->authorizeIn('analytics.view');
        $scope = $request->filled('unit_id') ? OrgUnit::find($request->integer('unit_id')) : $access->primaryScope($user);
        if (! $scope || ! $access->canIn($user, 'analytics.view', $scope)) {
            throw new ApiException('FORBIDDEN_SCOPE', 'That area is outside your scope.', 403);
        }
        $level = $request->input('level', 'district');
        $days = $request->integer('days', 30);
        $from = now()->subDays($days)->startOfDay();

        $areas = OrgUnit::within($scope)->where('type', $level)->where('is_active', true)->get(['id', 'name', 'path', 'parent_id']);
        $parents = OrgUnit::whereIn('id', $areas->pluck('parent_id')->filter()->unique())->pluck('name', 'id');
        $units = OrgUnit::within($scope)->get(['id', 'path']);
        // Longest path first, so a unit maps to its own area.
        $sorted = $areas->sortByDesc(fn ($a) => strlen($a->path))->values();
        $areaOf = [];
        foreach ($units as $u) {
            foreach ($sorted as $a) {
                if (str_starts_with($u->path, $a->path)) {
                    $areaOf[$u->id] = $a->id;
                    break;
                }
            }
        }

        $profiles = MemberProfile::whereIn('org_unit_id', array_keys($areaOf))
            ->where('membership_status', MemberProfile::STATUS_APPROVED)
            ->get(['user_id', 'org_unit_id', 'approved_at']);
        $userArea = $profiles->mapWithKeys(fn ($p) => [$p->user_id => $areaOf[$p->org_unit_id] ?? null]);
        $posts = DB::table('posts')->whereIn('user_id', $profiles->pluck('user_id'))
            ->whereNull('repost_of_id')->where('created_at', '>=', $from)
            ->get(['user_id', 'likes_count', 'photos', 'videos']);

        $stat = [];
        foreach ($areas as $a) {
            $stat[$a->id] = ['members' => 0, 'joined' => 0, 'posts' => 0, 'likes' => 0, 'posters' => []];
        }
        foreach ($profiles as $p) {
            $id = $areaOf[$p->org_unit_id] ?? null;
            if ($id === null) {
                continue;
            }
            $stat[$id]['members']++;
            if ($p->approved_at && Carbon::parse($p->approved_at)->gte($from)) {
                $stat[$id]['joined']++;
            }
        }
        foreach ($posts as $p) {
            $id = $userArea[$p->user_id] ?? null;
            if ($id === null) {
                continue;
            }
            $stat[$id]['posts']++;
            $stat[$id]['likes'] += (int) $p->likes_count;
            $stat[$id]['posters'][$p->user_id] = true;
        }

        $rows = $areas->map(fn ($a) => [
            'id' => $a->id,
            'name' => $a->name,
            'parent' => $parents[$a->parent_id] ?? null,
            'members' => $stat[$a->id]['members'],
            'joined' => $stat[$a->id]['joined'],
            'posts' => $stat[$a->id]['posts'],
            'likes' => $stat[$a->id]['likes'],
            'posters' => count($stat[$a->id]['posters']),
            'score' => $stat[$a->id]['posts'] + 3 * $stat[$a->id]['joined'],
        ])->sortBy([['score', 'desc'], ['members', 'desc'], ['name', 'asc']])->values()
            ->map(fn ($r, $i) => ['rank' => $i + 1] + $r);

        return $this->ok([
            'scope' => ['id' => $scope->id, 'name' => $scope->name, 'type' => $scope->type],
            'level' => $level,
            'days' => $days,
            'rows' => $rows->all(),
            'totals' => [
                'areas' => $rows->count(),
                'active_areas' => $rows->where('posts', '>', 0)->count(),
                'posts' => $rows->sum('posts'),
                'joined' => $rows->sum('joined'),
            ],
        ]);
    }
}
