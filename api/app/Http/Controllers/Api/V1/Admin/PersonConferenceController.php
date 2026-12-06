<?php

namespace App\Http\Controllers\Api\V1\Admin;

use App\Http\Controllers\Controller;
use App\Models\AppNotification;
use App\Models\Event;
use App\Models\EventRegistration as Reg;
use App\Models\EventRoom;
use App\Models\EventStay;
use App\Models\EventTeam;
use App\Models\EventTeamMember;
use App\Models\EventTravel;
use App\Models\EventVehicle;
use App\Models\MemberProfile;
use App\Models\RoomAllocation;
use App\Models\User;
use App\Services\AccessControl;
use App\Services\ConferenceTeams;
use App\Services\EventService;
use App\Services\LogisticsService;
use App\Support\ApiException;
use App\Support\Mobile;
use Illuminate\Http\Request;

/**
 * One person's conference, on their admin profile page: are they a delegate (take them off the
 * list or put them back), where they stay, how they arrive, which vehicle and which transport
 * volunteer picks them up, the teams they work in, and the delegates they pick up themselves.
 *
 * Allowed for admins of the person's area (accounts.manage) and for the conference's coordinators.
 */
class PersonConferenceController extends Controller
{
    public function __construct(private AccessControl $access, private EventService $events, private LogisticsService $logistics) {}

    public function show(Request $request, User $user)
    {
        $event = $this->event();
        $this->guard($request, $user, $event);

        return $this->ok($this->present($event, $user));
    }

    /** Take the person off the delegate list, or put them back. They are told either way. */
    public function registration(Request $request, User $user)
    {
        $data = $request->validate(['action' => ['required', 'in:remove,restore'], 'reason' => ['nullable', 'required_if:action,remove', 'string', 'max:300']]);
        $event = $this->event();
        $this->guard($request, $user, $event);
        $reg = Reg::where('event_id', $event->id)->where('user_id', $user->id)->latest('id')->first()
            ?? throw new ApiException('NOT_REGISTERED', 'This person has not filled the delegate form.', 404);

        if ($data['action'] === 'remove') {
            if (in_array($reg->status, [Reg::CANCELLED, Reg::REJECTED], true)) {
                throw new ApiException('ALREADY_REMOVED', 'This person is already off the list.');
            }
            $reg->update(['status' => Reg::CANCELLED, 'decision_note' => $data['reason']]);
            // No bed or seat is kept for someone who is not coming.
            RoomAllocation::where('event_id', $event->id)->where('user_id', $user->id)->whereNull('checked_in_at')->delete();
            EventTravel::where('event_id', $event->id)->where('user_id', $user->id)->update(['vehicle_id' => null, 'pickup_by_user_id' => null, 'pickup_status' => 'none']);
            $this->events->promoteWaitlist($event);
            AppNotification::sendMany([$user->id], 'event_registration_decided', "Removed from: {$event->title}", $data['reason'], ['event_id' => $event->id]);
        } else {
            if ($reg->status === Reg::REGISTERED) {
                throw new ApiException('ALREADY_ON_LIST', 'This person is already on the list.');
            }
            $reg->update(['status' => Reg::REGISTERED, 'decision_note' => null]);
            AppNotification::sendMany([$user->id], 'event_registration_decided', "Confirmed: {$event->title}", 'The organisers put you back on the delegate list.', ['event_id' => $event->id]);
        }

        return $this->ok($this->present($event, $user->fresh()));
    }

    /** Give a bed (room_id), or take it away (room_id null). */
    public function stay(Request $request, User $user)
    {
        $data = $request->validate(['room_id' => ['nullable', 'integer']]);
        $event = $this->event();
        $this->guard($request, $user, $event);

        if (empty($data['room_id'])) {
            RoomAllocation::where('event_id', $event->id)->where('user_id', $user->id)->delete();
        } else {
            $room = EventRoom::with('stay')->findOrFail($data['room_id']);
            $this->logistics->allocate($event, $user, $room);
            AppNotification::sendMany([$user->id], 'stay_allocated', "Your stay: {$room->stay->name}, room {$room->name}", $event->title, ['event_id' => $event->id]);
        }

        return $this->ok($this->present($event, $user));
    }

