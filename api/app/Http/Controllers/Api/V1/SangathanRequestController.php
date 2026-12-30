<?php

namespace App\Http\Controllers\Api\V1;

use App\Http\Controllers\Controller;
use App\Models\MemberProfile;
use App\Models\OrgUnit;
use App\Models\SangathanMember;
use App\Models\SangathanPost;
use App\Models\SangathanRequest;
use App\Models\SangathanTeam;
use App\Services\Sangathan;
use App\Support\ApiException;
use Illuminate\Http\Request;
use Illuminate\Validation\Rule;

/**
 * Anyone signed in can ask to add, remove or correct a dayitva (their own or someone else's).
 * Only an admin changes the Sangathan; the person who asked sees the status.
 */
class SangathanRequestController extends Controller
{
    /** Posts for the chosen area's level, the teams, and (for a person) their current dayitvas. */
    public function options(Request $request)
    {
        $request->validate(['unit_id' => ['nullable', 'integer'], 'member' => ['nullable', 'string', 'max:40']]);
        $unit = $request->filled('unit_id') ? OrgUnit::find($request->integer('unit_id')) : Sangathan::national();
        $out = [
            'term' => Sangathan::term(),
            'kendriya_id' => Sangathan::national()?->id,
            'level' => $unit ? Sangathan::levelOf($unit) : null,
            'posts' => $unit ? SangathanPost::where('level', Sangathan::levelOf($unit))->orderBy('rank')->get(['id', 'name', 'name_hi']) : [],
            'teams' => SangathanTeam::orderBy('rank')->get(['id', 'name', 'name_hi']),
        ];
        if ($request->filled('member')) {
            $profile = MemberProfile::findByHandle(ltrim(trim($request->input('member')), '@'));
            $out['person'] = $profile ? ['name' => $profile->full_name, 'member_id' => $profile->member_id, 'username' => $profile->username] : null;
            $out['dayitvas'] = $profile ? $this->current($profile->user_id) : [];
        }

        return $this->ok($out);
    }

    public function index(Request $request)
    {
        return $this->ok(SangathanRequest::with(['subject.profile', 'orgUnit'])->where('user_id', $request->user()->id)
            ->latest('id')->limit(50)->get()->map->present()->values());
    }

    public function store(Request $request)
    {
        $user = $request->user();
        $data = $request->validate([
            'kind' => ['required', Rule::in(['add', 'remove', 'correction'])],
            'member' => ['nullable', 'string', 'max:40'],
            'org_unit_id' => ['nullable', 'integer', 'exists:org_units,id', 'required_if:kind,add'],
            'post_id' => ['nullable', 'integer', 'exists:sangathan_posts,id'],
            'team_id' => ['nullable', 'integer', 'exists:sangathan_teams,id'],
            'team_role' => ['nullable', Rule::in(['head', 'member'])],
            'sangathan_member_id' => ['nullable', 'integer', 'required_if:kind,remove'],
            'note' => ['nullable', 'string', 'max:500', 'required_if:kind,correction'],
        ]);
        if (SangathanRequest::where('user_id', $user->id)->where('status', 'pending')->count() >= 10) {
            throw new ApiException('TOO_MANY_REQUESTS', 'You already have 10 requests waiting. Please wait for an admin to look at them.', 422);
        }

        $subject = $user;
        if (! empty($data['member'])) {
            $profile = MemberProfile::findByHandle(ltrim(trim($data['member']), '@'));
            if (! $profile) {
                throw new ApiException('MEMBER_NOT_FOUND', 'No member with that member number or username. They need to sign up on ABVP Connect first.', 422);
            }
            $subject = $profile->user;
        }
        $unit = ! empty($data['org_unit_id']) ? OrgUnit::find($data['org_unit_id']) : null;
        $summary = null;

        if ($data['kind'] === 'add') {
            if (empty($data['post_id']) && empty($data['team_id'])) {
                throw new ApiException('CHOOSE_DAYITVA', 'Choose the dayitva.', 422);
            }
            if (! empty($data['post_id'])) {
                $post = SangathanPost::find($data['post_id']);
                if ($post->level !== Sangathan::levelOf($unit)) {
                    throw new ApiException('WRONG_LEVEL', 'That post belongs to a different level.', 422);
                }
                $summary = $post->name;
                $data['team_id'] = null;
            } else {
                $summary = SangathanTeam::find($data['team_id'])->name.' team '.($data['team_role'] === 'head' ? 'head' : 'member');
                $data['post_id'] = null;
                $data['team_role'] = $data['team_role'] ?? 'member';
            }
            $summary .= ' · '.($unit->parent_id === null ? 'Bharat' : $unit->name);
            $dup = SangathanRequest::where('subject_user_id', $subject->id)->where('status', 'pending')->where('kind', 'add')
                ->where('org_unit_id', $unit->id)->where('post_id', $data['post_id'])->where('team_id', $data['team_id'])->exists();
            if ($dup) {
                throw new ApiException('ALREADY_REQUESTED', 'This has already been requested and is waiting for an admin.', 422);
            }
        } elseif ($data['kind'] === 'remove') {
            $row = SangathanMember::with(['post', 'team', 'orgUnit'])->where('id', $data['sangathan_member_id'])->where('user_id', $subject->id)->first();
            if (! $row) {
                throw new ApiException('NOT_FOUND', 'That dayitva was not found for this person.', 422);
            }
            $unit = $row->orgUnit;
            $summary = $this->label($row);
        }

        // No area given (a correction): send it to the person's own prant admins.
        if (! $unit) {
            $home = $subject->profile?->orgUnit;
            $unit = $home ? ($home->ancestorOfType('state') ?? $home) : null;
        }

        $req = SangathanRequest::create([
            'user_id' => $user->id,
            'subject_user_id' => $subject->id,
            'kind' => $data['kind'],
            'org_unit_id' => $unit?->id,
            'post_id' => $data['kind'] === 'add' ? $data['post_id'] : null,
            'team_id' => $data['kind'] === 'add' ? $data['team_id'] : null,
            'team_role' => $data['kind'] === 'add' ? ($data['team_role'] ?? null) : null,
            'sangathan_member_id' => $data['kind'] === 'remove' ? $data['sangathan_member_id'] : null,
            'summary' => $summary,
            'note' => $data['note'] ?? null,
            'term' => Sangathan::term(),
        ]);

        return $this->ok($req->fresh(['subject.profile', 'orgUnit'])->present(), 201);
    }

    private function current(int $userId): array
    {
        return SangathanMember::with(['post', 'team', 'orgUnit'])->where('user_id', $userId)->where('term', Sangathan::term())->get()
            ->map(fn ($r) => ['id' => $r->id, 'label' => $this->label($r)])->values()->all();
    }

    private function label(SangathanMember $r): string
    {
        $what = $r->post ? $r->post->name : (($r->team?->name ?? 'Team').' team '.($r->team_role === 'head' ? 'head' : 'member'));

        return $what.' · '.($r->orgUnit?->parent_id === null ? 'Bharat' : $r->orgUnit?->name);
    }
}
