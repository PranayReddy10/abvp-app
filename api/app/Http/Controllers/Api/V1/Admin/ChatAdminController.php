<?php

namespace App\Http\Controllers\Api\V1\Admin;

use App\Http\Controllers\Api\V1\ChatController;
use App\Http\Controllers\Controller;
use App\Models\ChatAnnouncement;
use App\Models\ChatMessage;
use App\Models\DeviceToken;
use App\Models\Setting;
use App\Models\User;
use App\Services\Push;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;

/**
 * Chat for admins: turn it on or off, and review messages members reported.
 * Admins never browse chats – they see a reported message with at most the 5 before it,
 * so they can judge it in context. Top admins only (permission chat.reports).
 */
class ChatAdminController extends Controller
{
    public function settings()
    {
        $this->authorizeIn('chat.reports');

        return $this->ok([
            'enabled' => ChatController::enabled(),
            'chats' => DB::table('chats')->whereNotNull('last_message_id')->count(),
            'messages_today' => DB::table('chat_messages')->where('created_at', '>=', now()->startOfDay())->count(),
            'pending_reports' => DB::table('chat_reports')->whereNull('reviewed_at')->count(),
        ]);
    }

    public function update(Request $request)
    {
        $this->authorizeIn('chat.reports');
        $data = $request->validate(['enabled' => ['required', 'boolean']]);
        Setting::putMany(['chat.enabled' => $data['enabled'] ? '1' : '0'], $request->user()->id);

        return $this->settings();
    }

    public function reports(Request $request)
    {
        $this->authorizeIn('chat.reports');
        $done = $request->query('status') === 'reviewed';
        $rows = DB::table('chat_reports')->when($done, fn ($q) => $q->whereNotNull('reviewed_at'), fn ($q) => $q->whereNull('reviewed_at'))
            ->orderByDesc('created_at')->limit(100)->get();
        $msgs = ChatMessage::whereIn('id', $rows->pluck('message_id'))->get()->keyBy('id');
        $users = User::with('profile')->whereIn('id', $rows->pluck('reporter_id')->merge($msgs->pluck('sender_id')))->get()->keyBy('id');
        $who = fn ($id) => isset($users[$id]) ? [
            'id' => $id,
            'name' => $users[$id]->profile?->full_name ?: $users[$id]->name,
            'member_id' => $users[$id]->profile?->member_id,
        ] : null;

        return $this->ok($rows->map(function ($r) use ($msgs, $who) {
            $m = $msgs[$r->message_id] ?? null;
            $context = $m ? ChatMessage::where('chat_id', $m->chat_id)->where('id', '<', $m->id)->orderByDesc('id')->limit(5)->get()->reverse()->values() : collect();

            return [
                'id' => $r->id,
                'reason' => ChatController::REPORT_REASONS[$r->reason] ?? $r->reason,
                'note' => $r->note,
                'reported_at' => \Illuminate\Support\Carbon::parse($r->created_at)->toIso8601String(),
                'reviewed_at' => $r->reviewed_at ? \Illuminate\Support\Carbon::parse($r->reviewed_at)->toIso8601String() : null,
                'reporter' => $who($r->reporter_id),
                'sender' => $m ? $who($m->sender_id) : null,
                'message' => $m ? ['text' => $m->deleted_at ? null : $m->body, 'deleted' => $m->deleted_at !== null, 'shared_post_id' => $m->post_id, 'at' => $m->created_at?->toIso8601String()] : null,
                'context' => $context->map(fn ($c) => [
                    'from' => $c->sender_id === $m->sender_id ? 'sender' : 'reporter',
                    'text' => $c->deleted_at ? null : ($c->body ?? ($c->post_id ? '[shared a post]' : '[shared a profile]')),
                    'at' => $c->created_at?->toIso8601String(),
                ]),
            ];
        })->values());
    }

    public function review(Request $request, int $id)
    {
        $this->authorizeIn('chat.reports');
        DB::table('chat_reports')->where('id', $id)->update(['reviewed_at' => now(), 'reviewed_by' => $request->user()->id]);

        return $this->ok(['reviewed' => true]);
    }

