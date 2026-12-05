<?php

namespace App\Http\Controllers\Api\V1\Admin;

use App\Http\Controllers\Controller;
use App\Models\Event;
use App\Models\EventRegistration as Reg;
use App\Models\EventStay;
use App\Models\EventTravel;
use App\Models\EventVehicle;
use App\Models\OrgUnit;
use App\Models\RoomAllocation;
use App\Services\EventService;
use App\Support\ApiException;
use App\Support\Xlsx;
use Illuminate\Http\Request;
use Illuminate\Support\Carbon;
use Illuminate\Support\Collection;

/**
 * The conference at a glance for the office: delegates by state, when people arrive, beds, vehicle
 * seats and pickups still waiting. Every part downloads as an Excel file.
 */
class ConferenceDashboardController extends Controller
{
    private const TZ = 'Asia/Kolkata';
    public const PARTS = ['states', 'arrivals', 'stays', 'vehicles', 'pickups', 'delegates'];

    public function __construct(private EventService $events) {}

    public function show(Request $request, Event $event)
    {
        $this->guard($request, $event);
        $d = $this->collect($event);
        $people = $d['people'];

        return $this->ok([
            'summary' => [
                'confirmed' => $people->count(),
                'waitlisted' => $d['counts'][Reg::WAITLISTED] ?? 0,
                'pending' => $d['counts'][Reg::PENDING] ?? 0,
                'cancelled' => ($d['counts'][Reg::CANCELLED] ?? 0) + ($d['counts'][Reg::REJECTED] ?? 0),
                'arrived' => $people->whereNotNull('arrived_at')->count(),
                'states' => $people->pluck('state')->filter()->unique()->count(),
                'need_stay' => $people->where('needs_stay', true)->count(),
                'stay_given' => $people->whereNotNull('stay')->count(),
                'beds' => collect($d['stays'])->sum('beds'),
                'beds_free' => collect($d['stays'])->sum('free'),
                'need_pickup' => $people->where('needs_pickup', true)->count(),
                'pickups_waiting' => count($d['pickups']),
                'pickups_unassigned' => collect($d['pickups'])->where('assigned', false)->count(),
                'seats' => collect($d['vehicles'])->sum('capacity'),
                'seats_left' => collect($d['vehicles'])->sum('left'),
            ],
            'by_state' => $d['states'],
            'arrivals' => $d['arrivals'],
            'arrival_points' => $d['points'],
            'modes' => $d['modes'],
            'stays' => $d['stays'],
            'vehicles' => $d['vehicles'],
            'pickups' => $d['pickups'],
            'updated_at' => now()->toIso8601String(),
        ]);
    }

