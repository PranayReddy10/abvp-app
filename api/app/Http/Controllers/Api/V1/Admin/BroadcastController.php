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
use Illuminate\Support\Str;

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
                'id' => $b->id, 'title' => $b->title, 'body' => $b->body, 'image_url' => $b->imageUrl(), 'link' => $b->link,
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
            'image' => ['nullable', 'file', 'mimes:jpg,jpeg,png,webp', 'max:8192'],
            'link' => ['nullable', 'string', 'max:500'],
        ], ['image.max' => 'The picture can be up to 8 MB.', 'image.mimes' => 'The picture must be a JPG, PNG or WebP photo.']);
        $link = self::cleanLink($data['link'] ?? null);
        [$group, $unit] = $this->audience($request);
        $ids = $this->recipients($group, $unit);
        if ($ids->isEmpty()) {
            throw new ApiException('NO_RECIPIENTS', 'No one matches this choice.', 422);
        }

        $b = Broadcast::create([
            'title' => trim($data['title']), 'body' => trim($data['body']), 'group' => $group,
            'org_unit_id' => $unit?->id, 'recipients' => $ids->count(), 'sent_by' => $request->user()->id,
            'link' => $link,
        ]);
        if ($file = $request->file('image')) {
            $path = $file->storeAs('broadcasts/'.now()->format('Y-m'), Str::random(24).'.'.$file->extension(),
                ['disk' => config('abvp.media_disk'), 'visibility' => 'private']);
            // A phone-size copy (about 100–200 KB), so it shows quickly in the notification.
            $small = \App\Support\Thumbnail::make($path);
            $b->update(['image_path' => $small ?: $path]);
        }
        $extra = array_filter(['link' => $b->link, 'image' => $b->imageUrl()]);
        AppNotification::sendMany($ids, 'broadcast', $b->title, $b->body, ['broadcast_id' => $b->id] + $extra, push: false);

        // Phones are sent to after the answer, so the admin is not kept waiting.
        if (Push::enabled() && ! app()->runningUnitTests()) {
            app()->terminating(function () use ($b, $ids, $extra) {
                @set_time_limit(0);
                ignore_user_abort(true);
                $r = Push::send($ids->all(), $b->title, $b->body, ['type' => 'broadcast', 'broadcast_id' => (string) $b->id] + $extra);
                $b->update(['pushed' => $r['sent'], 'push_failed' => $r['failed']]);
            });
        }

        return $this->ok(['id' => $b->id, 'recipients' => $b->recipients], 201);
    }

    /** The notification's picture. */
    public function image(Broadcast $broadcast)
    {
        $disk = $broadcast->image_path ? \App\Services\MediaStorage::read($broadcast->image_path) : null;
        abort_unless($disk !== null, 404);
        if (! \App\Services\MediaStorage::isLocal($disk)) {
            return redirect()->away($disk->temporaryUrl($broadcast->image_path, now()->addHours(6)));
        }

        return response()->file($disk->path($broadcast->image_path), ['Cache-Control' => 'public, max-age=86400']);
    }

    /**
     * The page a notification opens: an abvpconnect.org page (post, profile, event, guide…), opened
     * inside the app, or any https link. Plain paths like "/reels" become abvpconnect.org links.
     */
    public static function cleanLink(?string $link): ?string
    {
        $link = trim((string) $link);
        if ($link === '') {
            return null;
        }
        if (str_starts_with($link, '/')) {
            $link = 'https://abvpconnect.org'.$link;
        } elseif (preg_match('#^(www\.)?abvpconnect\.org(/|$)#i', $link)) {
            $link = 'https://'.$link;
        }
        $u = parse_url($link);
        if (! $u || ! in_array($u['scheme'] ?? '', ['https', 'http'], true) || empty($u['host'])) {
            throw new ApiException('BAD_LINK', 'The link must start with https:// or be an abvpconnect.org page.', 422);
        }

        return $link;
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
