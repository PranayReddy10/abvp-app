<?php

namespace App\Http\Controllers\Api\V1\Admin;

use App\Http\Controllers\Controller;
use App\Models\AppNotification;
use App\Models\Broadcast;
use App\Models\DeviceToken;
use App\Models\EventRegistration;
use App\Models\EventStaff;
use App\Models\EventTeam;
use App\Models\EventTeamMember;
use App\Models\MemberProfile;
use App\Models\OrgUnit;
use App\Models\RoleAssignment;
use App\Models\User;
use App\Services\AccessControl;
use App\Services\ConferenceTeams;
use App\Services\Push;
use App\Support\ApiException;
use Illuminate\Http\Request;
use Illuminate\Support\Collection;

/**
 * Send notification: a message from the admin panel to a group of people in the admin's area.
 * It lands in the app's notification list and, when push is set up, on their phone.
 * Admins reach only their own area; national (and super) admins can reach everyone.
 */
class BroadcastController extends Controller
{
    public const GROUPS = [
        'everyone' => 'Everyone',
        'verified' => 'Verified members (blue tick)',
        'delegates' => 'Delegates of the conference',
        'volunteers' => 'Conference volunteers and team',
        'admins' => 'Admins and office bearers',
    ];

    public function __construct(private AccessControl $access) {}

    /** What this admin can choose, and what was sent before. */
    public function index(Request $request)
    {
        $this->authorizeIn('notifications.send');
        $scopes = $this->scopes($request->user());
        $national = $scopes->isEmpty();

        $history = Broadcast::with('sender.profile', 'orgUnit')->latest('id')
            ->when(! $national, fn ($q) => $q->whereIn('org_unit_id', OrgUnit::where(fn ($w) => $scopes->each(fn ($u) => $w->orWhere('path', 'like', $u->path.'%')))->select('id')))
            ->limit(50)->get();

        return $this->ok([
            'groups' => collect(self::GROUPS)->map(fn ($label, $key) => ['key' => $key, 'label' => $label])->values(),
            'areas' => $national
                ? [['id' => null, 'name' => 'All of Bharat']]
                : $scopes->map(fn ($u) => ['id' => $u->id, 'name' => $u->label() ?: $u->name])->values(),
            'national' => $national,
            'push_on' => Push::enabled(),
            'history' => $history->map(fn (Broadcast $b) => [
                'id' => $b->id, 'title' => $b->title, 'body' => $b->body,
                'group' => self::GROUPS[$b->group] ?? $b->group,
                'area' => $b->orgUnit ? ($b->orgUnit->label() ?: $b->orgUnit->name) : 'All of Bharat',
                'recipients' => $b->recipients, 'pushed' => $b->pushed, 'push_failed' => $b->push_failed,
                'sent_by' => $b->sender ? ($b->sender->profile?->full_name ?: $b->sender->name) : null,
                'at' => $b->created_at->toIso8601String(),
            ]),
        ]);
    }

    /** How many people a choice reaches, and how many of them have the app with notifications on. */
    public function preview(Request $request)
    {
        [$group, $unit] = $this->audience($request);
        $ids = $this->recipients($group, $unit);

        return $this->ok(['people' => $ids->count(), 'with_app' => DeviceToken::whereIn('user_id', $ids)->distinct()->count('user_id')]);
    }

    public function store(Request $request)
    {
        $data = $request->validate([
            'title' => ['required', 'string', 'min:3', 'max:120'],
            'body' => ['required', 'string', 'min:3', 'max:1000'],
        ]);
        [$group, $unit] = $this->audience($request);
        $ids = $this->recipients($group, $unit);
        if ($ids->isEmpty()) {
            throw new ApiException('NO_RECIPIENTS', 'No one matches this choice.', 422);
        }

        $b = Broadcast::create([
            'title' => trim($data['title']), 'body' => trim($data['body']), 'group' => $group,
            'org_unit_id' => $unit?->id, 'recipients' => $ids->count(), 'sent_by' => $request->user()->id,
        ]);
        AppNotification::sendMany($ids, 'broadcast', $b->title, $b->body, ['broadcast_id' => $b->id], push: false);

        // Phones are sent to after the answer, so the admin is not kept waiting.
        if (Push::enabled() && ! app()->runningUnitTests()) {
            app()->terminating(function () use ($b, $ids) {
                @set_time_limit(0);
                ignore_user_abort(true);
                $r = Push::send($ids->all(), $b->title, $b->body, ['type' => 'broadcast', 'broadcast_id' => (string) $b->id]);
                $b->update(['pushed' => $r['sent'], 'push_failed' => $r['failed']]);
            });
        }

        return $this->ok(['id' => $b->id, 'recipients' => $b->recipients], 201);
    }

    /** @return array{0: string, 1: ?OrgUnit} */
    protected function audience(Request $request): array
    {
        $this->authorizeIn('notifications.send');
        $data = $request->validate([
            'group' => ['required', 'in:'.implode(',', array_keys(self::GROUPS))],
            'org_unit_id' => ['nullable', 'integer', 'exists:org_units,id'],
        ]);
        $scopes = $this->scopes($request->user());
        $unit = ! empty($data['org_unit_id']) ? OrgUnit::find($data['org_unit_id']) : null;

        if ($scopes->isNotEmpty()) {
            // Area admins always send inside their area (their own area when none is chosen).
            $unit ??= $scopes->first();
            if (! $scopes->contains(fn ($s) => $s->contains($unit))) {
                throw new ApiException('FORBIDDEN_SCOPE', 'You can send only to people in your area.', 403);
            }
        }
        if ($unit && ! $unit->parent_id && $unit->type === 'national') {
            $unit = null; // the whole country
        }

        return [$data['group'], $unit];
    }

    /** Areas this admin may send to; empty means the whole country. */
    protected function scopes(User $admin): Collection
    {
        $units = $this->access->grants($admin, 'notifications.send')->map->orgUnit->filter()->values();

        return $units->contains(fn ($u) => $u->type === 'national' || $u->parent_id === null) ? collect() : $units->unique('id')->values();
    }

    /** Active accounts in the group and area. */
    protected function recipients(string $group, ?OrgUnit $unit): Collection
    {
        $inArea = fn ($q) => $unit
            ? $q->whereIn('id', MemberProfile::whereIn('org_unit_id', OrgUnit::within($unit)->select('id'))->select('user_id'))
            : $q;
        $event = in_array($group, ['delegates', 'volunteers'], true) ? ConferenceTeams::current() : null;
        if (in_array($group, ['delegates', 'volunteers'], true) && ! $event) {
            return collect();
        }

        $q = User::query()->where('status', 'active');
        $inArea($q);
        match ($group) {
            'everyone' => null,
            'verified' => $q->whereIn('id', MemberProfile::whereNotNull('verified_at')->select('user_id')),
            'delegates' => $q->whereIn('id', EventRegistration::where('event_id', $event->id)->where('status', EventRegistration::REGISTERED)->whereNotNull('user_id')->select('user_id')),
            'volunteers' => $q->where(fn ($w) => $w
                ->whereIn('id', EventTeamMember::whereIn('team_id', EventTeam::where('event_id', $event->id)->select('id'))->whereNotNull('user_id')->select('user_id'))
                ->orWhereIn('id', EventStaff::where('event_id', $event->id)->select('user_id'))),
            'admins' => $q->whereIn('id', RoleAssignment::query()->active()->select('user_id')),
        };

        return $q->pluck('id');
    }
}
