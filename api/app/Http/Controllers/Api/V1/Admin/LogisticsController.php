<?php

namespace App\Http\Controllers\Api\V1\Admin;

use App\Http\Controllers\Api\V1\LogisticsController as MemberLogistics;
use App\Http\Controllers\Controller;
use App\Models\AppNotification;
use App\Models\Event;
use App\Models\EventRoom;
use App\Models\EventStay;
use App\Models\GuideItem;
use App\Models\EventTravel;
use App\Models\EventVehicle;
use App\Models\MealServing;
use App\Models\MealSession;
use App\Models\MemberProfile;
use App\Models\RoomAllocation;
use App\Models\User;
use App\Services\EventService;
use App\Services\LogisticsService;
use App\Support\ApiException;
use App\Support\Mobile;
use Illuminate\Http\Request;
use Illuminate\Support\Carbon;
use Illuminate\Support\Facades\DB;

/** Coordinators: stay, food, transport, arrivals and shared locations for one event. */
class LogisticsController extends Controller
{
    public function __construct(private EventService $events, private LogisticsService $logistics) {}

    public function overview(Request $request, Event $event)
    {
        $this->guard($request, $event);
        $entitled = $this->events->participantIds($event)->count();

        $stays = EventStay::where('event_id', $event->id)->with('rooms.allocations.user.profile')->get();
        $needStay = EventTravel::where('event_id', $event->id)->where('needs_stay', true)->pluck('user_id');
        $allocated = RoomAllocation::where('event_id', $event->id)->pluck('user_id');

        return $this->ok([
            'participants' => $entitled,
            'stay' => [
                'beds' => $stays->sum(fn ($s) => $s->rooms->sum('capacity')),
                'allocated' => $allocated->count(),
                'checked_in' => RoomAllocation::where('event_id', $event->id)->whereNotNull('checked_in_at')->whereNull('checked_out_at')->count(),
                'waiting' => $needStay->diff($allocated)->count(),
                // Prants to choose from for each hostel: ABVP's prants plus any state added under Areas.
                'prants' => array_values(array_unique([...config('abvp.prants'), ...\App\Models\OrgUnit::where('type', 'state')->where('is_active', true)->pluck('name')->all()])),
                'places' => $stays->map(fn ($s) => [
                    'id' => $s->id, 'name' => $s->name, 'address' => $s->address, 'for_gender' => $s->for_gender, 'prants' => $s->prants ?? [],
                    'beds' => $s->rooms->sum('capacity'),
                    'used' => $s->rooms->sum(fn ($r) => $r->allocations->whereNull('checked_out_at')->count()),
                    'rooms' => $s->rooms->map(fn ($r) => [
                        'id' => $r->id, 'name' => $r->name, 'capacity' => $r->capacity,
                        'people' => $r->allocations->whereNull('checked_out_at')->values()->map(fn ($a) => [
                            'allocation_id' => $a->id, 'name' => $a->user->profile?->full_name ?: $a->user->name,
                            'member_id' => $a->user->profile?->member_id, 'checked_in' => $a->checked_in_at !== null,
                        ]),
                    ]),
                ]),
            ],
            'meals' => MealSession::where('event_id', $event->id)->withCount('servings')->orderBy('starts_at')->get()->map(fn ($m) => [
                'id' => $m->id, 'name' => $m->name, 'starts_at' => $m->starts_at->toIso8601String(), 'ends_at' => $m->ends_at->toIso8601String(),
                'location' => $m->location, 'place_id' => $m->guide_item_id, 'served' => $m->servings_count, 'entitled' => $entitled,
                'menu' => $m->menu ?? [],
            ]),
            // The guide's Food places and Transport points, to choose from when adding a meal or a vehicle.
            'food_places' => $this->places($event, 'food'),
            'pickup_points' => $this->places($event, 'arrival'),
            'vehicles' => EventVehicle::where('event_id', $event->id)->with('incharge.profile')->withCount([
                'passengers', 'passengers as picked_up_count' => fn ($q) => $q->where('pickup_status', 'picked_up'),
            ])->orderBy('departs_at')->get()->map(fn ($v) => [
                'id' => $v->id, 'name' => $v->name, 'capacity' => $v->capacity, 'pickup_point' => $v->pickup_point,
                'pickup_id' => $v->pickup_item_id,
                'departs_at' => $v->departs_at?->toIso8601String(), 'driver_name' => $v->driver_name, 'driver_phone' => $v->driver_phone,
                ...$v->inchargeFields(),
                'passengers' => $v->passengers_count, 'picked_up' => $v->picked_up_count,
            ]),
            'travel' => [
                'submitted' => EventTravel::where('event_id', $event->id)->count(),
                'need_pickup' => EventTravel::where('event_id', $event->id)->where('needs_pickup', true)->count(),
                'pickup_unassigned' => EventTravel::where('event_id', $event->id)->where('needs_pickup', true)->whereNull('vehicle_id')->count(),
                'picked_up' => EventTravel::where('event_id', $event->id)->where('pickup_status', 'picked_up')->count(),
            ],
            'locations' => MemberLogistics::sharedLocations($event, 'coordinators'),
        ]);
    }

