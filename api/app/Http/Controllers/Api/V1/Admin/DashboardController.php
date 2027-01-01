<?php

namespace App\Http\Controllers\Api\V1\Admin;

use App\Http\Controllers\Controller;
use App\Models\ApplicationEvent;
use App\Models\MemberProfile;
use App\Models\MembershipApplication as Application;
use App\Models\OrgUnit;
use App\Models\Post;
use App\Services\AccessControl;
use Illuminate\Http\Request;

class DashboardController extends Controller
{
    public function __invoke(Request $request, AccessControl $access)
    {
        $user = $request->user();
        $this->authorizeIn('admin.access');

        $scope = $access->primaryScope($user);
        $apps = fn () => $access->scopeQuery(Application::query(), $user, 'members.view');
        $members = fn () => $access->scopeQuery(MemberProfile::query(), $user, 'members.view');

        $pending = $apps()->where('status', Application::SUBMITTED);

        // Pending applications grouped by the child units directly under the scope.
        $byUnit = collect();
        if ($scope) {
            $children = OrgUnit::where('parent_id', $scope->id)->get();
            $byUnit = $children->map(fn (OrgUnit $c) => [
                'org_unit' => ['id' => $c->id, 'name' => $c->name],
                'pending' => $apps()->where('status', Application::SUBMITTED)
                    ->whereIn('org_unit_id', OrgUnit::within($c)->select('id'))->count(),
            ])->filter(fn ($r) => $r['pending'] > 0)->sortByDesc('pending')->take(8)->values();
        }

        $recent = ApplicationEvent::whereIn('membership_application_id', $apps()->select('id'))
            ->whereIn('action', ['approved', 'returned', 'rejected'])
            ->with('actor.profile')
            ->latest('id')->limit(8)->get()
            ->map(fn ($e) => [
                'action' => $e->action,
                'actor' => $e->actor?->profile?->full_name ?: $e->actor?->name,
                'at' => $e->created_at?->toIso8601String(),
            ]);

        return $this->ok([
            'scope' => $scope ? ['id' => $scope->id, 'name' => $scope->name, 'type' => $scope->type, 'label' => $scope->label() ?: $scope->name] : null,
            'approved_members' => $members()->where('membership_status', MemberProfile::STATUS_APPROVED)->count(),
            // Accounts in this admin's area active in the last 10 minutes (same rule as Members).
            'active_now' => rescue(fn () => app(MemberController::class)->accountsQuery($request, ['status' => 'active_now'])->reorder()->count(), 0, false),
            'approved_this_month' => $members()->where('membership_status', MemberProfile::STATUS_APPROVED)->where('approved_at', '>=', now()->startOfMonth())->count(),
            'pending_applications' => (clone $pending)->count(),
            'pending_over_7_days' => (clone $pending)->where('submitted_at', '<', now()->subDays(7))->count(),
            'returned_for_correction' => $apps()->where('status', Application::MORE_INFO)->count(),
            'decided_today' => $apps()->whereIn('status', [Application::APPROVED, Application::REJECTED, Application::MORE_INFO])->where('decided_at', '>=', now()->startOfDay())->count(),
            'pending_by_unit' => $byUnit,
            'recent_decisions' => $recent,
            'reported_posts' => $access->can($user, 'feed.moderate')
                ? Post::whereIn('user_id', $access->scopeQuery(MemberProfile::query(), $user, 'feed.moderate')->select('user_id'))
                    ->reportsToReview()->count()
                : 0,
            // Posts waiting for an admin's approval (Community → Waiting for approval).
            'pending_posts' => $access->can($user, 'feed.moderate') && Post::canHoldForApproval()
                ? Post::whereIn('user_id', $access->scopeQuery(MemberProfile::query(), $user, 'feed.moderate')->select('user_id'))
                    ->whereNotNull('pending_at')->whereNotNull('hidden_at')->count()
                : 0,
            // Paid promotions waiting for an admin's check (Promotions page).
            'pending_sangathan' => \App\Http\Controllers\Api\V1\Admin\SangathanController::pendingRequests($user),
            'pending_chat_reports' => $access->can($user, 'chat.reports') ? \Illuminate\Support\Facades\DB::table('chat_reports')->whereNull('reviewed_at')->count() : 0,
            'pending_promotions' => $access->can($user, 'settings.manage') ? \App\Models\Ad::where('review_status', 'in_review')->count() : 0,
            // Newest approved members in this admin's area.
            'new_members' => $members()->where('membership_status', MemberProfile::STATUS_APPROVED)->with('orgUnit')
                ->latest('approved_at')->take(6)->get()
                ->map(fn (MemberProfile $m) => [
                    'user_id' => $m->user_id,
                    'name' => $m->full_name,
                    'username' => $m->username,
                    'member_id' => $m->member_id,
                    'place' => $m->orgUnit?->name,
                    'at' => $m->approved_at?->toIso8601String(),
                    'photo_url' => $m->photo_path ? \App\Support\MediaUrl::make('media.photo', ['profile' => $m->id], $m->photo_path, 60) : null,
                ])->values(),
            // Published events that have not ended yet.
            'upcoming_events' => \App\Models\Event::where('status', 'published')
                ->where(fn ($q) => $q->where('ends_at', '>=', now())->orWhere(fn ($q) => $q->whereNull('ends_at')->where('starts_at', '>=', now()->startOfDay())))
                ->orderBy('starts_at')->take(4)->get()
                ->map(fn ($e) => [
                    'id' => $e->id,
                    'title' => $e->title,
                    'venue' => $e->venue,
                    'starts_at' => $e->starts_at?->toIso8601String(),
                    'ends_at' => $e->ends_at?->toIso8601String(),
                    'registered' => rescue(fn () => $e->seatsTaken(), 0, false),
                    'live' => $e->starts_at?->isPast() ?? false,
                ])->values(),
            'announcement' => AnnouncementController::current(),
            // WhatsApp inbox chats with unread messages (national admins who send notifications).
            'whatsapp_unread' => $access->grants($user, 'notifications.send')->map->orgUnit->filter()->contains(fn ($u) => $u->type === 'national' || $u->parent_id === null)
                ? rescue(fn () => \App\Models\WhatsAppChat::where('unread', '>', 0)->count(), 0, false)
                : null, // null: this admin has no WhatsApp inbox
            // Help desk tickets still to do (new or in progress) in events this admin coordinates.
            'open_help' => $access->can($user, 'events.manage')
                ? rescue(function () use ($user) {
                    $events = app(\App\Services\EventService::class);
                    $ids = \App\Models\Event::with('orgUnit')->get()->filter(fn ($e) => $events->canCoordinate($user, $e))->pluck('id');

                    return \App\Models\HelpRequest::whereIn('event_id', $ids)->whereIn('status', ['open', 'in_progress'])->count();
                }, 0, false)
                : 0,
        ]);
    }
}
