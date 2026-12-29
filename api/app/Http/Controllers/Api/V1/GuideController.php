<?php

namespace App\Http\Controllers\Api\V1;

use App\Http\Controllers\Controller;
use App\Models\Event;
use App\Models\GuideItem;
use App\Models\HelpRequest;
use App\Models\User;
use App\Services\GuidePresenter;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\URL;

/** The conference guide: stay, transport, food, offices and more, with whom to call. Public. */
class GuideController extends Controller
{
    /** Events whose guide is switched on and that have not ended (or ended within a day, for the thank-you). Open to everyone. */
    /** The newest Chhatra Shakti articles from any published guide, for the app's Home. */
    public function magazine()
    {
        $items = \App\Models\GuideItem::where('kind', 'magazine')
            ->whereHas('event', fn ($q) => $q->where('status', 'published'))
            ->with('event')
            ->orderByRaw('starts_at is null')->orderByDesc('starts_at')->orderByDesc('id')
            ->limit(6)->get();

        return $this->ok($items->map(fn ($i) => GuidePresenter::item($i, $i->event) + ['event_id' => $i->event_id])->values());
    }

    public function myEvents(Request $request)
    {
        $rows = Event::where('guide_enabled', true)->where('status', 'published')
            ->where('ends_at', '>', now()->subDay())->orderBy('starts_at')->get();

        $user = $request->user();
        // Events this person sent a delegate form for (not cancelled or rejected).
        $mine = $user ? \App\Models\EventRegistration::where('user_id', $user->id)
            ->whereIn('event_id', $rows->pluck('id'))
            ->whereNotIn('status', [\App\Models\EventRegistration::CANCELLED, \App\Models\EventRegistration::REJECTED])
            ->get()->filter(fn ($r) => $r->hasForm())->pluck('event_id')->all() : [];

        return $this->ok($rows->map(function (Event $e) use ($mine) {
            $row = $this->summary($e);
            // The guide opens by itself only for delegates who sent the form, and only while admin keeps it on.
            $row['open_first'] = $row['open_first'] && ($e->guide_open_first ?? true) && in_array($e->id, $mine, true);

            return $row;
        }));
    }

    /** ABVP prants, for sign-up and registration forms. */
    public function prants()
    {
        // ABVP's prants, plus any state an admin added under Areas.
        $added = \App\Models\OrgUnit::where('type', 'state')->where('is_active', true)->pluck('name')->all();

        return $this->ok(array_values(array_unique([...config('abvp.prants'), ...$added])));
    }

    public function hub(Request $request, Event $event)
    {
        $user = $request->user('sanctum'); // optional: guests open the guide without an account
        $this->guard($event);
        $counts = GuideItem::where('event_id', $event->id)->selectRaw('kind, count(*) n')->groupBy('kind')->pluck('n', 'kind');
        $myRegion = $user ? $this->myRegion($user) : null;
        $myRoom = $user ? self::myRoom($event, $user->id) : null;

        return $this->ok($this->summary($event) + [
            'sections' => collect(GuidePresenter::kinds())->map(fn ($k) => $k + ['count' => (int) ($counts[$k['kind']] ?? 0)])
                // Sanchalan Samiti shows once people are added, and only in apps that know it (build 25+).
                ->reject(fn ($k) => $k['kind'] === 'samiti' && ($k['count'] === 0 || ! self::appKnowsSamiti($request)))
                // Chhatra Shakti: once an article is added, and only in apps that know it (build 29+).
                ->reject(fn ($k) => $k['kind'] === 'magazine' && ($k['count'] === 0 || ! self::appBuildAtLeast($request, 29)))
                // Sanchalan Samiti leads the list (build 29+ apps find Accommodation by name, older ones open the first tile).
                ->sortBy(fn ($k) => $k['kind'] === 'samiti' && self::appBuildAtLeast($request, 29) ? 0 : 1)->values(),
            'my_region' => $myRegion,
            'signed_in' => $user !== null,
            // The hostel this person was given a bed in comes first, then the others for their prant.
            'my_room' => $myRoom,
            'my_stays' => collect($myRoom['item'] ?? null ? [$myRoom['item']] : [])->merge($myRegion
                ? GuideItem::where('event_id', $event->id)->where('kind', 'stay')
                    ->when($myRoom['item'] ?? null, fn ($q) => $q->whereKeyNot($myRoom['item']['id']))
                    ->with('contacts.user.profile')->orderBy('sort')->get()
                    ->filter(fn ($i) => in_array($myRegion, self::regionsOf($i), true))
                    ->map(fn ($i) => GuidePresenter::item($i, $event))
                : [])->values(),
            'campus_map' => GuidePresenter::campusMap($event),
            'open_tickets' => $user ? HelpRequest::where('event_id', $event->id)->where('raised_by', $user->id)->whereNotIn('status', ['resolved', 'closed'])->count() : 0,
            'help_categories' => collect(HelpRequest::CATEGORIES)->map(fn ($label, $key) => ['key' => $key, 'label' => $label])->values(),
        ]);
    }