    // ---- Stay ----------------------------------------------------------------

    public function storeStay(Request $request, Event $event)
    {
        $data = $request->validate([
            'name' => ['required', 'string', 'max:120'],
            'address' => ['nullable', 'string', 'max:255'],
            'map_url' => ['nullable', 'url:https', 'max:500'],
            'for_gender' => ['required', 'in:any,female,male'],
            'room_prefix' => ['required', 'string', 'max:20'],
            'room_count' => ['required', 'integer', 'min:1', 'max:500'],
            'beds_per_room' => ['required', 'integer', 'min:1', 'max:200'],
            'prants' => ['nullable', 'array', 'max:40'],
            'prants.*' => ['nullable', 'string', 'max:80'],
        ]);
        $data['prants'] = self::cleanPrants($data['prants'] ?? []);
        $this->guard($request, $event);

        $stay = DB::transaction(function () use ($event, $data) {
            $stay = EventStay::create(['event_id' => $event->id] + collect($data)->only(['name', 'address', 'map_url', 'for_gender', 'prants'])->all());
            for ($i = 1; $i <= $data['room_count']; $i++) {
                EventRoom::create(['stay_id' => $stay->id, 'name' => trim($data['room_prefix']).' '.$i, 'capacity' => $data['beds_per_room']]);
            }

            return $stay;
        });

        return $this->ok(['id' => $stay->id, 'beds' => $data['room_count'] * $data['beds_per_room']], 201);
    }

    /** Rename a hostel, change who stays there, or choose the prants it houses. */
    public function updateStay(Request $request, Event $event, EventStay $stay)
    {
        $this->guard($request, $event);
        abort_unless($stay->event_id === $event->id, 404);
        $data = $request->validate([
            'name' => ['sometimes', 'required', 'string', 'max:120'],
            'address' => ['sometimes', 'nullable', 'string', 'max:255'],
            'map_url' => ['sometimes', 'nullable', 'url:https', 'max:500'],
            'for_gender' => ['sometimes', 'required', 'in:any,female,male'],
            'prants' => ['sometimes', 'nullable', 'array', 'max:40'],
            'prants.*' => ['nullable', 'string', 'max:80'],
        ]);
        if (array_key_exists('prants', $data)) {
            $data['prants'] = self::cleanPrants($data['prants'] ?? []);
        }
        $stay->update($data);

        return $this->ok(['id' => $stay->id, 'prants' => $stay->prants ?? []]);
    }

    /** @return string[]|null trimmed, without blanks or repeats */
    private static function cleanPrants(array $prants): ?array
    {
        $out = [];
        foreach ($prants as $p) {
            $p = trim((string) $p);
            if ($p !== '' && ! in_array(mb_strtolower($p), array_map('mb_strtolower', $out), true)) {
                $out[] = $p;
            }
        }

        return $out ?: null;
    }

