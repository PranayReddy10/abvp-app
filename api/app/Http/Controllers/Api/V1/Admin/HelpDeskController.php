<?php

namespace App\Http\Controllers\Api\V1\Admin;

use App\Http\Controllers\Controller;
use App\Http\Controllers\Api\V1\OperationsController as MemberOps;
use App\Models\AppNotification;
use App\Models\Event;
use App\Models\EventRegistration;
use App\Models\HelpRequest;
use App\Models\User;
use App\Services\EventService;
use App\Support\ApiException;
use Illuminate\Http\Request;
use Illuminate\Support\Collection;
use Illuminate\Support\Str;

/**
 * The help desk across every event the admin coordinates: one inbox of tickets, each with the
 * person who raised it and their earlier tickets.
 */
class HelpDeskController extends Controller
{
    public function __construct(private EventService $events) {}

    public function index(Request $request)
    {
        $data = $request->validate([
            'status' => ['nullable', 'in:active,open,in_progress,resolved,all'],
            'event_id' => ['nullable', 'integer'],
            'category' => ['nullable', 'string', 'max:20'],
            'q' => ['nullable', 'string', 'max:80'],
        ]);
        $events = $this->myEvents($request->user());
        $ids = $events->pluck('id');
        if (! empty($data['event_id'])) {
            $ids = $ids->intersect([(int) $data['event_id']])->values();
        }

        $base = HelpRequest::whereIn('event_id', $ids)
            ->when($data['category'] ?? null, fn ($q, $c) => $q->where('category', $c))
            ->when(trim((string) ($data['q'] ?? '')), function ($q, $term) {
                $digits = (int) preg_replace('/\D/', '', $term);
                $like = '%'.$term.'%';
                $q->where(function ($w) use ($like, $digits, $term) {
                    $w->where('message', 'like', $like)->orWhere('guest_name', 'like', $like)->orWhere('guest_mobile', 'like', $like)
                        ->orWhereHas('raiser', fn ($u) => $u->where('mobile', 'like', $like)->orWhere('name', 'like', $like)
                            ->orWhereHas('profile', fn ($p) => $p->where('full_name', 'like', $like)->orWhere('member_id', 'like', $like)));
                    if ($digits > 0 && preg_match('/^\s*(hd)?[\s#-]*\d+\s*$/i', $term)) {
                        $w->orWhere('id', $digits);
                    }
                });
            });

        $counts = (clone $base)->selectRaw('status, count(*) as n')->groupBy('status')->pluck('n', 'status');
        $status = $data['status'] ?? 'active';
        $rows = (clone $base)
            ->when($status === 'active', fn ($q) => $q->whereIn('status', ['open', 'in_progress']))
            ->when(in_array($status, ['open', 'in_progress', 'resolved'], true), fn ($q) => $q->where('status', $status))
            ->with('raiser.profile', 'event', 'handler.profile')->withCount('replies')
            ->orderByRaw("CASE status WHEN 'open' THEN 0 WHEN 'in_progress' THEN 1 ELSE 2 END")
            ->orderByRaw("CASE WHEN category = 'medical' AND status <> 'resolved' THEN 0 ELSE 1 END")
            ->latest('id')->limit(300)->get();
        $last = \App\Models\HelpReply::whereIn('id', \App\Models\HelpReply::whereIn('help_request_id', $rows->pluck('id'))->selectRaw('max(id)')->groupBy('help_request_id'))
            ->get()->keyBy('help_request_id');

        return $this->ok($rows->map(fn (HelpRequest $h) => [
            'id' => $h->id,
            'ticket_no' => MemberOps::ticketNo($h),
            'event' => ['id' => $h->event->id, 'title' => $h->event->title],
            'category' => $h->category,
            'category_label' => HelpRequest::CATEGORIES[$h->category] ?? $h->category,
            'status' => $h->status,
            'raised_by' => $h->raiser?->profile?->full_name ?: $h->raiser?->name ?: $h->guest_name,
            'photo_url' => $this->photo($h->raiser),
            'guest' => $h->raised_by === null,
            'last' => Str::limit($last[$h->id]?->body ?? $h->message, 120),
            'last_from_team' => isset($last[$h->id]) && $last[$h->id]->user_id !== null && $last[$h->id]->user_id !== $h->raised_by,
            'replies' => $h->replies_count,
            'handled_by' => $h->handler?->profile?->full_name ?: $h->handler?->name,
            'at' => $h->created_at->toIso8601String(),
            'updated_at' => ($last[$h->id]?->created_at ?? $h->created_at)->toIso8601String(),
            'waiting_minutes' => $h->status === 'resolved' ? null : (int) $h->created_at->diffInMinutes(now()),
        ]), meta: [
            'counts' => [
                'open' => (int) ($counts['open'] ?? 0),
                'in_progress' => (int) ($counts['in_progress'] ?? 0),
                'resolved' => (int) ($counts['resolved'] ?? 0),
            ],
            'events' => $events->map(fn ($e) => ['id' => $e->id, 'title' => $e->title])->values(),
            'categories' => collect(HelpRequest::CATEGORIES)->map(fn ($l, $k) => ['key' => $k, 'label' => $l])->values(),
        ]);
    }

