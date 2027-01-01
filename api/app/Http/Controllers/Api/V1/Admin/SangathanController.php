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
        return Sangathan::levelOf($unit);
    }

    /** Requests from members, for areas this admin looks after. */
    public function requests(Request $request)
    {
        $this->authorizeIn('responsibilities.manage');
        $status = $request->input('status', 'pending');
        abort_unless(in_array($status, ['pending', 'approved', 'rejected'], true), 422);
        $access = app(\App\Services\AccessControl::class);
        $user = $request->user();
        $rows = \App\Models\SangathanRequest::with(['subject.profile.orgUnit', 'requester.profile.orgUnit', 'orgUnit'])->where('status', $status)
            ->latest('id')->limit(300)->get()
            ->filter(fn ($r) => $r->orgUnit ? $access->canIn($user, 'responsibilities.manage', $r->orgUnit) : $access->can($user, 'vibhags.manage'))
            ->take(100);

        // What the reviewer needs beside each request: both people, the asker's record, who holds the post now.
        $askers = $rows->pluck('user_id')->unique()->values();
        $history = \App\Models\SangathanRequest::whereIn('user_id', $askers)->latest('id')->limit(2000)
            ->get(['id', 'user_id', 'kind', 'summary', 'status', 'created_at'])->groupBy('user_id');
        $reviewers = \App\Models\User::with('profile')->whereIn('id', $rows->pluck('reviewed_by')->filter()->unique())->get()->keyBy('id');
        $term = Sangathan::term();

        $out = $rows->map(function ($r) use ($history, $reviewers, $term) {
            $mine = ($history[$r->user_id] ?? collect())->where('id', '!=', $r->id);
            $holders = [];
            if ($r->kind === 'add' && $r->org_unit_id && $r->post_id) {
                $holders = SangathanMember::with('user.profile')->where('org_unit_id', $r->org_unit_id)->where('post_id', $r->post_id)
                    ->where('term', $term)->get()->map(fn ($m) => $this->personCard($m->user))->filter()->values()->all();
            }
            $waited = $r->created_at ? (int) $r->created_at->diffInDays($r->reviewed_at ?? now()) : null;

            return $r->present(true) + [
                'post_id' => $r->post_id, 'team_id' => $r->team_id, 'org_unit_id' => $r->org_unit_id,
                'person_card' => $this->personCard($r->subject),
                'asker_card' => $r->user_id === $r->subject_user_id ? null : $this->personCard($r->requester),
                'asker_history' => [
                    'total' => $mine->count(),
                    'approved' => $mine->where('status', 'approved')->count(),
                    'rejected' => $mine->where('status', 'rejected')->count(),
                    'pending' => $mine->where('status', 'pending')->count(),
                    'recent' => $mine->take(5)->map(fn ($h) => ['id' => $h->id, 'kind' => $h->kind, 'summary' => $h->summary, 'status' => $h->status, 'created_at' => $h->created_at?->toIso8601String()])->values(),
                ],
                'current_holders' => $holders,
                'waited_days' => $waited,
                'reviewed_by' => $r->reviewed_by ? ($reviewers[$r->reviewed_by]?->profile?->full_name ?? 'An admin') : null,
            ];
        })->values();

        $all = \App\Models\SangathanRequest::with('orgUnit')->latest('id')->limit(1000)->get()
            ->filter(fn ($r) => $r->orgUnit ? $access->canIn($user, 'responsibilities.manage', $r->orgUnit) : $access->can($user, 'vibhags.manage'));
        $decided = $all->whereNotNull('reviewed_at');

        return $this->ok($out, 200, ['stats' => [
            'pending' => $all->where('status', 'pending')->count(),
            'approved' => $all->where('status', 'approved')->count(),
            'rejected' => $all->where('status', 'rejected')->count(),
            'by_kind' => ['add' => $all->where('kind', 'add')->count(), 'remove' => $all->where('kind', 'remove')->count(), 'correction' => $all->where('kind', 'correction')->count()],
            'oldest_waiting_days' => ($o = $all->where('status', 'pending')->min('created_at')) ? (int) $o->diffInDays(now()) : null,
            'avg_decision_days' => $decided->count() ? round($decided->avg(fn ($r) => $r->created_at->diffInHours($r->reviewed_at)) / 24, 1) : null,
            'askers' => $all->pluck('user_id')->unique()->count(),
        ]]);
    }

    /** A short profile for the reviewer: who they are, where, since when, and what dayitva they hold. No phone or email. */
    private function personCard(?\App\Models\User $u): ?array
    {
        $p = $u?->profile;
        if (! $p) {
            return null;
        }

        return [
            'user_id' => $u->id,
            'name' => $p->full_name,
            'member_id' => $p->member_id,
            'username' => $p->username,
            'photo_url' => $p->photo_path ? \App\Support\MediaUrl::make('media.photo', ['profile' => $p->id], $p->photo_path, 30) : null,
            'area' => $p->orgUnit?->label(),
            'institution' => $p->institution,
            'status' => $p->membership_status,
            'member_since' => $p->approved_at?->toDateString(),
            'dayitva' => Sangathan::badges($u->id),
        ];
    }

    public static function pendingRequests(\App\Models\User $user): int
    {
        $access = app(\App\Services\AccessControl::class);
        if (! $access->can($user, 'responsibilities.manage')) {
            return 0;
        }

        return \App\Models\SangathanRequest::with('orgUnit')->where('status', 'pending')->limit(300)->get()
            ->filter(fn ($r) => $r->orgUnit ? $access->canIn($user, 'responsibilities.manage', $r->orgUnit) : $access->can($user, 'vibhags.manage'))->count();
    }

    /** Approve: an add or remove is applied straight away; a correction is marked done (the admin edits by hand). */
    public function review(Request $request, \App\Models\SangathanRequest $sangathanRequest)
    {
        $data = $request->validate(['decision' => ['required', Rule::in(['approve', 'reject'])], 'admin_note' => ['nullable', 'string', 'max:500']]);
        $r = $sangathanRequest;
        $r->orgUnit ? $this->authorizeIn('responsibilities.manage', $r->orgUnit) : $this->authorizeIn('vibhags.manage');
        if ($r->status !== 'pending') {
            throw new ApiException('ALREADY_REVIEWED', 'This request was already '.$r->status.'.', 422);
        }
        if ($data['decision'] === 'approve') {
            if ($r->kind === 'add' && $r->subject_user_id && $r->orgUnit && ($r->post_id || $r->team_id)) {
                SangathanMember::firstOrCreate([
                    'user_id' => $r->subject_user_id, 'org_unit_id' => $r->org_unit_id,
                    'post_id' => $r->post_id, 'team_id' => $r->team_id, 'term' => Sangathan::term(),
                ], ['team_role' => $r->team_id ? ($r->team_role ?? 'member') : null, 'added_by' => $request->user()->id]);
            } elseif ($r->kind === 'remove' && $r->sangathan_member_id) {
                SangathanMember::where('id', $r->sangathan_member_id)->delete();
            }
        }
        $r->update([
            'status' => $data['decision'] === 'approve' ? 'approved' : 'rejected',
            'admin_note' => $data['admin_note'] ?? null,
            'reviewed_by' => $request->user()->id,
            'reviewed_at' => now(),
        ]);
        $what = $r->summary ?: 'your Sangathan request';
        \App\Models\AppNotification::sendMany([$r->user_id], 'sangathan_request',
            $r->status === 'approved' ? 'Dayitva request approved' : 'Dayitva request not approved',
            \Illuminate\Support\Str::limit($what.($r->admin_note ? ' – '.$r->admin_note : ''), 140), ['request_id' => $r->id]);

        return $this->ok($r->fresh(['subject.profile', 'requester.profile', 'orgUnit'])->present(true));
    }
}