    public function deleteStay(Request $request, Event $event, EventStay $stay)
    {
        $this->guard($request, $event);
        abort_unless($stay->event_id === $event->id, 404);
        $stay->delete();

        return $this->ok(['deleted' => true]);
    }

    public function allocate(Request $request, Event $event, EventRoom $room)
    {
        $data = $request->validate(['member_id' => ['nullable', 'string'], 'mobile' => ['nullable', 'string']]);
        $this->guard($request, $event);
        $user = $this->findPerson($data);
        $alloc = $this->logistics->allocate($event, $user, $room->load('stay'));
        AppNotification::sendMany([$user->id], 'stay_allocated', "Your stay: {$room->stay->name}, room {$room->name}", $event->title, ['event_id' => $event->id]);

        return $this->ok(['allocation_id' => $alloc->id], 201);
    }

    public function autoAllocate(Request $request, Event $event)
    {
        $this->guard($request, $event);
        $before = RoomAllocation::where('event_id', $event->id)->pluck('user_id');
        $result = $this->logistics->autoAllocate($event);

        $new = RoomAllocation::where('event_id', $event->id)->whereNotIn('user_id', $before)->with('room.stay')->get();
        foreach ($new as $a) {
            AppNotification::sendMany([$a->user_id], 'stay_allocated', "Your stay: {$a->room->stay->name}, room {$a->room->name}", $event->title, ['event_id' => $event->id]);
        }

        return $this->ok($result);
    }

    public function stayAction(Request $request, Event $event, RoomAllocation $allocation)
    {
        $data = $request->validate(['action' => ['required', 'in:check_in,check_out,remove']]);
        $this->guard($request, $event);
        abort_unless($allocation->event_id === $event->id, 404);

        match ($data['action']) {
            'check_in' => $allocation->update(['checked_in_at' => now()]),
            'check_out' => $allocation->update(['checked_out_at' => now()]),
            'remove' => $allocation->delete(),
        };

        return $this->ok(['done' => $data['action']]);
    }

    // ---- Food ----------------------------------------------------------------

    /** A meal is served at one of the guide's Food places; a new place typed here is added to the guide. */
    public function storeMeal(Request $request, Event $event)
    {
        $data = $request->validate([
            'name' => ['required', 'string', 'max:60'],
            'starts_at' => ['required', 'date'],
            'ends_at' => ['required', 'date', 'after:starts_at'],
            'place_id' => ['nullable', 'integer'],
            'location' => ['nullable', 'string', 'max:120'],
            'menu' => ['nullable'],
        ]);
        $this->guard($request, $event);
        $place = $this->guidePlace($event, 'food', $data['place_id'] ?? null, $data['location'] ?? null);
        $m = MealSession::create(['event_id' => $event->id, 'name' => $data['name'], 'location' => $place?->title ?? ($data['location'] ?? null),
            'guide_item_id' => $place?->id, 'menu' => MealSession::cleanMenu($data['menu'] ?? null),
            'starts_at' => Carbon::parse($data['starts_at'])->utc(), 'ends_at' => Carbon::parse($data['ends_at'])->utc()]);

        return $this->ok(['id' => $m->id, 'place_id' => $place?->id], 201);
    }

    /** @return array<int, array{id: int, title: string, location: ?string}> */
    private function places(Event $event, string $kind): array
    {
        return GuideItem::where('event_id', $event->id)->where('kind', $kind)->orderBy('sort')->orderBy('id')
            ->get(['id', 'title', 'location'])->map(fn ($i) => ['id' => $i->id, 'title' => $i->title, 'location' => $i->location])->all();
    }