    /** One ticket: the conversation, who raised it and their other tickets. */
    public function show(Request $request, HelpRequest $help)
    {
        $this->guard($request, $help);
        $help->load('replies.user.profile', 'raiser.profile.orgUnit', 'event', 'handler.profile');
        $u = $help->raiser;
        $p = $u?->profile;

        $history = HelpRequest::whereIn('event_id', $this->myEvents($request->user())->pluck('id'))
            ->where('id', '!=', $help->id)
            ->where(fn ($q) => $u
                ? $q->where('raised_by', $u->id)
                : $q->whereNotNull('guest_mobile')->where('guest_mobile', $help->guest_mobile))
            ->with('event')->latest('id')->limit(20)->get();

        $reg = $u ? EventRegistration::where('event_id', $help->event_id)->where('user_id', $u->id)->first() : null;

        return $this->ok(MemberOps::presentHelp($help, $request->user()->id) + [
            'handled_by' => $help->handler?->profile?->full_name ?: $help->handler?->name,
            'person' => [
                'user_id' => $u?->id,
                'name' => $p?->full_name ?: $u?->name ?: $help->guest_name,
                'member_id' => $p?->member_id,
                'verified' => (bool) $p?->isVerified(),
                'photo_url' => $this->photo($u),
                'mobile' => $u?->mobile ?? $help->guest_mobile,
                'email' => $u?->email ?? $help->guest_email,
                'place' => $p?->orgUnit?->name,
                'guest' => $u === null,
                'joined' => $u?->created_at?->toIso8601String(),
                'registration' => $reg ? ['status' => $reg->status] : null,
                'tickets_total' => $history->count() + 1,
            ],
            'history' => $history->map(fn (HelpRequest $h) => [
                'id' => $h->id,
                'ticket_no' => MemberOps::ticketNo($h),
                'category_label' => HelpRequest::CATEGORIES[$h->category] ?? $h->category,
                'status' => $h->status,
                'message' => Str::limit($h->message, 100),
                'event' => $h->event->title,
                'at' => $h->created_at->toIso8601String(),
            ]),
        ]);
    }

    public function update(Request $request, HelpRequest $help)
    {
        $this->guard($request, $help);
        $data = $request->validate(['status' => ['required', 'in:open,in_progress,resolved']]);
        $was = $help->status;
        $help->update([
            'status' => $data['status'],
            'handled_by' => $help->handled_by ?? $request->user()->id,
            'resolved_at' => $data['status'] === 'resolved' ? ($help->resolved_at ?? now()) : null,
        ]);
        if ($help->raised_by && $was !== $data['status'] && in_array($data['status'], ['resolved', 'open'], true)) {
            $no = MemberOps::ticketNo($help);
            $data['status'] === 'resolved'
                ? AppNotification::sendMany([$help->raised_by], 'help_resolved', "Ticket $no is closed", 'Open it in the app to reopen it if you still need help.', ['event_id' => $help->event_id, 'help_id' => $help->id])
                : AppNotification::sendMany([$help->raised_by], 'help_reply', "Ticket $no is open again", 'The help desk reopened your ticket.', ['event_id' => $help->event_id, 'help_id' => $help->id]);
        }

        return $this->ok(['status' => $help->status]);
    }

    /** @return Collection<int, Event> */
    private function myEvents(User $user): Collection
    {
        $events = Event::with('orgUnit')->latest('starts_at')->get()->filter(fn (Event $e) => $this->events->canCoordinate($user, $e))->values();
        if ($events->isEmpty()) {
            throw new ApiException('FORBIDDEN_SCOPE', 'Only event coordinators can open the help desk.', 403);
        }

        return $events;
    }

    private function guard(Request $request, HelpRequest $help): void
    {
        if (! $this->events->canCoordinate($request->user(), $help->event)) {
            throw new ApiException('FORBIDDEN_SCOPE', 'Only coordinators of this event can do this.', 403);
        }
    }

    private function photo(?User $u): ?string
    {
        $p = $u?->profile;

        return $p?->photo_path ? \App\Support\MediaUrl::make('media.photo', ['profile' => $p->id], $p->photo_path, 60) : null;
    }
}