    /** Phones on an app older than build 25 have no Sanchalan Samiti screen; the website always does. */
    private static function appBuildAtLeast(Request $request, int $build): bool
    {
        $platform = strtolower((string) $request->header('X-Platform', ''));

        return ! in_array($platform, ['android', 'ios'], true) || (int) $request->header('X-App-Build', '0') >= $build;
    }

    private static function appKnowsSamiti(Request $request): bool
    {
        $platform = strtolower((string) $request->header('X-Platform', ''));
        if (! in_array($platform, ['android', 'ios'], true)) {
            return true;
        }

        return (int) $request->header('X-App-Build', '0') >= 25;
    }

    /**
     * What the Home card shows instead of the timer: before, live (from midnight of the first day,
     * India time) or over; which day of how many; the sessions going on now and the next one.
     */
    public function now(Event $event)
    {
        $this->guard($event);
        $tz = 'Asia/Kolkata';
        $now = now();
        $firstDay = $event->starts_at->copy()->timezone($tz)->startOfDay();
        $lastDay = $event->ends_at->copy()->timezone($tz)->startOfDay();
        $today = $now->copy()->timezone($tz)->startOfDay();
        $phase = $now->gte($event->ends_at) ? 'over' : ($now->lt($firstDay) ? 'before' : 'live');

        $sessions = GuideItem::where('event_id', $event->id)->where('kind', 'session')->whereNotNull('starts_at')
            ->orderBy('starts_at')->get(['id', 'title', 'subtitle', 'location', 'starts_at', 'ends_at']);
        $card = fn (GuideItem $s) => [
            'id' => $s->id, 'title' => $s->title, 'subtitle' => $s->subtitle, 'location' => $s->location,
            'starts_at' => $s->starts_at->toIso8601String(), 'ends_at' => $s->ends_at?->toIso8601String(),
        ];
        // A session without an end time is taken as running for an hour.
        $running = $phase === 'live' ? $sessions->filter(fn ($s) => $s->starts_at->lte($now) && $now->lt($s->ends_at ?? $s->starts_at->copy()->addHour())) : collect();
        $next = $phase === 'over' ? null : $sessions->first(fn ($s) => $s->starts_at->gt($now));

        return $this->ok([
            'phase' => $phase,
            'day' => $phase === 'live' ? (int) $firstDay->diffInDays($today) + 1 : null,
            'days' => (int) $firstDay->diffInDays($lastDay) + 1,
            'now' => $running->map($card)->values(),
            'next' => $next ? $card($next) : null,
        ]);
    }

    public function section(Request $request, Event $event, string $kind)
    {
        abort_unless(array_key_exists($kind, config('abvp.guide_kinds')), 404);
        $this->guard($event);
        $items = GuideItem::where('event_id', $event->id)->where('kind', $kind)
            ->with('contacts.user.profile')
            // The programme reads in time order; sessions without a time keep their manual order at the end.
            ->when($kind === 'session', fn ($q) => $q->orderByRaw('starts_at is null')->orderBy('starts_at'))
            // Newest article first.
            ->when($kind === 'magazine', fn ($q) => $q->orderByRaw('starts_at is null')->orderByDesc('starts_at')->orderByDesc('id'))
            ->orderBy('sort')->orderBy('id')->get();

        $user = $request->user('sanctum');
        $out = $items->map(fn ($i) => GuidePresenter::item($i, $event));
        if ($kind === 'stay') {
            // A hostel shared by several prants is listed under each of them, so every prant's page
            // (web and app alike filter by "region") shows it.
            $out = $out->flatMap(fn ($i) => array_map(fn ($r) => ['region' => $r] + $i, $i['regions'] ?: [null]));
        }

        return $this->ok($out->values(), meta: [
            'kind' => $kind,
            'my_room' => $kind === 'stay' && $user ? self::myRoom($event, $user->id) : null,
            'my_pickup' => $kind === 'arrival' && $user ? self::myPickup($event, $user->id) : null,
            // Food: every meal of the conference with its menu, for the day-by-day menu.
            'menu' => $kind === 'food' ? \App\Models\MealSession::where('event_id', $event->id)->with('place')->orderBy('starts_at')->get()->map->forGuide()->values() : null,
            'regions' => $kind === 'stay' ? $out->filter(fn ($i) => $i['region'])->groupBy('region')->map(fn ($g, $r) => ['region' => $r, 'count' => $g->count()])->sortKeys()->values() : null,
        ]);
    }