    /** The chosen guide place, or the one with the typed name, made in the guide when it is new. */
    private function guidePlace(Event $event, string $kind, ?int $id, ?string $typed): ?GuideItem
    {
        if ($id) {
            return GuideItem::where('event_id', $event->id)->where('kind', $kind)->find($id)
                ?? throw new ApiException('PLACE_NOT_FOUND', 'That place is not in this event\'s guide.', 422);
        }
        $typed = trim((string) $typed);
        if ($typed === '') {
            return null;
        }
        $found = GuideItem::where('event_id', $event->id)->where('kind', $kind)->get()
            ->first(fn ($i) => mb_strtolower(trim($i->title)) === mb_strtolower($typed));

        return $found ?? GuideItem::create(['event_id' => $event->id, 'kind' => $kind, 'title' => mb_substr($typed, 0, 120),
            'sort' => (int) GuideItem::where('event_id', $event->id)->where('kind', $kind)->max('sort') + 1]);
    }

    /** Change a meal's name, time or menu. */
    public function updateMeal(Request $request, Event $event, MealSession $meal)
    {
        $this->guard($request, $event);
        abort_unless($meal->event_id === $event->id, 404);
        $data = $request->validate([
            'name' => ['sometimes', 'string', 'max:60'],
            'starts_at' => ['sometimes', 'date'],
            'ends_at' => ['sometimes', 'date'],
            'menu' => ['nullable'],
        ]);
        if (array_key_exists('name', $data)) {
            $meal->name = $data['name'];
        }
        foreach (['starts_at', 'ends_at'] as $f) {
            if (! empty($data[$f])) {
                $meal->{$f} = Carbon::parse($data[$f])->utc();
            }
        }
        if ($meal->ends_at <= $meal->starts_at) {
            throw new ApiException('BAD_TIME', 'The meal must end after it starts.', 422);
        }
        if ($request->has('menu')) {
            $meal->menu = MealSession::cleanMenu($data['menu'] ?? null);
        }
        $meal->save();

        return $this->ok(['id' => $meal->id, 'menu' => $meal->menu ?? []]);
    }

    public function deleteMeal(Request $request, Event $event, MealSession $meal)
    {
        $this->guard($request, $event);
        abort_unless($meal->event_id === $event->id, 404);
        if (MealServing::where('meal_session_id', $meal->id)->exists()) {
            throw new ApiException('MEAL_STARTED', 'People have already been served in this session.');
        }
        $meal->delete();

        return $this->ok(['deleted' => true]);
    }

    // ---- Transport and arrivals ---------------------------------------------

    public function storeVehicle(Request $request, Event $event)
    {
        $data = $request->validate([
            'name' => ['required', 'string', 'max:60'],
            'capacity' => ['required', 'integer', 'min:1', 'max:200'],
            'vehicle_number' => ['nullable', 'string', 'max:20'],
            'pickup_id' => ['nullable', 'integer'],
            'pickup_point' => ['nullable', 'string', 'max:120'],
            'departs_at' => ['nullable', 'date'],
            // The karyakarta in charge: a member ID or mobile finds them; or type a name and phone.
            'incharge_member_id' => ['nullable', 'string', 'max:40'],
            'incharge_name' => ['nullable', 'string', 'max:80'],
            'incharge_phone' => ['nullable', 'string', 'regex:/^[0-9+ -]{3,20}$/'],
            // Older admin screens and apps still send the driver fields.
            'driver_name' => ['nullable', 'string', 'max:80'],
            'driver_phone' => ['nullable', 'string', 'max:20'],
        ], ['incharge_phone.regex' => 'Phone numbers use digits only.']);
        $this->guard($request, $event);
        $pickup = $this->guidePlace($event, 'arrival', $data['pickup_id'] ?? null, $data['pickup_point'] ?? null);

        $name = $data['incharge_name'] ?? $data['driver_name'] ?? null;
        $phone = $data['incharge_phone'] ?? $data['driver_phone'] ?? null;
        $userId = null;
        if (! empty($data['incharge_member_id'])) {
            $q = trim($data['incharge_member_id']);
            $userId = \App\Models\MemberProfile::where('member_id', strtoupper($q))->value('user_id')
                ?? (($m = \App\Support\Mobile::normalize($q)) ? User::where('mobile', $m)->value('id') : null);
            $u = $userId ? User::with('profile')->find($userId) : null;
            if (! $u || $u->status === 'deleted') {
                throw new ApiException('NOT_FOUND', 'No member has this member ID or mobile.', 422);
            }
            $name = $name ?: ($u->profile?->full_name ?: $u->name);
            $phone = $phone ?: $u->mobile;
        }

        $v = EventVehicle::create([
            'event_id' => $event->id, 'name' => $data['name'], 'capacity' => $data['capacity'],
            'vehicle_number' => isset($data['vehicle_number']) ? strtoupper(trim($data['vehicle_number'])) ?: null : null,
            'pickup_point' => $pickup?->title ?? ($data['pickup_point'] ?? null), 'pickup_item_id' => $pickup?->id,
            'departs_at' => ! empty($data['departs_at']) ? Carbon::parse($data['departs_at'])->utc() : null,
            'driver_name' => $name, 'driver_phone' => $phone, 'incharge_user_id' => $userId,
        ]);

        return $this->ok(['id' => $v->id, 'pickup_id' => $pickup?->id, 'incharge_name' => $name], 201);
    }

