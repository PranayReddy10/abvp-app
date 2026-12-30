<?php

namespace App\Http\Controllers\Api\V1;

use App\Http\Controllers\Controller;
use App\Http\Resources\ResponsibilityResource;
use App\Models\MemberProfile;
use App\Models\User;
use App\Services\AccessControl;
use App\Services\QrToken;
use App\Http\Controllers\Api\V1\FeedController;
use App\Support\ApiException;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\URL;

class DirectoryController extends Controller
{
    /** A member's profile as another member sees it, filtered by their privacy choices. */
    public function show(Request $request, string $memberId, AccessControl $access)
    {
        $viewer = $request->user();
        $isAdmin = $access->can($viewer, 'members.view');

        // Invited guests (dignitaries) only see their invitation, not the directory.
        if (! $isAdmin && ! $viewer->isApprovedMember() && \App\Models\EventRegistration::where('user_id', $viewer->id)->where('kind', 'guest')->exists()
            && ! \App\Models\EventRegistration::where('user_id', $viewer->id)->where('kind', '!=', 'guest')->exists()) {
            throw new ApiException('NOT_A_MEMBER', 'Profiles are not available for invited guests.', 403);
        }
        // Everyone signed in can open a profile (the community and the conference team are open to
        // all); details marked "All members" stay hidden from people who are not approved members.
        $profile = MemberProfile::whereKey(MemberProfile::findByHandle($memberId)?->id ?? 0)
            ->whereHas('user', fn ($q) => $q->where('status', 'active'))
            ->with('orgUnit', 'user.vibhags', 'user.responsibilities.orgUnit', 'user.responsibilities.vibhag')
            ->firstOrFail();

        return $this->ok($this->publicView($profile, $viewer, $isAdmin));
    }

    /**
     * Find members to contact or call. Approved members only; phone numbers never appear here.
     * office_bearers=1 limits to people holding a current dayitva.
     */
    public function search(Request $request, AccessControl $access)
    {
        $request->validate([
            'q' => ['nullable', 'string', 'max:60'],
            'vibhag_id' => ['nullable', 'integer'],
            'org_unit_id' => ['nullable', 'integer'],
            'office_bearers' => ['nullable', 'boolean'],
        ]);
        $viewer = $request->user();
        if (! $viewer->isApprovedMember() && ! $access->can($viewer, 'members.view')) {
            throw new ApiException('NOT_A_MEMBER', 'The directory is for approved members.', 403);
        }

        $query = MemberProfile::where('membership_status', MemberProfile::STATUS_APPROVED)
            ->where('user_id', '!=', $viewer->id)
            ->with('orgUnit', 'user.responsibilities')
            // Blue-tick members first.
            ->orderByRaw('verified_at is null')
            ->orderBy('full_name');

        if ($q = $request->input('q')) {
            $query->where(fn ($w) => $w->where('full_name', 'like', "%$q%")->orWhere('member_id', $q)->orWhere('institution', 'like', "%$q%"));
        }
        if ($request->filled('vibhag_id')) {
            $query->whereIn('user_id', fn ($s) => $s->select('user_id')->from('member_vibhag')->where('vibhag_id', $request->integer('vibhag_id')));
        }
        if ($request->filled('org_unit_id') && ($unit = \App\Models\OrgUnit::find($request->integer('org_unit_id')))) {
            $query->whereIn('org_unit_id', \App\Models\OrgUnit::within($unit)->select('id'));
        }
        if ($request->boolean('office_bearers')) {
            $query->whereIn('user_id', fn ($s) => $s->select('user_id')->from('responsibilities')->whereNull('ends_on'));
        }

        $page = $query->paginate(30);

        return $this->ok($page->getCollection()->map(fn (MemberProfile $p) => [
            'member_id' => $p->member_id,
            'username' => $p->username,
            'full_name' => $p->full_name,
            'verified' => $p->isVerified(),
            'place' => $p->orgUnit?->name,
            'roles' => $p->user->responsibilities->whereNull('ends_on')->map(fn ($r) => $r->title)->values(),
            'photo_url' => $p->photo_path ? \App\Support\MediaUrl::make('media.photo', ['profile' => $p->id], $p?->photo_path, 30) : null,
            'allow_calls' => $p->allowsCalls(),
        ]), meta: ['page' => $page->currentPage(), 'last_page' => $page->lastPage()]);
    }