    /** Pickup: needed or not, which vehicle, which volunteer comes, and how. */
    public function pickup(Request $request, User $user)
    {
        $data = $request->validate([
            'needs_pickup' => ['required', 'boolean'],
            'vehicle_id' => ['nullable', 'integer'],
            'pickup_by' => ['nullable', 'string', 'max:30'], // member ID or mobile
            'pickup_note' => ['nullable', 'string', 'max:200'],
        ]);
        $event = $this->event();
        $this->guard($request, $user, $event);
        $travel = EventTravel::where('event_id', $event->id)->where('user_id', $user->id)->first()
            ?? throw new ApiException('NO_TRAVEL', 'Fill their delegate form first (arrival time and place).', 422);

        $by = null;
        if (! empty($data['pickup_by'])) {
            $by = $this->findPerson($data['pickup_by']);
            if ($by->id === $user->id) {
                throw new ApiException('PICKUP_SELF', 'Choose someone else to pick them up.', 422);
            }
        }
        if (! $data['needs_pickup']) {
            $travel->update(['needs_pickup' => false, 'vehicle_id' => null, 'pickup_by_user_id' => null, 'pickup_note' => null, 'pickup_status' => 'none']);

            return $this->ok($this->present($event, $user));
        }

        $before = [$travel->vehicle_id, $travel->pickup_by_user_id, $travel->pickup_note];
        if (! empty($data['vehicle_id'])) {
            $this->logistics->assignVehicle($event, EventVehicle::findOrFail($data['vehicle_id']), [$travel->id]);
        } else {
            $travel->vehicle_id = null;
        }
        $travel->refresh();
        $travel->fill([
            'needs_pickup' => true,
            'pickup_by_user_id' => $by?->id,
            'pickup_note' => trim((string) ($data['pickup_note'] ?? '')) ?: null,
        ]);
        if ($travel->pickup_status !== 'picked_up') {
            $travel->pickup_status = $travel->vehicle_id || $by ? 'assigned' : 'none';
        }
        $travel->save();

        $travel->load('vehicle', 'pickupBy.profile');
        if ($before !== [$travel->vehicle_id, $travel->pickup_by_user_id, $travel->pickup_note] && ($travel->vehicle_id || $by)) {
            $who = $by ? (($by->profile?->full_name ?: $by->name).' ('.$by->mobile.')') : null;
            $body = collect([$travel->vehicle?->name, $who ? "Coming: $who" : null, $travel->pickup_note])->filter()->implode(' · ');
            AppNotification::sendMany([$user->id], 'pickup_assigned', 'Your pickup is arranged', $body, ['event_id' => $event->id]);
            if ($by) {
                $when = $travel->arriving_at?->timezone('Asia/Kolkata')->format('D j M, g:i A');
                AppNotification::sendMany([$by->id], 'pickup_assigned', 'Pick up: '.($user->profile?->full_name ?: $user->name),
                    collect([$when, $travel->arrival_point, $user->mobile, $travel->pickup_note])->filter()->implode(' · '), ['event_id' => $event->id]);
            }
        }

        return $this->ok($this->present($event, $user));
    }

