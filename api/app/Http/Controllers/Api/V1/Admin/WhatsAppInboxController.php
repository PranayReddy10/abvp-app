<?php

namespace App\Http\Controllers\Api\V1\Admin;

use App\Models\User;
use App\Models\WhatsAppCampaign;
use App\Models\WhatsAppChat;
use App\Models\WhatsAppChatMessage;
use App\Models\WhatsAppMessage;
use App\Services\SignInSettings;
use App\Services\WhatsAppInbox;
use App\Services\WhatsAppMessages;
use App\Support\ApiException;
use App\Support\Mobile;
use Illuminate\Http\Request;

/**
 * The WhatsApp inbox: what people write to the ABVP Connect WhatsApp number, and the admins'
 * replies. National admins who can send notifications only (the number belongs to everyone).
 * Free text inside 24 hours of their last message; an approved template after that.
 */
class WhatsAppInboxController extends WhatsAppCampaignController
{
    public function index(Request $request)
    {
        $this->authorizeInbox($request);
        $d = $request->validate(['q' => ['nullable', 'string', 'max:60'], 'filter' => ['nullable', 'in:all,unread'], 'page' => ['nullable', 'integer', 'min:1']]);
        $q = trim((string) ($d['q'] ?? ''));
        $digits = preg_replace('/\D/', '', $q);
        $chats = WhatsAppChat::with('user.profile')
            ->when(($d['filter'] ?? 'all') === 'unread', fn ($w) => $w->where('unread', '>', 0))
            ->when($q !== '', fn ($w) => $w->where(fn ($x) => $x->where('name', 'like', "%$q%")
                ->when($digits !== '', fn ($y) => $y->orWhere('mobile', 'like', "%$digits%"))
                ->orWhereHas('user.profile', fn ($p) => $p->where('full_name', 'like', "%$q%")->orWhere('member_id', 'like', "%$q%"))))
            ->orderByDesc('last_message_at')->paginate(40);

        return $this->ok([
            'ready' => SignInSettings::whatsappMessagingReady(),
            'receiving' => (bool) SignInSettings::whatsapp()['app_secret'],
            'keep_days' => WhatsAppInbox::KEEP_DAYS,
            'unread' => WhatsAppChat::where('unread', '>', 0)->count(),
            'chats' => $chats->getCollection()->map(fn (WhatsAppChat $c) => $this->chatRow($c))->values(),
            'more' => $chats->hasMorePages(),
        ]);
    }

    public function show(Request $request, WhatsAppChat $chat)
    {
        $this->authorizeInbox($request);
        $messages = $chat->messages()->with('sender.profile')->latest('id')->limit(300)->get()->reverse()->values();

        // Announcements this number was sent, so the admin sees what they are replying to.
        $sent = WhatsAppMessage::where('mobile', $chat->mobile)->whereNotNull('sent_at')
            ->where('sent_at', '>=', now()->subDays(WhatsAppInbox::KEEP_DAYS))
            ->latest('id')->limit(20)->get();
        $campaigns = WhatsAppCampaign::whereIn('id', $sent->pluck('whatsapp_campaign_id'))->get()->keyBy('id');

        $rows = $messages->map(fn (WhatsAppChatMessage $m) => $this->messageRow($m))
            ->concat($sent->map(fn (WhatsAppMessage $m) => [
                'id' => 'a'.$m->id, 'direction' => 'out', 'type' => 'template', 'announcement' => true,
                'body' => $campaigns[$m->whatsapp_campaign_id]?->preview, 'status' => $m->status, 'error' => $m->error,
                'at' => $m->sent_at?->toIso8601String(), 'by' => null, 'media' => null,
            ]))
            ->sortBy('at')->values();

        if ($chat->unread > 0) {
            $last = $chat->messages()->where('direction', 'in')->latest('id')->value('wamid');
            $chat->update(['unread' => 0]);
            if ($last) {
                dispatch(fn () => WhatsAppInbox::markRead($last))->afterResponse();
            }
        }

        return $this->ok(['chat' => $this->chatRow($chat->fresh('user.profile')), 'messages' => $rows]);
    }