    public function deleteVehicle(Request $request, Event $event, EventVehicle $vehicle)
    {
        $this->guard($request, $event);
        abort_unless($vehicle->event_id === $event->id, 404);
        EventTravel::where('vehicle_id', $vehicle->id)->update(['vehicle_id' => null, 'pickup_status' => 'none']);
        $vehicle->delete();

        return $this->ok(['deleted' => true]);
    }

    /** Who is arriving when and where, and whether their pickup is sorted. */
    public function arrivals(Request $request, Event $event)
    {
        $this->guard($request, $event);
        $request->validate(['filter' => ['nullable', 'in:need_pickup,unassigned,picked_up,need_stay']]);

        $rows = EventTravel::where('event_id', $event->id)->with('user.profile.orgUnit', 'vehicle')
            ->when($request->input('filter'), fn ($q, $f) => match ($f) {
                'need_pickup' => $q->where('needs_pickup', true),
                'unassigned' => $q->where('needs_pickup', true)->whereNull('vehicle_id'),
                'picked_up' => $q->where('pickup_status', 'picked_up'),
                'need_stay' => $q->where('needs_stay', true),
            })
            ->orderByRaw('arriving_at is null')->orderBy('arriving_at')->limit(500)->get();
        $rooms = RoomAllocation::where('event_id', $event->id)->with('room.stay')->get()->keyBy('user_id');

        return $this->ok($rows->map(fn (EventTravel $t) => [
            'id' => $t->id,
            'name' => $t->user->profile?->full_name ?: $t->user->name,
            'mobile' => $t->user->mobile,
            'from' => $t->user->profile?->orgUnit?->name,
            'mode' => $t->mode, 'reference' => $t->reference,
            'arriving_at' => $t->arriving_at?->toIso8601String(), 'arrival_point' => $t->arrival_point,
            'needs_pickup' => $t->needs_pickup, 'needs_stay' => $t->needs_stay,
            'vehicle' => $t->vehicle?->name, 'pickup_status' => $t->pickup_status,
            'room' => isset($rooms[$t->user_id]) ? $rooms[$t->user_id]->room->stay->name.' · '.$rooms[$t->user_id]->room->name : null,
            'notes' => $t->notes,
        ]));
    }