    private function present(Event $event, User $user): array
    {
        $reg = Reg::where('event_id', $event->id)->where('user_id', $user->id)->latest('id')->first();
        $reg = $reg?->hasForm() ? $reg : null; // not on the list until the delegate form is sent
        $travel = EventTravel::where('event_id', $event->id)->where('user_id', $user->id)->with('vehicle', 'pickupBy.profile')->first();
        $alloc = RoomAllocation::where('event_id', $event->id)->where('user_id', $user->id)->with('room.stay')->first();
        $gender = $user->profile?->gender;
        $person = fn (?User $u) => $u ? ['user_id' => $u->id, 'name' => $u->profile?->full_name ?: $u->name, 'member_id' => $u->profile?->member_id, 'mobile' => $u->mobile] : null;

        $stays = EventStay::where('event_id', $event->id)->with(['rooms' => fn ($q) => $q->withCount(['allocations as used' => fn ($a) => $a->whereNull('checked_out_at')])])->get();
        $vehicles = EventVehicle::where('event_id', $event->id)->withCount('passengers')->orderBy('departs_at')->get();

        // Transport volunteers: teams that handle arrivals, or are named for transport.
        $teams = EventTeam::where('event_id', $event->id)->get();
        $transport = $teams->filter(fn ($t) => in_array('arrivals', (array) $t->access, true) || preg_match('/transport|vahan|vāhan|arrival|pickup|travel|वाहन|परिवहन/iu', $t->name.' '.$t->name_local));
        $drivers = EventTeamMember::whereIn('team_id', $transport->pluck('id'))->whereNotNull('user_id')->with('user.profile')->get()
            ->unique('user_id')->filter(fn ($m) => $m->user && $m->user_id !== $user->id)->values();

        $myTeams = EventTeamMember::where('user_id', $user->id)->whereIn('team_id', $teams->pluck('id'))->get();
        $duties = EventTravel::where('event_id', $event->id)->where('pickup_by_user_id', $user->id)->with('user.profile')->orderBy('arriving_at')->get();

        return [
            'event' => ['id' => $event->id, 'title' => $event->title],
            'registration' => $reg ? [
                'id' => $reg->id, 'kind' => $reg->kind, 'status' => $reg->status, 'note' => $reg->decision_note,
                'checked_in_at' => $reg->checked_in_at?->toIso8601String(),
                'on_list' => $reg->status === Reg::REGISTERED,
            ] : null,
            'travel' => $travel ? [
                'mode' => $travel->mode, 'reference' => $travel->reference,
                'arriving_at' => $travel->arriving_at?->toIso8601String(), 'arrival_point' => $travel->arrival_point,
                'departing_at' => $travel->departing_at?->toIso8601String(),
                'needs_pickup' => (bool) $travel->needs_pickup, 'needs_stay' => (bool) $travel->needs_stay,
                'vehicle_id' => $travel->vehicle_id, 'vehicle' => $travel->vehicle ? [
                    'name' => $travel->vehicle->name, 'pickup_point' => $travel->vehicle->pickup_point,
                    'departs_at' => $travel->vehicle->departs_at?->toIso8601String(),
                    'driver_name' => $travel->vehicle->driver_name, 'driver_phone' => $travel->vehicle->driver_phone,
                    'vehicle_number' => $travel->vehicle->vehicle_number,
                ] : null,
                'pickup_by' => $person($travel->pickupBy),
                'pickup_note' => $travel->pickup_note,
                'pickup_status' => $travel->pickup_status,
                'picked_up_at' => $travel->picked_up_at?->toIso8601String(),
                'notes' => $travel->notes,
            ] : null,
            'stay' => $alloc ? [
                'room_id' => $alloc->room_id, 'place' => $alloc->room->stay->name, 'room' => $alloc->room->name,
                'address' => $alloc->room->stay->address, 'map_url' => $alloc->room->stay->map_url,
                'checked_in' => $alloc->checked_in_at !== null, 'checked_out' => $alloc->checked_out_at !== null,
            ] : null,
            'options' => [
                'stays' => $stays->map(fn ($s) => [
                    'id' => $s->id, 'name' => $s->name, 'for_gender' => $s->for_gender,
                    'fits' => $s->for_gender === 'any' || $s->for_gender === $gender,
                    'rooms' => $s->rooms->map(fn ($r) => ['id' => $r->id, 'name' => $r->name, 'capacity' => $r->capacity, 'free' => max(0, $r->capacity - $r->used)])->values(),
                ])->values(),
                'vehicles' => $vehicles->map(fn ($v) => [
                    'id' => $v->id, 'name' => $v->name, 'pickup_point' => $v->pickup_point, 'departs_at' => $v->departs_at?->toIso8601String(),
                    'seats_left' => max(0, $v->capacity - $v->passengers_count),
                ])->values(),
                'drivers' => $drivers->map(fn ($m) => $person($m->user) + ['team' => $transport->firstWhere('id', $m->team_id)?->name])->values(),
            ],
            'teams' => $myTeams->map(fn ($m) => ['id' => $m->team_id, 'name' => $teams->firstWhere('id', $m->team_id)?->name, 'role' => $m->role])->values(),
            'pickup_duties' => $duties->map(fn ($t) => $person($t->user) + [
                'arriving_at' => $t->arriving_at?->toIso8601String(), 'arrival_point' => $t->arrival_point, 'picked_up' => $t->pickup_status === 'picked_up',
            ])->values(),
        ];
    }

    private function event(): Event
    {
        return ConferenceTeams::current() ?? throw new ApiException('NO_CONFERENCE', 'No published conference.', 404);
    }

    private function findPerson(string $key): User
    {
        $key = trim($key);
        if (preg_match('/^[A-Za-z]/', $key)) {
            return MemberProfile::where('member_id', strtoupper($key))->first()?->user
                ?? throw new ApiException('PERSON_NOT_FOUND', "No member with ID $key.", 422);
        }
        $mobile = Mobile::normalize($key) ?? throw new ApiException('PERSON_NOT_FOUND', 'Give a Member ID or a 10-digit mobile number.', 422);

        return User::where('mobile', $mobile)->first() ?? throw new ApiException('PERSON_NOT_FOUND', 'No account with that mobile number.', 422);
    }

    private function guard(Request $request, User $user, Event $event): void
    {
        $admin = $request->user();
        if ($this->events->canCoordinate($admin, $event)) {
            return;
        }
        $grants = $this->access->grants($admin, 'accounts.manage')->map->orgUnit->filter();
        $unit = $user->profile?->orgUnit;
        $ok = $grants->contains(fn ($g) => $g->type === 'national' || $g->parent_id === null)
            || ($unit && $grants->contains(fn ($g) => $g->contains($unit)))
            || (! $unit && $user->prant && $grants->contains(fn ($g) => $g->type === 'state' && $g->name === $user->prant));
        if (! $ok) {
            throw new ApiException('FORBIDDEN_SCOPE', 'This person is outside your area.', 403);
        }
    }
}