    /** A free-form reply, allowed for 24 hours after their last message. */
    public function reply(Request $request, WhatsAppChat $chat)
    {
        $this->authorizeInbox($request);
        $text = trim((string) $request->validate(['text' => ['required', 'string', 'max:4000']])['text']);
        if ($text === '') {
            throw new ApiException('EMPTY', 'Type a reply.', 422);
        }
        if (! $chat->windowOpen()) {
            throw new ApiException('WINDOW_CLOSED', 'More than 24 hours since their last message: WhatsApp only allows an approved template now.', 422);
        }
        try {
            $wamid = WhatsAppInbox::sendText($chat->mobile, $text);
        } catch (\Throwable $e) {
            throw new ApiException('WHATSAPP_FAILED', 'WhatsApp refused it: '.str($e->getMessage())->limit(250), 422);
        }

        return $this->ok($this->saveOut($chat, 'text', $text, $wamid, $request->user()));
    }

    /** An approved template: the only way to write after 24 hours. */
    public function template(Request $request, WhatsAppChat $chat)
    {
        $this->authorizeInbox($request);
        $d = $this->validatedMessage($request);
        $tpl = WhatsAppMessages::template($d['template'], $d['language']);
        $person = WhatsAppMessages::person($chat->user()->with('profile')->first(), ['name' => (string) $chat->name]);
        try {
            $wamid = WhatsAppMessages::send($chat->mobile, $tpl, WhatsAppMessages::components($tpl, $d['values'], $person, $d['header_url']));
        } catch (\Throwable $e) {
            throw new ApiException('WHATSAPP_FAILED', 'WhatsApp refused it: '.str($e->getMessage())->limit(250), 422);
        }

        return $this->ok($this->saveOut($chat, 'template', WhatsAppMessages::render($tpl, $d['values'], $person), $wamid, $request->user()));
    }

    /** Start a chat with a number (members or anyone) by sending a template. */
    public function start(Request $request)
    {
        $this->authorizeInbox($request);
        $mobile = Mobile::normalize((string) $request->validate(['mobile' => ['required', 'string', 'max:20']])['mobile'])
            ?? throw new ApiException('BAD_MOBILE', 'Type a 10-digit mobile number.', 422);
        $chat = WhatsAppChat::firstOrCreate(['mobile' => $mobile], ['user_id' => User::where('mobile', $mobile)->value('id')]);

        try {
            return $this->template($request, $chat);
        } finally {
            if (! $chat->messages()->exists()) {
                $chat->delete(); // the template failed: no empty chat left behind
            }
        }
    }

    /**
     * Why replies might not arrive: the settings, when Meta last called the webhook (and whether it
     * was refused), and whether the WhatsApp Business Account sends its events to the app at all.
     */
    public function health(Request $request)
    {
        $this->authorizeInbox($request);
        $w = SignInSettings::whatsapp();
        $seen = fn (string $k) => \Illuminate\Support\Facades\Cache::get('whatsapp.webhook.'.$k);

        $apps = null;
        $appsError = null;
        if ($w['token'] && $w['waba_id']) {
            try {
                $r = \Illuminate\Support\Facades\Http::timeout(15)->withToken($w['token'])->acceptJson()
                    ->get(WhatsAppMessages::url(rawurlencode($w['waba_id']).'/subscribed_apps'));
                if ($r->successful()) {
                    $apps = collect($r->json('data', []))->map(fn ($a) => $a['whatsapp_business_api_data']['name'] ?? $a['name'] ?? 'App')->values();
                } else {
                    $appsError = str((string) ($r->json('error.message') ?: 'HTTP '.$r->status()))->limit(200)->toString();
                }
            } catch (\Throwable $e) {
                $appsError = 'Could not reach Meta.';
            }
        }

        return $this->ok([
            'callback_url' => rtrim((string) config('app.url'), '/').'/api/v1/webhooks/whatsapp',
            'token_set' => (bool) $w['token'], 'waba_set' => (bool) $w['waba_id'],
            'app_secret_set' => (bool) $w['app_secret'], 'verify_token_set' => (bool) $w['webhook_token'],
            'subscribed_apps' => $apps, 'subscribed_error' => $appsError,
            'last_call' => $seen('any'), 'last_ok' => $seen('ok'), 'last_message' => $seen('message'),
            'last_bad_signature' => $seen('bad_signature'), 'last_unsigned' => $seen('unsigned'), 'last_no_secret' => $seen('no_secret'),
        ]);
    }