    /** The return travel list: who leaves when, from where, and who needs a drop. */
    public function departures(Request $request, Event $event)
    {
        $this->guard($request, $event);
        $request->validate(['filter' => ['nullable', 'in:need_drop,dropped,not_filled']]);
        $f = $request->input('filter');

        $rows = EventTravel::where('event_id', $event->id)->with('user.profile.orgUnit')
            ->when($f !== 'not_filled', fn ($q) => $q->whereNotNull('return_submitted_at'))
            ->when($f === 'not_filled', fn ($q) => $q->whereNull('return_submitted_at'))
            ->when($f === 'need_drop', fn ($q) => $q->where('needs_drop', true)->where('drop_status', '!=', 'dropped'))
            ->when($f === 'dropped', fn ($q) => $q->where('drop_status', 'dropped'))
            ->orderByRaw('coalesce(return_at, departing_at) is null')->orderByRaw('coalesce(return_at, departing_at)')->limit(1000)->get();

        return $this->ok($rows->map(fn (EventTravel $t) => [
            'id' => $t->id,
            'name' => $t->user->profile?->full_name ?: $t->user->name,
            'mobile' => $t->user->mobile,
            'from' => $t->user->profile?->orgUnit?->name,
            'return_at' => ($t->return_at ?? $t->departing_at)?->toIso8601String(),
            'mode' => $t->return_mode ?? $t->mode,
            'reference' => $t->return_reference,
            'point' => $t->return_point,
            'needs_drop' => (bool) $t->needs_drop,
            'drop_status' => $t->drop_status,
            'filled' => $t->return_submitted_at !== null,
            'notes' => $t->return_notes,
        ]));
    }

    public function dropped(Request $request, Event $event, EventTravel $travel)
    {
        $this->guard($request, $event);
        abort_unless($travel->event_id === $event->id, 404);
        $travel->forceFill(['drop_status' => 'dropped', 'dropped_at' => now()])->save();

        return $this->ok(['dropped' => true]);
    }

    public function assignVehicle(Request $request, Event $event)
    {
        $data = $request->validate(['vehicle_id' => ['required', 'integer'], 'travel_ids' => ['required', 'array', 'min:1', 'max:200'], 'travel_ids.*' => ['integer']]);
        $this->guard($request, $event);
        $vehicle = EventVehicle::findOrFail($data['vehicle_id']);
        $n = $this->logistics->assignVehicle($event, $vehicle, $data['travel_ids']);

        $users = EventTravel::whereIn('id', $data['travel_ids'])->pluck('user_id');
        AppNotification::sendMany($users, 'pickup_assigned', "Pickup: {$vehicle->name}",
            trim(($vehicle->pickup_point ? "At {$vehicle->pickup_point}" : '').($vehicle->departs_at ? ', '.$vehicle->departs_at->timezone('Asia/Kolkata')->format('D j M, g:i A') : '')), ['event_id' => $event->id]);
        // The karyakarta in charge sees the passenger list on Home (app) or /me (website).
        if ($vehicle->incharge_user_id) {
            AppNotification::sendMany([$vehicle->incharge_user_id], 'vehicle_passengers', "{$vehicle->name}: {$n} passenger".($n === 1 ? '' : 's').' added',
                'Open Home to see who to pick up and mark them picked up.', ['event_id' => $event->id]);
        }

        return $this->ok(['assigned' => $n]);
    }

    public function pickedUp(Request $request, Event $event, EventTravel $travel)
    {
        $this->guard($request, $event);
        abort_unless($travel->event_id === $event->id, 404);
        $travel->update(['pickup_status' => 'picked_up', 'picked_up_at' => now()]);

        return $this->ok(['pickup_status' => 'picked_up']);
    }

    private function findPerson(array $data): User
    {
        if (! empty($data['member_id'])) {
            return MemberProfile::where('member_id', strtoupper(trim($data['member_id'])))->firstOrFail()->user;
        }
        $mobile = Mobile::normalize($data['mobile'] ?? '') ?? throw new ApiException('PERSON_REQUIRED', 'Give a Member ID, or a mobile number for guests.');

        return User::where('mobile', $mobile)->firstOrFail();
    }

    private function guard(Request $request, Event $event): void
    {
        if (! $this->events->canCoordinate($request->user(), $event)) {
            throw new ApiException('FORBIDDEN_SCOPE', 'Only coordinators of this event can do this.', 403);
        }
    }
}
