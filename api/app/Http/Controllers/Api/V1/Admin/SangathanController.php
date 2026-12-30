<?php

namespace App\Http\Controllers\Api\V1\Admin;

use App\Http\Controllers\Controller;
use App\Models\MemberProfile;
use App\Models\OrgUnit;
use App\Models\SangathanMember;
use App\Models\SangathanPost;
use App\Models\SangathanTeam;
use App\Models\Setting;
use App\Services\Sangathan;
use App\Support\ApiException;
use Illuminate\Http\Request;
use Illuminate\Validation\Rule;

/** Admin: who holds which dayitva where, the list of posts and teams, and the current term. */
class SangathanController extends Controller
{
    public function __construct(private Sangathan $sangathan) {}

    public function show(Request $request, ?OrgUnit $unit = null)
    {
        $this->authorizeIn('responsibilities.manage');
        $unit = $unit?->exists ? $unit : (app(\App\Services\AccessControl::class)->primaryScope($request->user()) ?? Sangathan::national());
        $this->authorizeIn('responsibilities.manage', $unit);
        $node = $this->sangathan->node($unit, true);

        return $this->ok($node + [
            'posts' => SangathanPost::where('level', $this->level($unit))->orderBy('rank')->get(['id', 'name', 'name_hi', 'rank']),
            'all_teams' => SangathanTeam::orderBy('rank')->get(['id', 'name', 'name_hi', 'rank']),
        ]);
    }

    public function store(Request $request)
    {
        $data = $request->validate([
            'member' => ['required', 'string', 'max:40'],
            'org_unit_id' => ['required', 'integer', 'exists:org_units,id'],
            'post_id' => ['nullable', 'integer', 'exists:sangathan_posts,id', 'required_without:team_id'],
            'team_id' => ['nullable', 'integer', 'exists:sangathan_teams,id', 'required_without:post_id'],
            'team_role' => ['nullable', Rule::in(['head', 'member'])],
        ]);
        $unit = OrgUnit::findOrFail($data['org_unit_id']);
        $this->authorizeIn('responsibilities.manage', $unit);
        $profile = MemberProfile::findByHandle(ltrim(trim($data['member']), '@'));
        if (! $profile) {
            throw new ApiException('MEMBER_NOT_FOUND', 'No member with that member number or username.', 422);
        }
        if (! empty($data['post_id']) && SangathanPost::find($data['post_id'])->level !== $this->level($unit)) {
            throw new ApiException('WRONG_LEVEL', 'That post belongs to a different level.', 422);
        }
        $row = SangathanMember::firstOrCreate([
            'user_id' => $profile->user_id,
            'org_unit_id' => $unit->id,
            'post_id' => empty($data['team_id']) ? $data['post_id'] : null,
            'team_id' => $data['team_id'] ?? null,
            'term' => Sangathan::term(),
        ], [
            'team_role' => empty($data['team_id']) ? null : ($data['team_role'] ?? 'member'),
            'added_by' => $request->user()->id,
        ]);

        return $this->ok(['id' => $row->id], 201);
    }

    public function destroy(SangathanMember $member)
    {
        $this->authorizeIn('responsibilities.manage', $member->orgUnit);
        $member->delete();

        return $this->ok(['deleted' => true]);
    }

    /** Posts and teams lists, and the term: national admins only (they apply to the whole country). */
    public function settings(Request $request)
    {
        $this->authorizeIn('vibhags.manage');
        $data = $request->validate([
            'term' => ['nullable', 'string', 'regex:/^\d{4}-\d{2}$/'],
            'posts' => ['nullable', 'array', 'max:200'],
            'posts.*.id' => ['nullable', 'integer'],
            'posts.*.level' => ['required', Rule::in(Sangathan::LEVELS)],
            'posts.*.name' => ['required', 'string', 'max:80'],
            'posts.*.name_hi' => ['nullable', 'string', 'max:80'],
            'posts.*.rank' => ['nullable', 'integer', 'min:0', 'max:999'],
            'posts.*.delete' => ['nullable', 'boolean'],
            'teams' => ['nullable', 'array', 'max:100'],
            'teams.*.id' => ['nullable', 'integer'],
            'teams.*.name' => ['required', 'string', 'max:80'],
            'teams.*.name_hi' => ['nullable', 'string', 'max:80'],
            'teams.*.rank' => ['nullable', 'integer', 'min:0', 'max:999'],
            'teams.*.delete' => ['nullable', 'boolean'],
        ]);
        if (! empty($data['term'])) {
            Setting::putMany(['sangathan.term' => $data['term']], $request->user()->id);
        }
        foreach ([['posts', SangathanPost::class], ['teams', SangathanTeam::class]] as [$key, $model]) {
            foreach ($data[$key] ?? [] as $row) {
                $found = ! empty($row['id']) ? $model::find($row['id']) : null;
                if (! empty($row['delete'])) {
                    $found?->delete();

                    continue;
                }
                $values = collect($row)->only($key === 'posts' ? ['level', 'name', 'name_hi', 'rank'] : ['name', 'name_hi', 'rank'])->all();
                $found ? $found->update($values) : $model::create($values + ['rank' => $row['rank'] ?? 100]);
            }
        }

        return $this->ok([
            'term' => Sangathan::term(),
            'posts' => SangathanPost::orderBy('level')->orderBy('rank')->get(['id', 'level', 'name', 'name_hi', 'rank']),
            'teams' => SangathanTeam::orderBy('rank')->get(['id', 'name', 'name_hi', 'rank']),
        ]);
    }

    private function level(OrgUnit $unit): string
    {
        return $unit->parent_id === null ? 'national' : (in_array($unit->type, Sangathan::LEVELS, true) ? $unit->type : 'unit');
    }
}