    public function export(Request $request, Event $event)
    {
        $this->guard($request, $event);
        $part = $request->validate(['part' => ['nullable', 'in:all,'.implode(',', self::PARTS)]])['part'] ?? 'all';
        $d = $this->collect($event);
        $t = fn ($iso) => $iso ? Carbon::parse($iso)->timezone(self::TZ)->format('d M Y, h:i A') : '';

        $sheets = [
            'states' => ['name' => 'By state', 'rows' => [
                ['State (prant)', 'Confirmed', 'Arrived', 'Men', 'Women', 'Need stay', 'Stay given', 'Need pickup'],
                ...collect($d['states'])->map(fn ($s) => [$s['state'], $s['confirmed'], $s['arrived'], $s['male'], $s['female'], $s['need_stay'], $s['stay_given'], $s['need_pickup']]),
            ]],
            'arrivals' => ['name' => 'Arrivals by hour', 'rows' => [
                ['Hour (India time)', 'Expected to arrive', 'Arrived at the gate'],
                ...collect($d['arrivals'])->map(fn ($a) => [Carbon::parse($a['at'])->timezone(self::TZ)->format('d M Y, h A'), $a['expected'], $a['arrived']]),
                [],
                ['Arrival point', 'People'],
                ...collect($d['points'])->map(fn ($p) => [$p['point'], $p['count']]),
            ]],
            'stays' => ['name' => 'Stay', 'rows' => [
                ['Place', 'For', 'Rooms', 'Beds', 'Given', 'Checked in', 'Free'],
                ...collect($d['stays'])->map(fn ($s) => [$s['name'], $s['for_gender'], $s['rooms'], $s['beds'], $s['used'], $s['checked_in'], $s['free']]),
            ]],
            'vehicles' => ['name' => 'Vehicles', 'rows' => [
                ['Vehicle', 'Vehicle number', 'Pickup point', 'Leaves', 'Karyakarta in charge', 'Phone', 'Seats', 'Assigned', 'Picked up', 'Seats left'],
                ...collect($d['vehicles'])->map(fn ($v) => [$v['name'], $v['vehicle_number'], $v['pickup_point'], $t($v['departs_at']), $v['driver_name'], $v['driver_phone'], $v['capacity'], $v['assigned'], $v['picked_up'], $v['left']]),
            ]],
            'pickups' => ['name' => 'Pickups waiting', 'rows' => [
                ['Name', 'Member ID', 'State', 'Mobile', 'Arriving', 'Arrival point', 'Travel', 'Train / bus / flight no.', 'Vehicle', 'Picked up by', 'Note'],
                ...collect($d['pickups'])->map(fn ($p) => [$p['name'], $p['member_id'], $p['state'], $p['mobile'], $t($p['arriving_at']), $p['arrival_point'], $p['mode'], $p['reference'], $p['vehicle'], $p['pickup_by'], $p['note']]),
            ]],
            'delegates' => ['name' => 'All delegates', 'rows' => [
                ['Name', 'Member ID', 'Kind', 'State', 'Gender', 'Mobile', 'Responsibility', 'Institution', 'Arriving', 'Arrival point', 'Travel', 'Train / bus / flight no.', 'Leaving', 'Needs stay', 'Stay', 'Needs pickup', 'Vehicle', 'Picked up by', 'Pickup status', 'Arrived at the gate'],
                ...$d['people']->map(fn ($p) => [$p['name'], $p['member_id'], $p['kind'], $p['state'], $p['gender'], $p['mobile'], $p['responsibility'], $p['institution'],
                    $t($p['arriving_at']), $p['arrival_point'], $p['mode'], $p['reference'], $t($p['departing_at']), $p['needs_stay'], $p['stay'],
                    $p['needs_pickup'], $p['vehicle'], $p['pickup_by'], $p['pickup_status'], $t($p['arrived_at'])]),
            ]],
        ];
        if ($part === 'all') {
            $s = $d['summary_rows'];
            array_unshift($sheets, ['name' => 'Summary', 'rows' => $s]);
        }
        $chosen = $part === 'all' ? array_values($sheets) : [$sheets[$part]];
        $slug = trim(preg_replace('/[^a-z0-9]+/', '-', strtolower($event->title)), '-') ?: 'conference';
        $name = $slug.'-'.($part === 'all' ? 'dashboard' : $part).'-'.now(self::TZ)->format('Y-m-d').'.xlsx';

        return response(Xlsx::build($chosen), 200, [
            'Content-Type' => 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
            'Content-Disposition' => 'attachment; filename="'.$name.'"',
            'Cache-Control' => 'no-store',
        ]);
    }