    /** Tells Meta to send this WhatsApp Business Account's messages to the app's webhook. */
    public function subscribe(Request $request)
    {
        $this->authorizeInbox($request);
        $w = SignInSettings::whatsapp();
        if (! $w['token'] || ! $w['waba_id']) {
            throw new ApiException('NOT_SET_UP', 'Add the WhatsApp Business Account ID and token first.', 422);
        }
        $r = \Illuminate\Support\Facades\Http::timeout(15)->withToken($w['token'])->acceptJson()
            ->post(WhatsAppMessages::url(rawurlencode($w['waba_id']).'/subscribed_apps'));
        if (! $r->successful() || ! $r->json('success')) {
            throw new ApiException('WHATSAPP_FAILED', 'Meta refused it: '.str((string) ($r->json('error.message') ?: 'HTTP '.$r->status()))->limit(250), 422);
        }

        return $this->ok(['subscribed' => true]);
    }

    /** Usage: Meta's numbers (all messages, cost by category, the number's limits) and ours. */
    public function insights(Request $request)
    {
        $this->authorizeInbox($request);
        $d = $request->validate(['days' => ['nullable', 'in:1,7,30,90'], 'fresh' => ['nullable', 'boolean']]);

        return $this->ok(\App\Services\WhatsAppInsights::get((int) ($d['days'] ?? 30), $request->boolean('fresh')));
    }

    public function destroy(Request $request, WhatsAppChat $chat)
    {
        $this->authorizeInbox($request);
        WhatsAppInbox::forget($chat);

        return $this->ok(['deleted' => true]);
    }

    /** Saved photos and files on the server's own disk (Spaces files use Spaces' own private links). */
    public function media(Request $request, WhatsAppChatMessage $message)
    {
        abort_unless($message->media_path && ($disk = \App\Services\MediaStorage::read($message->media_path)) && \App\Services\MediaStorage::isLocal($disk), 404);

        return response()->file($disk->path($message->media_path), ['Cache-Control' => 'private, max-age=1800']);
    }

    private function saveOut(WhatsAppChat $chat, string $type, string $body, string $wamid, User $admin): array
    {
        $m = $chat->messages()->create(['direction' => 'out', 'type' => $type, 'body' => $body, 'wamid' => $wamid, 'status' => 'sent', 'sent_by' => $admin->id, 'created_at' => now()]);
        $chat->update(['last_preview' => str('You: '.$body)->limit(190), 'last_message_at' => now()]);

        return ['message' => $this->messageRow($m->load('sender.profile')), 'chat' => $this->chatRow($chat->fresh('user.profile'))];
    }

    private function authorizeInbox(Request $request): void
    {
        $this->authorizeIn('notifications.send');
        if ($this->scopes($request->user())->isNotEmpty()) {
            throw new ApiException('FORBIDDEN_SCOPE', 'Only national admins can open the WhatsApp inbox.', 403);
        }
    }

    private function chatRow(WhatsAppChat $c): array
    {
        $p = $c->user?->profile;

        return [
            'id' => $c->id, 'mobile' => $c->mobile, 'name' => $c->name,
            'member' => $c->user ? ['user_id' => $c->user_id, 'name' => $p?->full_name ?: $c->user->name, 'member_id' => $p?->member_id, 'prant' => $c->user->prant] : null,
            'preview' => $c->last_preview, 'unread' => $c->unread,
            'last_at' => $c->last_message_at?->toIso8601String(),
            'window_open' => $c->windowOpen(), 'window_ends_at' => $c->windowEndsAt()?->toIso8601String(),
        ];
    }

    private function messageRow(WhatsAppChatMessage $m): array
    {
        return [
            'id' => $m->id, 'direction' => $m->direction, 'type' => $m->type, 'body' => $m->body,
            'status' => $m->status, 'error' => $m->error, 'at' => $m->created_at?->toIso8601String(),
            'by' => $m->sender ? ($m->sender->profile?->full_name ?: $m->sender->name) : null,
            'media' => $m->media_path ? ['url' => WhatsAppInbox::mediaUrl($m), 'mime' => $m->media_mime, 'name' => $m->media_name]
                : ($m->media_id ? ['url' => null, 'mime' => $m->media_mime, 'name' => $m->media_name, 'pending' => true] : null),
        ];
    }
}