    /** Scanner check: who does this pass belong to? */
    public function verifyQr(Request $request, QrToken $qr)
    {
        $request->validate(['token' => ['required', 'string', 'max:200']]);
        $this->authorizeIn('members.view');

        $profile = $qr->resolve($request->input('token'));

        if (! $profile) {
            throw new ApiException('QR_INVALID', 'This pass is not valid today. Ask the member to refresh it.', 422);
        }

        return $this->ok([
            'member_id' => $profile->member_id,
            'username' => $profile->username,
            'full_name' => $profile->full_name,
            'verified' => $profile->isVerified(),
            'membership_status' => $profile->membership_status,
            'org_unit' => $profile->orgUnit?->label(),
            'photo_url' => $profile->photo_path ? \App\Support\MediaUrl::make('media.photo', ['profile' => $profile->id], $profile?->photo_path, 10) : null,
        ]);
    }

    private function publicView(MemberProfile $p, User $viewer, bool $isAdmin): array
    {
        $viewerProfile = $viewer->profile;
        $isOfficeBearer = $isAdmin || $viewer->responsibilities()->whereNull('ends_on')->exists();
        $workContact = $viewer->id !== $p->user_id && app(\App\Services\ContactPolicy::class)->canSeePhone($viewer, $p->user);
        // Conference team numbers are shared in the team tree while that event runs (+1 day after).
        $onTeam = rescue(fn () => \App\Models\EventTeamMember::where('user_id', $p->user_id)->whereNotNull('mobile')
            ->whereHas('team.event', fn ($q) => $q->where(fn ($w) => $w->whereNull('ends_at')->orWhere('ends_at', '>=', now()->subDay())))
            ->exists(), false, false);

        $canSee = function (string $field) use ($p, $viewer, $viewerProfile, $isOfficeBearer) {
            if ($viewer->id === $p->user_id) {
                return true;
            }

            return match ($p->privacyFor($field)) {
                'members' => $viewer->isApprovedMember() || $isOfficeBearer,
                'my_unit' => $isOfficeBearer || ($viewerProfile && $viewerProfile->org_unit_id === $p->org_unit_id),
                'office_bearers' => $isOfficeBearer,
                default => false,
            };
        };

        return [
            'member_id' => $p->member_id,
            'username' => $p->username,
            'full_name' => $p->full_name,
            'verified' => $p->isVerified(),
            'photo_url' => $p->photo_path ? \App\Support\MediaUrl::make('media.photo', ['profile' => $p->id], $p?->photo_path, 30) : null,
            'org_unit' => $p->orgUnit?->label(),
            'bio' => $p->bio,
            'promo_tag' => \App\Services\Promotions::activeTag($p->user_id),
            'languages' => $p->languages ?? [],
            'skills' => $p->skills ?? [],
            'links' => $p->links ?? [],
            'socials' => \App\Support\SocialHandle::present($p->instagram, $p->facebook),
            'journey_summary' => \App\Support\Journey::summary($p->journey),
            // Sangathan dayitva, shown to everyone who can open this profile.
            'dayitva' => \App\Services\Sangathan::badges($p->user_id),
            'vibhags' => $p->user->vibhags->pluck('name')->values(),
            'responsibilities' => ResponsibilityResource::collection($p->user->responsibilities),
            'institution' => $canSee('institution') ? $p->institution : null,
            'course' => $canSee('institution') ? $p->course : null,
            'email' => $canSee('email') ? $p->user->email : null,
            // Phone: their own privacy choice, or because you work together at a current event.
            'mobile' => $canSee('mobile') || $workContact || $onTeam ? $p->user->mobile : null,
            // Only for real event teammates, not for admins who may see every number in their area.
            'works_with_you' => $workContact && app(\App\Services\ContactPolicy::class)->workTogether($viewer, $p->user),
            'social' => FeedController::counts($p->user, $viewer),
            'date_of_birth' => $canSee('date_of_birth') ? $p->date_of_birth?->toDateString() : null,
            // Video call button: only for people who turned calls on in their settings.
            'allow_calls' => $p->allowsCalls(),
        ] + ($p->showsActivity() ? self::activity($p->user) : ['last_active_at' => null, 'active_now' => false]);
    }

    /** Last sign-in or use of the app/website; "active now" within the last 10 minutes. */
    public static function activity(User $u): array
    {
        $last = collect([$u->last_login_at, $u->last_seen_at])->filter()->max();

        return [
            'last_active_at' => $last?->toIso8601String(),
            'active_now' => $last !== null && $last->gte(now()->subMinutes(10)),
        ];
    }
}