    /** Everything the dashboard and the Excel files show, read with a handful of queries. */
    private function collect(Event $event): array
    {
        $regs = Reg::where('event_id', $event->id)->with('user.profile')->get();
        $counts = $regs->countBy('status');
        $confirmed = $regs->where('status', Reg::REGISTERED)->values();
        $userIds = $confirmed->pluck('user_id')->filter()->values();

        $travel = EventTravel::where('event_id', $event->id)->with('vehicle', 'pickupBy.profile')->get()->keyBy('user_id');
        $allocs = RoomAllocation::where('event_id', $event->id)->whereNull('checked_out_at')->with('room.stay')->get()->keyBy('user_id');
        $states = $this->stateNames($confirmed);

        $people = $confirmed->map(function (Reg $r) use ($travel, $allocs, $states) {
            $u = $r->user;
            $tr = $r->user_id ? $travel->get($r->user_id) : null;
            $al = $r->user_id ? $allocs->get($r->user_id) : null;
            $det = $r->details ?? [];
            $gender = $det['gender'] ?? $u?->profile?->gender ?? $u?->gender;

            return [
                'user_id' => $r->user_id,
                'name' => $r->displayName(),
                'member_id' => $u?->profile?->member_id,
                'kind' => $r->kind,
                'state' => $det['prant'] ?? ($r->kind === 'delegate' ? $r->guest_organisation : null) ?? $states[$r->id] ?? null,
                'gender' => $gender,
                'mobile' => $det['mobile'] ?? $u?->mobile,
                'responsibility' => $det['responsibility'] ?? null,
                'institution' => $det['institution'] ?? null,
                'arriving_at' => $tr?->arriving_at?->toIso8601String(),
                'arrival_point' => $tr?->arrival_point,
                'mode' => $tr?->mode,
                'reference' => $tr?->reference,
                'departing_at' => $tr?->departing_at?->toIso8601String(),
                'needs_stay' => (bool) $tr?->needs_stay,
                'stay' => $al ? $al->room->stay->name.' · '.$al->room->name : null,
                'needs_pickup' => (bool) $tr?->needs_pickup,
                'vehicle' => $tr?->vehicle?->name,
                'pickup_by' => $tr?->pickupBy ? ($tr->pickupBy->profile?->full_name ?: $tr->pickupBy->name) : null,
                'pickup_by_mobile' => $tr?->pickupBy?->mobile,
                'pickup_status' => $tr?->needs_pickup ? ($tr->pickup_status === 'picked_up' ? 'Picked up' : (($tr->vehicle_id || $tr->pickup_by_user_id) ? 'Arranged' : 'Not arranged')) : null,
                'picked_up' => $tr?->pickup_status === 'picked_up',
                'note' => $tr?->pickup_note,
                'arrived_at' => $r->checked_in_at?->toIso8601String(),
            ];
        })->values();

        // By state, biggest first; people with no state at the end.
        $byState = $people->groupBy(fn ($p) => $p['state'] ?: 'Not given')->map(fn (Collection $g, $state) => [
            'state' => $state,
            'confirmed' => $g->count(),
            'arrived' => $g->whereNotNull('arrived_at')->count(),
            'male' => $g->where('gender', 'male')->count(),
            'female' => $g->where('gender', 'female')->count(),
            'need_stay' => $g->where('needs_stay', true)->count(),
            'stay_given' => $g->whereNotNull('stay')->count(),
            'need_pickup' => $g->where('needs_pickup', true)->count(),
        ])->sortBy([fn ($a, $b) => ($a['state'] === 'Not given') <=> ($b['state'] === 'Not given'), fn ($a, $b) => $b['confirmed'] <=> $a['confirmed']])->values();

        // Arrivals hour by hour (India time): when people said they arrive, and when they came in at the gate.
        $hour = fn ($iso) => Carbon::parse($iso)->timezone(self::TZ)->startOfHour()->toIso8601String();
        $expected = $people->pluck('arriving_at')->filter()->countBy($hour);
        $arrived = $people->pluck('arrived_at')->filter()->countBy($hour);
        $arrivals = $expected->keys()->merge($arrived->keys())->unique()->sort()->values()
            ->map(fn ($h) => ['at' => $h, 'expected' => $expected[$h] ?? 0, 'arrived' => $arrived[$h] ?? 0]);

        $points = $people->pluck('arrival_point')->filter()->map(fn ($p) => trim($p))->countBy()
            ->map(fn ($n, $p) => ['point' => $p, 'count' => $n])->sortByDesc('count')->values();
        $modes = $people->pluck('mode')->filter()->countBy()->map(fn ($n, $m) => ['mode' => $m, 'count' => $n])->sortByDesc('count')->values();

        $stays = EventStay::where('event_id', $event->id)->with('rooms')->orderBy('name')->get()->map(function ($s) use ($allocs) {
            $mine = $allocs->filter(fn ($a) => $a->room?->stay_id === $s->id);
            $beds = (int) $s->rooms->sum('capacity');

            return [
                'id' => $s->id, 'name' => $s->name, 'for_gender' => $s->for_gender, 'rooms' => $s->rooms->count(), 'beds' => $beds,
                'used' => $mine->count(), 'checked_in' => $mine->whereNotNull('checked_in_at')->count(), 'free' => max(0, $beds - $mine->count()),
            ];
        })->values();

        $vehicles = EventVehicle::where('event_id', $event->id)->orderBy('departs_at')->orderBy('name')->get()->map(function ($v) use ($travel) {
            $on = $travel->where('vehicle_id', $v->id);

            return [
                'id' => $v->id, 'name' => $v->name, 'pickup_point' => $v->pickup_point, 'departs_at' => $v->departs_at?->toIso8601String(),
                'driver_name' => $v->driver_name, 'driver_phone' => $v->driver_phone, 'vehicle_number' => $v->vehicle_number, 'capacity' => (int) $v->capacity,
                'assigned' => $on->count(), 'picked_up' => $on->where('pickup_status', 'picked_up')->count(), 'left' => max(0, (int) $v->capacity - $on->count()),
            ];
        })->values();

        // Waiting: asked for a pickup and not picked up yet, soonest arrival first.
        $pickups = $people->where('needs_pickup', true)->where('picked_up', false)
            ->sortBy(fn ($p) => $p['arriving_at'] ?? '9999')->values()
            ->map(fn ($p) => collect($p)->only(['user_id', 'name', 'member_id', 'state', 'mobile', 'arriving_at', 'arrival_point', 'mode', 'reference', 'vehicle', 'pickup_by', 'pickup_by_mobile', 'note'])->all()
                + ['assigned' => $p['vehicle'] !== null || $p['pickup_by'] !== null])
            ->all();

        $summaryRows = [
            ['Conference', $event->title],
            ['Downloaded', now(self::TZ)->format('d M Y, h:i A')],
            [],
            ['', 'Number'],
            ['Confirmed delegates', $people->count()],
            ['Arrived at the gate', $people->whereNotNull('arrived_at')->count()],
            ['Waitlist', $counts[Reg::WAITLISTED] ?? 0],
            ['To approve', $counts[Reg::PENDING] ?? 0],
            ['States', $people->pluck('state')->filter()->unique()->count()],
            ['Need stay', $people->where('needs_stay', true)->count()],
            ['Stay given', $people->whereNotNull('stay')->count()],
            ['Beds in all', $stays->sum('beds')],
            ['Beds free', $stays->sum('free')],
            ['Need pickup', $people->where('needs_pickup', true)->count()],
            ['Pickups waiting', count($pickups)],
            ['Vehicle seats', $vehicles->sum('capacity')],
            ['Vehicle seats left', $vehicles->sum('left')],
        ];

        return ['people' => $people, 'counts' => $counts, 'states' => $byState->all(), 'arrivals' => $arrivals->all(), 'points' => $points->all(),
            'modes' => $modes->all(), 'stays' => $stays->all(), 'vehicles' => $vehicles->all(), 'pickups' => $pickups, 'summary_rows' => $summaryRows];
    }

