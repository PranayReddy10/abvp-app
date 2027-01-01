<?php

namespace App\Http\Controllers\Api\V1\Admin;

use App\Http\Controllers\Api\V1\ChatController;
use App\Http\Controllers\Controller;
use App\Models\ChatMessage;
use App\Models\Setting;
use App\Models\User;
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
}
