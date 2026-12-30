<?php

namespace App\Http\Controllers\Api\V1;

use App\Http\Controllers\Controller;
use App\Models\Event;
use App\Models\EventRegistration;
use App\Models\EventTeamMember;
use App\Models\GuideItem;
use App\Models\MemberProfile;
use App\Models\Post;
use App\Models\Setting;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\URL;
use Illuminate\Support\Str;

/**
 * One search box for the website and the app. What comes back depends on who asks, with the same
 * rules as everywhere else:
 *  - everyone: published, upcoming events;
 *  - signed in: members, conference volunteers and community posts they can already see;
 *  - delegates: places in the conference guide of the events they registered for.
 */
class SearchController extends Controller
{
    private const LIMIT = 8;

    public function search(Request $request)
    {
        $request->validate(['q' => ['required', 'string', 'min:2', 'max:60']]);
        $q = trim((string) $request->input('q'));
        $like = '%'.addcslashes($q, '%_\\').'%';
        $viewer = $request->user('sanctum');
        // A whole mobile number (10 digits, with or without +91) finds that person – only an exact
        // number, so search cannot be used to list people's numbers.
        $digits = preg_replace('/\D/', '', $q);
        $mobile = preg_match('/^(?:91)?[6-9]\d{9}$/', $digits) && strlen(preg_replace('/[\d\s+\-]/', '', $q)) === 0
            ? '+91'.substr($digits, -10) : null;

        $events = Event::where('status', 'published')->where('ends_at', '>=', now())
            ->where(fn ($w) => $w->where('title', 'like', $like)->orWhere('venue', 'like', $like)->orWhere('description', 'like', $like))
            ->orderBy('starts_at')->limit(self::LIMIT)->get()
            ->map(fn (Event $e) => [
                'id' => $e->id, 'title' => $e->title, 'venue' => $e->venue,
                'starts_at' => $e->starts_at->toIso8601String(), 'ends_at' => $e->ends_at->toIso8601String(),
            ])->values();

        $out = ['q' => $q, 'signed_in' => (bool) $viewer, 'events' => $events, 'guide' => [], 'people' => [], 'members' => [], 'posts' => []];
        if (! $viewer) {
            return $this->ok($out);
        }

        // Guide places: only for events this person registered for as a delegate (or member).
        $eventIds = EventRegistration::where('user_id', $viewer->id)
            ->whereNotIn('status', [EventRegistration::CANCELLED, EventRegistration::REJECTED])->pluck('event_id');
        if ($eventIds->isNotEmpty()) {
            $kinds = config('abvp.guide_kinds');
            $out['guide'] = GuideItem::whereIn('event_id', $eventIds)
                ->where(fn ($w) => $w->where('title', 'like', $like)->orWhere('subtitle', 'like', $like)
                    ->orWhere('location', 'like', $like)->orWhere('region', 'like', $like)->orWhere('description', 'like', $like))
                ->orderBy('kind')->orderBy('sort')->limit(12)->get()
                ->map(fn (GuideItem $i) => [
                    'id' => $i->id, 'event_id' => $i->event_id, 'kind' => $i->kind,
                    'kind_label' => $kinds[$i->kind]['title'] ?? Str::headline($i->kind),
                    'title' => $i->title, 'subtitle' => $i->subtitle ?: $i->location, 'region' => $i->region,
                ])->values();
        }

        // Conference volunteers, the same people the Volunteer page shows to signed-in users.
        $out['people'] = EventTeamMember::with('team.parent', 'user.profile')
            ->whereHas('team.event', fn ($e) => $e->where('status', 'published')->where('ends_at', '>=', now()->subDays(7)))
            ->where(fn ($w) => $mobile
                ? $w->where('mobile', $mobile)->orWhereHas('user', fn ($u) => $u->where('mobile', $mobile))
                : $w->where('name', 'like', $like)->orWhereHas('team', fn ($t) => $t->where('name', 'like', $like)))
            ->orderBy('name')->limit(self::LIMIT)->get()
            ->map(fn (EventTeamMember $m) => [
                'id' => $m->id, 'name' => $m->name, 'role' => Str::headline(str_replace('_', ' ', (string) $m->role)),
                'team' => $m->team?->name, 'ghat' => $m->team?->parent?->name, 'event_id' => $m->team?->event_id,
                'mobile' => $m->mobile, 'member_id' => $m->user?->profile?->member_id, 'linked' => $m->user_id !== null,
                'verified' => (bool) $m->user?->profile?->isVerified(),
                'photo_url' => ($pp = $m->user?->profile) && $pp->photo_path ? \App\Support\MediaUrl::make('media.photo', ['profile' => $pp->id], $pp?->photo_path, 30) : null,
            ])->unique(fn ($p) => $p['member_id'] ?? 'tm'.$p['id'])->values();

        // Members by name, member ID or college – everyone who signed up is a member.
        $out['members'] = MemberProfile::where('membership_status', MemberProfile::STATUS_APPROVED)
            ->where(fn ($w) => $mobile
                ? $w->whereHas('user', fn ($u) => $u->where('mobile', $mobile)->where('status', 'active'))
                : $w->where('full_name', 'like', $like)->orWhere('member_id', $q)->orWhere('institution', 'like', $like))
            ->with('orgUnit')->orderBy('full_name')->limit(self::LIMIT)->get()
            ->map(fn (MemberProfile $p) => [
                'member_id' => $p->member_id, 'username' => $p->username, 'name' => $p->full_name, 'verified' => $p->isVerified(), 'place' => $p->orgUnit?->name,
                'photo_url' => $p->photo_path ? \App\Support\MediaUrl::make('media.photo', ['profile' => $p->id], $p?->photo_path, 30) : null,
            ])->values();

        // Someone on the conference team shows once – under Volunteers – not again under Members.
        $onTeam = collect($out['people'])->pluck('member_id')->filter()->all();
        $out['members'] = collect($out['members'])->reject(fn ($m) => in_array($m['member_id'], $onTeam, true))->values();

        // Community posts this person can already see in their feed.
        $out['posts'] = Post::visibleTo($viewer)->whereNull('hidden_at')->whereNull('repost_of_id')
            ->where('body', 'like', $like)->with('author.profile')->latest('id')->limit(self::LIMIT)->get()
            ->map(fn (Post $p) => [
                'id' => $p->id, 'body' => Str::limit((string) $p->body, 160),
                'author' => $p->author?->profile?->full_name ?: $p->author?->name,
                'verified' => (bool) $p->author?->profile?->isVerified(),
                'at' => $p->created_at->toIso8601String(),
            ])->values();

        return $this->ok($out);
    }

