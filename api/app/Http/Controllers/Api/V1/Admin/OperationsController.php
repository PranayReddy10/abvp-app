<?php

namespace App\Http\Controllers\Api\V1\Admin;

use App\Http\Controllers\Api\V1\OperationsController as MemberOps;
use App\Http\Controllers\Controller;
use App\Models\AppNotification;
use App\Models\Event;
use App\Models\EventAnnouncement;
use App\Models\EventDuty;
use App\Models\EventStaff;
use App\Models\EventTeam;
use App\Models\EventTeamMember;
use App\Models\HelpRequest;
use App\Models\MemberProfile;
use App\Services\DutyPresenter;
use App\Services\EventService;
use App\Support\ApiException;
use Illuminate\Http\Request;
use Illuminate\Support\Carbon;
use Illuminate\Support\Facades\DB;
use Illuminate\Validation\Rule;

/** Event-day operations for coordinators: teams, duties, help desk, announcements. */
class OperationsController extends Controller
{
    public function __construct(private EventService $events) {}

    // ---- Teams ---------------------------------------------------------------

    /**
     * Duties follow the conference structure: each ghat with its heads, its departments with their
     * Pramukh and members, and how the tasks given to each are going. Plain teams (small events) too.
     */
    public function teams(Request $request, Event $event)
    {
        $this->guard($request, $event);
        $teams = EventTeam::where('event_id', $event->id)->with(['lead.profile', 'members.user.profile'])->withCount([
            'duties as duties_count' => fn ($q) => $q->where('status', '!=', 'cancelled'),
            'duties as done_count' => fn ($q) => $q->where('status', 'done'),
            'duties as problem_count' => fn ($q) => $q->whereIn('status', ['blocked', 'declined']),
        ])->orderBy('sort')->orderBy('name')->get();

        $person = fn (EventTeamMember $m) => [
            'id' => $m->id, 'user_id' => $m->user_id, 'name' => $m->user?->profile?->full_name ?: $m->name,
            'member_id' => $m->user?->profile?->member_id, 'mobile' => $m->mobile ?: $m->user?->mobile,
            'role' => $m->role, 'role_label' => EventTeamMember::ROLES[$m->role] ?? $m->role, 'signed_in' => $m->user_id !== null,
        ];
        $node = fn (EventTeam $t, array $headRoles) => [
            'id' => $t->id, 'name' => $t->name, 'kind' => $t->kind, 'color' => $t->color,
            'description' => $t->description,
            'heads' => $t->members->whereIn('role', $headRoles)->values()->map($person),
            'members' => $t->members->sortBy(fn ($m) => [array_search($m->role, array_keys(EventTeamMember::ROLES)), $m->sort])->values()->map($person),
            'lead' => $t->lead ? ['name' => $t->lead->profile?->full_name, 'member_id' => $t->lead->profile?->member_id] : null,
            'duties' => $t->duties_count, 'done' => $t->done_count, 'problems' => $t->problem_count,
        ];

        $children = $teams->whereNotNull('parent_id')->groupBy('parent_id');

        return $this->ok($teams->whereNull('parent_id')->values()->map(function (EventTeam $t) use ($node, $children) {
            $deps = ($children[$t->id] ?? collect())->values()->map(fn ($d) => $node($d, ['pramukh', 'saha_pramukh']));
            $row = $node($t, EventTeam::HEAD_ROLES);
            $row['departments'] = $deps;
            // Totals for the ghat include its departments.
            foreach (['duties', 'done', 'problems'] as $k) {
                $row[$k] += $deps->sum($k);
            }

            return $row;
        }));
    }

    public function storeTeam(Request $request, Event $event)
    {
        $data = $request->validate([
            'name' => ['required', 'string', 'max:80', Rule::unique('event_teams')->where('event_id', $event->id)],
            'description' => ['nullable', 'string', 'max:500'],
            'lead_member_id' => ['nullable', 'string', 'exists:member_profiles,member_id'],
        ]);
        $this->guard($request, $event);

        $lead = isset($data['lead_member_id']) ? MemberProfile::where('member_id', $data['lead_member_id'])->value('user_id') : null;
        $team = EventTeam::create(['event_id' => $event->id, 'name' => $data['name'], 'description' => $data['description'] ?? null, 'lead_user_id' => $lead]);
        if ($lead) {
            // Team leads can see their team and update duties from the app.
            EventStaff::firstOrCreate(['event_id' => $event->id, 'user_id' => $lead], ['role' => 'scanner']);
            AppNotification::sendMany([$lead], 'team_lead', "You lead {$team->name}", $event->title, ['event_id' => $event->id]);
        }

        return $this->ok(['id' => $team->id], 201);
    }