    /**
     * The vehicle coming for this person: which one, its number, where to wait, when it leaves and
     * the karyakarta in charge. Before a vehicle is given, says a pickup is arranged. Null when no
     * pickup is needed (own vehicle) or no travel details were given.
     */
    public static function myPickup(Event $event, int $userId): ?array
    {
        $t = \App\Models\EventTravel::where('event_id', $event->id)->where('user_id', $userId)->with('vehicle.pickupItem', 'pickupBy.profile')->first();
        if (! $t || (! $t->needs_pickup && ! $t->vehicle_id)) {
            return null;
        }
        $v = $t->vehicle;

        return [
            'status' => $t->pickup_status === 'picked_up' ? 'picked_up' : ($v ? 'assigned' : 'waiting'),
            'arrival_point' => $t->arrival_point,
            'arriving_at' => $t->arriving_at?->toIso8601String(),
            'vehicle' => $v ? [
                'name' => $v->name, 'number' => $v->vehicle_number,
                'pickup_point' => $v->pickup_point, 'pickup_item_id' => $v->pickup_item_id,
                'map_url' => $v->pickupItem?->map_url,
                'departs_at' => $v->departs_at?->toIso8601String(),
                'incharge_name' => $v->driver_name, 'incharge_phone' => $v->driver_phone,
            ] : null,
            // A transport volunteer named for this person (Admin → person → pickup).
            'volunteer' => $t->pickupBy ? ['name' => $t->pickupBy->profile?->full_name ?: $t->pickupBy->name, 'phone' => $t->pickupBy->mobile] : null,
            'note' => $t->pickup_note,
        ];
    }

    /** @return string[] the prants a stay page is for */
    public static function regionsOf(GuideItem $i): array
    {
        return $i->regions ?: ($i->region ? [$i->region] : []);
    }

    /** "Your stay: Boys Hostel, Room 4" with the hostel's guide page (Pramukh, map), when a bed was given. */
    public static function myRoom(Event $event, int $userId): ?array
    {
        $a = \App\Models\RoomAllocation::where('event_id', $event->id)->where('user_id', $userId)->whereNull('checked_out_at')
            ->with('room.stay.guideItem.contacts.user.profile')->first();
        if (! $a || ! $a->room?->stay) {
            return null;
        }
        $item = $a->room->stay->guideItem;

        return [
            'stay' => $a->room->stay->name,
            'room' => $a->room->name,
            'address' => $a->room->stay->address,
            'checked_in' => $a->checked_in_at !== null,
            'item' => $item ? GuidePresenter::item($item, $event) : null,
        ];
    }

    private function summary(Event $e): array
    {
        $now = now();

        return [
            'event' => [
                'id' => $e->id,
                'title' => $e->title,
                'venue' => $e->venue,
                'venue_map_url' => $e->venue_map_url,
                'venue_lat' => $e->venue_lat,
                'venue_lng' => $e->venue_lng,
                'starts_at' => $e->starts_at->toIso8601String(),
                'ends_at' => $e->ends_at->toIso8601String(),
                'cover_url' => $e->cover_path ? \App\Support\MediaUrl::make('media.event', ['event' => $e->id], $e->cover_path, 1440) : null,
                'helpline' => $e->helpline_phone ?: $e->contact_phone,
                'contact_name' => $e->contact_name,
                'description' => $e->description,
                'delegate_registration_open' => $e->delegate_registration_open,
                'return_form_open' => (bool) $e->return_form_open,
            ],
            // Which forms are switched on in admin. With both off the whole guide is open to everyone,
            // signed in or not; with one on, Accommodation and Transport ask for that form first.
            'forms' => [
                'delegate' => $e->delegate_registration_open && $e->ends_at->isFuture(),
                'return' => (bool) $e->return_form_open && $e->ends_at->isFuture(),
            ],
            // The app opens the guide first from two days before the event until it ends.
            'open_first' => $now->gte($e->starts_at->copy()->subDays(2)) && $now->lt($e->ends_at),
            'live' => $now->between($e->starts_at, $e->ends_at),
        ];
    }

    /** The ABVP prant to suggest for "my stay": the state above the member's unit. */
    private function myRegion(User $user): ?string
    {
        $unit = $user->profile?->orgUnit;
        $state = $unit?->ancestorOfType('state') ?? ($unit?->type === 'state' ? $unit : null);

        return $state?->name;
    }

    /** Anyone can open a guide once the organiser switches it on; contacts there are help desks. */
    private function guard(Event $event): void
    {
        abort_unless($event->guide_enabled && $event->status === 'published', 404);
    }
}