    /** The official ABVP Connect chat: what was sent, and how many members have seen each. */
    public function announcements()
    {
        $this->authorizeIn('chat.reports');
        $rows = ChatAnnouncement::with('sender.profile')->latest('id')->limit(50)->get();

        return $this->ok([
            'members' => User::whereHas('profile', fn ($q) => $q->whereNotNull('member_id'))->count(),
            'push_on' => Push::enabled(),
            'items' => $rows->map(fn (ChatAnnouncement $a) => $a->toApp() + [
                'sent_by' => $a->sender?->profile?->full_name ?? $a->sender?->name,
                'seen' => User::where('official_read_id', '>=', $a->id)->count(),
                'notified' => $a->notified,
                'pushed' => $a->pushed,
            ]),
        ]);
    }

    /** Send a message to everyone in the official chat; members cannot reply. */
    public function announce(Request $request)
    {
        $this->authorizeIn('chat.reports');
        $data = $request->validate([
            'body' => ['required', 'string', 'max:2000'],
            'link_url' => ['nullable', 'url:https', 'max:500'],
            'link_label' => ['nullable', 'string', 'max:40'],
            'notify' => ['boolean'],
            'image' => ['nullable', 'file', 'mimes:jpg,jpeg,png,webp', 'max:8192'],
        ]);
        $a = ChatAnnouncement::create([
            'body' => trim($data['body']),
            'link_url' => $data['link_url'] ?? null,
            'link_label' => filled($data['link_url'] ?? null) ? (trim((string) ($data['link_label'] ?? '')) ?: null) : null,
            'sent_by' => $request->user()->id,
            'notified' => (bool) ($data['notify'] ?? false),
        ]);
        if ($file = $request->file('image')) {
            $path = $file->storeAs('chat-updates/'.now()->format('Y-m'), \Illuminate\Support\Str::random(24).'.'.$file->extension(),
                ['disk' => config('abvp.media_disk'), 'visibility' => 'private']);
            // A phone-size copy, so it opens quickly in the chat and the notification.
            $small = \App\Support\Thumbnail::make($path);
            $a->update(['image_path' => $small ?: $path]);
        }

        // Phones are told after the answer, so the admin is not kept waiting.
        if ($a->notified && Push::enabled() && ! app()->runningUnitTests()) {
            app()->terminating(function () use ($a) {
                @set_time_limit(0);
                ignore_user_abort(true);
                $ids = DeviceToken::query()->distinct()->pluck('user_id')->all();
                $r = Push::send($ids, 'ABVP Connect', \Illuminate\Support\Str::limit($a->body, 140), ['type' => 'official_chat', 'announcement_id' => (string) $a->id] + array_filter(['image' => $a->imageUrl()]));
                $a->update(['pushed' => $r['sent']]);
            });
        }

        return $this->ok($a->toApp(), 201);
    }

    /** An update's picture. Anyone with the link may see it, like a notification picture. */
    public function image(ChatAnnouncement $announcement)
    {
        $disk = $announcement->image_path ? \App\Services\MediaStorage::read($announcement->image_path) : null;
        abort_unless($disk !== null, 404);
        if (! \App\Services\MediaStorage::isLocal($disk)) {
            return redirect()->away($disk->temporaryUrl($announcement->image_path, now()->addHours(6)));
        }

        return response()->file($disk->path($announcement->image_path), ['Cache-Control' => 'public, max-age=86400']);
    }

    /** Delete a message from the official chat for everyone. */
    public function unannounce(int $id)
    {
        $this->authorizeIn('chat.reports');
        $a = ChatAnnouncement::find($id);
        if ($a?->image_path && ($disk = \App\Services\MediaStorage::read($a->image_path))) {
            rescue(fn () => $disk->delete($a->image_path), report: false);
        }
        $a?->delete();

        return $this->ok(['deleted' => true]);
    }
}