    public function deleteTeam(Request $request, Event $event, EventTeam $team)
    {
        $this->guard($request, $event);
        abort_unless($team->event_id === $event->id, 404);
        $team->delete();

        return $this->ok(['deleted' => true]);
    }

    // ---- Duties --------------------------------------------------------------

    public function duties(Request $request, Event $event)
    {
        $this->guard($request, $event);
        $request->validate(['team_id' => ['nullable', 'integer'], 'status' => ['nullable', 'string']]);

        $duties = EventDuty::where('event_id', $event->id)
            ->when($request->input('team_id'), fn ($q, $t) => $q->where('team_id', $t))
            ->when($request->input('status'), fn ($q, $s) => $s === 'problems' ? $q->whereIn('status', ['blocked', 'declined']) : $q->where('status', $s))
            ->with('team.lead.profile', 'assignee.profile', 'reportingTo.profile')
            ->orderBy('starts_at')->orderBy('team_id')->get();

        $counts = EventDuty::where('event_id', $event->id)->selectRaw('status, count(*) n')->groupBy('status')->pluck('n', 'status');

        return $this->ok($duties->map(fn ($d) => DutyPresenter::present($d) + ['assignee_phone' => $d->assignee?->mobile]), meta: ['counts' => $counts]);
    }

    /**
     * Give one duty to one or many people. Clashes with their other duties are
     * reported first; send again with force=true to assign anyway.
     */
    public function assign(Request $request, Event $event)
    {
        $data = $this->validateDuty($request);
        $data += $request->validate([
            'member_ids' => ['required_without:team_member_ids', 'array', 'max:200'],
            'member_ids.*' => ['string', 'exists:member_profiles,member_id'],
            'team_member_ids' => ['required_without:member_ids', 'array', 'max:200'],
            'team_member_ids.*' => ['integer'],
            'force' => ['sometimes', 'boolean'],
        ]);
        $this->guard($request, $event);

        $eventTeamIds = EventTeam::where('event_id', $event->id)->pluck('id');
        $fromTeam = EventTeamMember::whereIn('id', $data['team_member_ids'] ?? [])->whereIn('team_id', $eventTeamIds)->get();
        $notSignedIn = $fromTeam->whereNull('user_id');
        if ($notSignedIn->isNotEmpty()) {
            throw new ApiException('NOT_SIGNED_UP', 'Not signed in to the app yet, so tasks cannot reach them: '.$notSignedIn->pluck('name')->implode(', ').'.', 422);
        }
        $people = MemberProfile::where(fn ($q) => $q->whereIn('member_id', $data['member_ids'] ?? [])->orWhereIn('user_id', $fromTeam->pluck('user_id')))->with('user')->get();
        if ($people->isEmpty()) {
            throw new ApiException('NO_PEOPLE', 'Choose who gets this task.', 422);
        }
        // Registered people, event staff and everyone in the conference team.
        $allowed = $this->events->participantIds($event)->merge(EventTeamMember::whereIn('team_id', $eventTeamIds)->whereNotNull('user_id')->pluck('user_id'));
        $outsiders = $people->reject(fn ($p) => $allowed->contains($p->user_id));
        if ($outsiders->isNotEmpty()) {
            throw new ApiException('NOT_PARTICIPANT', 'Not registered for this event or on its team: '.$outsiders->pluck('full_name')->implode(', ').'.', 422);
        }

        $clashes = $this->clashes($people->pluck('user_id'), $data['starts_at'], $data['ends_at']);
        if ($clashes->isNotEmpty() && ! $request->boolean('force')) {
            return response()->json([
                'success' => false,
                'error' => ['code' => 'DUTY_CLASH', 'message' => 'Some people already have a duty at that time. Assign anyway, or choose others.'],
                'clashes' => $clashes,
                'meta' => ['request_id' => $request->attributes->get('request_id')],
            ], 409);
        }

        $team = isset($data['team_id']) ? EventTeam::where('event_id', $event->id)->findOrFail($data['team_id']) : null;
        $created = DB::transaction(fn () => $people->map(fn ($p) => EventDuty::create(collect($data)->except(['member_ids', 'team_member_ids', 'force', 'reporting_member_id'])->all() + [
            'event_id' => $event->id,
            'assignee_id' => $p->user_id,
            'reporting_user_id' => $this->reportingId($data) ?? $this->headOf($team),
            'assigned_by' => $request->user()->id,
            'status' => 'assigned',
        ])));

        $when = $data['starts_at']->copy()->timezone('Asia/Kolkata')->format('D j M, g:i A');
        AppNotification::sendMany($people->pluck('user_id'), 'duty_assigned', "New duty: {$data['title']}", "$when · ".($data['location'] ?? $event->venue).' · please accept', ['event_id' => $event->id]);

        return $this->ok(['created' => $created->count(), 'clashes_ignored' => $clashes->count()], 201);
    }