    /** Public site settings the website reads at start: analytics ID and search-engine verification. */
    public function site()
    {
        $s = Setting::allValues();

        return $this->ok([
            'ga_id' => $s['analytics.ga_id'] ?? null,
            'google_verification' => $s['seo.google_verification'] ?? null,
            'bing_verification' => $s['seo.bing_verification'] ?? null,
            // Live / maintenance / coming soon, for the website and the app (admins still get in).
            'status' => \App\Http\Controllers\Api\V1\Admin\SiteStatusController::current(),
            // The pinned message at the top of the app and website (null when there is none).
            'announcement' => \App\Http\Controllers\Api\V1\Admin\AnnouncementController::current(),
            'theme' => \App\Http\Controllers\Api\V1\Admin\ThemeController::current(),
            'push' => \App\Services\Push::enabled(),
            // Parts of the app and website admin can switch off.
            'features' => ['journey' => \App\Support\Journey::enabled()],
            // Logo uploaded in admin (null = built-in emblem) and which home-screen icon the app uses.
            'brand' => \App\Http\Controllers\Api\V1\Admin\BrandingController::current(),
            // YouTube Live from admin: the app's Live button and the website's Live link; null hides them.
            'live' => \App\Http\Controllers\Api\V1\Admin\LiveController::current(),
            'photos' => \App\Http\Controllers\Api\V1\Admin\EventPhotosController::current(),
            // Store links: Play Store for Android, App Store for iPhone/iPad, both on computers.
            'apps' => \App\Http\Controllers\Api\V1\Admin\AppLinksController::current(),
            // The app switches Firebase Analytics on from these (no rebuild needed).
            'firebase' => empty($s['firebase.api_key']) || empty($s['firebase.project_id']) || empty($s['firebase.sender_id']) ? null : [
                'api_key' => $s['firebase.api_key'],
                'project_id' => $s['firebase.project_id'],
                'sender_id' => $s['firebase.sender_id'],
                'android_app_id' => $s['firebase.android_app_id'] ?? null,
                'ios_app_id' => $s['firebase.ios_app_id'] ?? null,
                'ios_api_key' => $s['firebase.ios_api_key'] ?? null,
                'measurement_id' => $s['analytics.ga_id'] ?? null,
            ],
        ]);
    }
}