    /** State (prant) of members registered without a delegate form, from their unit: registration id => name. */
    private function stateNames(Collection $regs): array
    {
        $unitOf = $regs->filter(fn ($r) => empty($r->details['prant']) && $r->user?->profile?->org_unit_id)
            ->mapWithKeys(fn ($r) => [$r->id => $r->user->profile->org_unit_id]);
        if ($unitOf->isEmpty()) {
            return [];
        }
        $units = OrgUnit::whereIn('id', $unitOf->unique()->values())->get(['id', 'path', 'type', 'name'])->keyBy('id');
        $ancestorIds = $units->flatMap(fn ($u) => array_filter(explode('/', (string) $u->path)))->unique()->values();
        $statesById = OrgUnit::whereIn('id', $ancestorIds)->where('type', 'state')->pluck('name', 'id');

        return $unitOf->map(function ($unitId) use ($units, $statesById) {
            foreach (array_filter(explode('/', (string) $units->get($unitId)?->path)) as $id) {
                if (isset($statesById[$id])) {
                    return $statesById[$id];
                }
            }

            return null;
        })->filter()->all();
    }

    private function guard(Request $request, Event $event): void
    {
        if (! $this->events->canCoordinate($request->user(), $event)) {
            throw new ApiException('FORBIDDEN_SCOPE', 'Only coordinators of this event can see this.', 403);
        }
    }
}