    /** Edit or reassign. Reassigning tells both people. */
    public function updateDuty(Request $request, Event $event, EventDuty $duty)
    {
        abort_unless($duty->event_id === $event->id, 404);
        $this->guard($request, $event);
        $data = $this->validateDuty($request, partial: true);
        $data += $request->validate(['member_id' => ['sometimes', 'string', 'exists:member_profiles,member_id']]);

        if (isset($data['member_id'])) {
            $newId = MemberProfile::where('member_id', $data['member_id'])->value('user_id');
            if (! $this->events->participantIds($event)->contains($newId)) {
                throw new ApiException('NOT_PARTICIPANT', 'That person is not registered for this event or on its team.', 422);
            }
            if ($newId !== $duty->assignee_id) {
                AppNotification::sendMany([$duty->assignee_id], 'duty_removed', "Duty moved to someone else: {$duty->title}", null, ['event_id' => $event->id]);
                AppNotification::sendMany([$newId], 'duty_assigned', "New duty: {$duty->title}", 'Please accept in the app.', ['event_id' => $event->id]);
                $data['assignee_id'] = $newId;
                $data['status'] = 'assigned';
                $data['status_note'] = null;
                $data['responded_at'] = null;
            }
        }
        if (array_key_exists('reporting_member_id', $data)) {
            $data['reporting_user_id'] = $this->reportingId($data);
        }

        $duty->update(collect($data)->except(['member_id', 'reporting_member_id'])->all());

        return $this->ok(DutyPresenter::present($duty->fresh(['team.lead.profile', 'assignee.profile', 'reportingTo.profile'])));
    }

    public function cancelDuty(Request $request, Event $event, EventDuty $duty)
    {
        abort_unless($duty->event_id === $event->id, 404);
        $this->guard($request, $event);
        $duty->update(['status' => 'cancelled']);
        AppNotification::sendMany([$duty->assignee_id], 'duty_removed', "Duty cancelled: {$duty->title}", null, ['event_id' => $event->id]);

        return $this->ok(['cancelled' => true]);
    }

    // ---- Help desk -----------------------------------------------------------

    public function help(Request $request, Event $event)
    {
        $this->guard($request, $event);
        $rows = HelpRequest::where('event_id', $event->id)
            ->when($request->input('status'), fn ($q, $s) => $q->where('status', $s))
            ->with('replies.user.profile', 'raiser.profile', 'event')
            ->orderByRaw("CASE status WHEN 'open' THEN 0 WHEN 'in_progress' THEN 1 ELSE 2 END")
            ->orderByRaw("CASE category WHEN 'medical' THEN 0 ELSE 1 END")
            ->latest('id')->limit(200)->get();

        return $this->ok($rows->map(fn ($h) => MemberOps::presentHelp($h) + [
            'raiser_mobile' => $h->raiser?->mobile ?? $h->guest_mobile,
            'raiser_email' => $h->raiser?->email ?? $h->guest_email,
            'waiting_minutes' => $h->status === 'resolved' ? null : (int) $h->created_at->diffInMinutes(now()),
        ]));
    }

    public function updateHelp(Request $request, Event $event, HelpRequest $help)
    {
        abort_unless($help->event_id === $event->id, 404);
        $data = $request->validate(['status' => ['required', 'in:open,in_progress,resolved']]);
        $this->guard($request, $event);

        $help->update(['status' => $data['status'], 'handled_by' => $help->handled_by ?? $request->user()->id, 'resolved_at' => $data['status'] === 'resolved' ? now() : null]);
        if ($data['status'] === 'resolved') {
            if ($help->raised_by) AppNotification::sendMany([$help->raised_by], 'help_resolved', 'Ticket '.MemberOps::ticketNo($help).' is closed', 'Open it in the app to reopen it if you still need help.', ['event_id' => $event->id, 'help_id' => $help->id]);
        }

        return $this->ok(['status' => $help->status]);
    }

    // ---- Announcements -------------------------------------------------------

    public function announcements(Request $request, Event $event)
    {
        $this->guard($request, $event);

        return $this->ok(EventAnnouncement::where('event_id', $event->id)->with('sender.profile')->latest('id')->get()->map(fn ($a) => [
            'id' => $a->id, 'title' => $a->title, 'body' => $a->body, 'audience' => $a->audience, 'recipients' => $a->recipients,
            'sent_by' => $a->sender?->profile?->full_name, 'at' => $a->created_at->toIso8601String(),
        ]));
    }

    public function announce(Request $request, Event $event)
    {
        $data = $request->validate([
            'title' => ['required', 'string', 'max:160'],
            'body' => ['required', 'string', 'max:2000'],
            'audience' => ['required', 'in:everyone,team_only'],
        ]);
        $this->guard($request, $event);

        $team = EventDuty::where('event_id', $event->id)->where('status', '!=', 'cancelled')->pluck('assignee_id')
            ->merge(EventStaff::where('event_id', $event->id)->pluck('user_id'));
        $ids = ($data['audience'] === 'everyone' ? $this->events->participantIds($event)->merge($team) : $team)->unique()->values();

        $a = EventAnnouncement::create($data + ['event_id' => $event->id, 'sent_by' => $request->user()->id, 'recipients' => $ids->count()]);
        AppNotification::sendMany($ids, 'event_announcement', $data['title'], $data['body'], ['event_id' => $event->id]);

        return $this->ok(['id' => $a->id, 'recipients' => $ids->count()], 201);
    }

    // ---- Helpers -------------------------------------------------------------

    private function validateDuty(Request $request, bool $partial = false): array
    {
        $req = $partial ? 'sometimes' : 'required';
        $data = $request->validate([
            'title' => [$req, 'string', 'max:160'],
            'instructions' => ['nullable', 'string', 'max:2000'],
            'location' => ['nullable', 'string', 'max:160'],
            'starts_at' => [$req, 'date'],
            'ends_at' => [$req, 'date', 'after:starts_at'],
            'team_id' => ['nullable', 'integer', 'exists:event_teams,id'],
            'reporting_member_id' => ['nullable', 'string', 'exists:member_profiles,member_id'],
        ]);
        foreach (['starts_at', 'ends_at'] as $k) {
            if (! empty($data[$k])) {
                $data[$k] = Carbon::parse($data[$k])->utc();
            }
        }

        return $data;
    }

    /** Who a task in this team reports to: its lead, else its Pramukh, else the head of its ghat. */
    private function headOf(?EventTeam $team): ?int
    {
        if (! $team) {
            return null;
        }
        $roles = $team->parent_id ? ['pramukh', 'saha_pramukh'] : EventTeam::HEAD_ROLES;

        return $team->lead_user_id
            ?? EventTeamMember::where('team_id', $team->id)->whereIn('role', $roles)->whereNotNull('user_id')->orderByRaw("role = 'pramukh' desc, role = 'ghat_pramukh' desc")->value('user_id')
            ?? ($team->parent_id ? $this->headOf($team->parent) : null);
    }

    private function reportingId(array $data): ?int
    {
        return empty($data['reporting_member_id']) ? null : MemberProfile::where('member_id', $data['reporting_member_id'])->value('user_id');
    }

    /** Open duties (any event) that overlap the given time for these people. */
    private function clashes($userIds, Carbon $start, Carbon $end)
    {
        return EventDuty::whereIn('assignee_id', $userIds)->whereIn('status', EventDuty::OPEN)
            ->where('starts_at', '<', $end)->where('ends_at', '>', $start)
            ->with('assignee.profile', 'event')->get()
            ->map(fn ($d) => [
                'name' => $d->assignee?->profile?->full_name,
                'member_id' => $d->assignee?->profile?->member_id,
                'duty' => $d->title,
                'event' => $d->event->title,
                'starts_at' => $d->starts_at->toIso8601String(),
                'ends_at' => $d->ends_at->toIso8601String(),
            ])->values();
    }

    private function guard(Request $request, Event $event): void
    {
        if (! $this->events->canCoordinate($request->user(), $event)) {
            throw new ApiException('FORBIDDEN_SCOPE', 'Only coordinators of this event can do this.', 403);
        }
    }
}
