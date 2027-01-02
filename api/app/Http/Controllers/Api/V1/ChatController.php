<?php

namespace App\Http\Controllers\Api\V1;

use App\Http\Controllers\Controller;
use App\Models\Chat;
use App\Models\ChatAnnouncement;
use App\Models\ChatMessage;
use App\Models\MemberProfile;
use App\Models\Post;
use App\Models\Setting;
use App\Models\User;
use App\Support\ApiException;
use Illuminate\Database\UniqueConstraintViolationException;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;

/**
 * One-to-one text chat (like Instagram direct messages, no calls).
 *
 * Security:
 * - only the two people in a chat can list, read or send in it (checked on every request);
 * - message text is encrypted in the database (see ChatMessage);
 * - someone who doesn't follow you lands in Requests and can send at most 3 messages until
 *   you accept (replying accepts); blocked people cannot message either way;
 * - phone numbers are never included; shared posts are shown only if the reader may see them;
 * - admins cannot browse chats: only messages someone reported, in Admin → Reported chats.
 */
class ChatController extends Controller
{
    /** Messages a request may contain before the other person accepts. */
    public const REQUEST_LIMIT = 3;

    /** A message can be deleted for everyone within this many minutes. */
    public const UNSEND_MINUTES = 60;

    public const REPORT_REASONS = ['abuse' => 'Abusive or hateful', 'spam' => 'Spam', 'harassment' => 'Harassment or threats', 'private_info' => "Shares someone's private details", 'other' => 'Something else'];

    public static function enabled(): bool
    {
        return Setting::value('chat.enabled', '1') === '1';
    }

    /** Chats (box=inbox) or message requests (box=requests), newest first. */
    public function index(Request $request)
    {
        $me = $this->me($request);
        $box = $request->query('box') === 'requests' ? 'requests' : 'inbox';
        $rows = DB::table('chat_members as m')->join('chats as c', 'c.id', '=', 'm.chat_id')
            ->where('m.user_id', $me->id)->whereNull('m.hidden_at')
            ->whereColumn('c.last_message_id', '>', 'm.cleared_before_id')
            ->when($box === 'requests', fn ($q) => $q->whereNull('m.accepted_at'), fn ($q) => $q->whereNotNull('m.accepted_at'))
            ->when($request->query('before'), fn ($q, $b) => $q->where('c.last_message_at', '<', \Illuminate\Support\Carbon::parse($b)))
            ->orderByDesc('c.last_message_at')->limit(30)
            ->select('c.*', 'm.last_read_id', 'm.cleared_before_id', 'm.accepted_at', 'm.muted')->get();

        $chats = $rows->map(fn ($r) => (new Chat)->forceFill((array) $r));
        $list = $this->summaries($chats, $me, $rows->keyBy('id'));

        return $this->ok($list, 200, [
            'next_before' => $rows->count() === 30 ? \Illuminate\Support\Carbon::parse($rows->last()->last_message_at)->toIso8601String() : null,
        ] + $this->counts($me));
    }

    /** Badge numbers: chats with unread messages, and waiting requests. */
    public function unread(Request $request)
    {
        return $this->ok($this->counts($this->me($request)));
    }

    /**
     * The official ABVP Connect chat: updates from the admin panel, newest last.
     * One way only: there is no send endpoint for it.
     */
    public function official(Request $request)
    {
        $me = $this->me($request);
        $before = (int) $request->query('before', 0);
        $rows = ChatAnnouncement::query()
            ->when($before > 0, fn ($q) => $q->where('id', '<', $before))
            ->orderByDesc('id')->limit(30)->get();

        return $this->ok([
            'name' => 'ABVP Connect',
            'messages' => $rows->reverse()->values()->map->toApp(),
            'last_read_id' => (int) $me->official_read_id,
        ], 200, [
            'next_before' => $rows->count() === 30 ? $rows->last()->id : null,
            'official_unread' => $this->officialUnread($me),
        ]);
    }

    /** I have read the official chat up to this message. */
    public function officialRead(Request $request)
    {
        $me = $this->me($request);
        $id = (int) $request->validate(['id' => ['required', 'integer', 'min:1']])['id'];
        $id = min($id, (int) ChatAnnouncement::max('id'));
        if ($id > (int) $me->official_read_id) {
            $me->forceFill(['official_read_id' => $id])->save();
        }

        return $this->ok($this->counts($me));
    }

    /** Open (or start) the chat with a member. Nothing is sent until the first message. */
    public function start(Request $request)
    {
        $me = $this->me($request);
        $data = $request->validate(['member_id' => ['required', 'string', 'max:80']]);
        $other = MemberProfile::findByHandle($data['member_id'])?->user;
        if (! $other || $other->status !== 'active') {
            throw new ApiException('NOT_FOUND', 'This member was not found.', 404);
        }
        if ($other->id === $me->id) {
            throw new ApiException('SELF_CHAT', 'You cannot message yourself.');
        }
        if (FeedController::blockedBetween($me->id, $other->id)) {
            throw new ApiException('BLOCKED', 'You cannot message this person.', 403);
        }
        [$a, $b] = $me->id < $other->id ? [$me->id, $other->id] : [$other->id, $me->id];
        $chat = Chat::where('user_a_id', $a)->where('user_b_id', $b)->first();
        if (! $chat) {
            try {
                $chat = DB::transaction(function () use ($a, $b, $me, $other) {
                    $chat = Chat::create(['user_a_id' => $a, 'user_b_id' => $b]);
                    // If they follow me, my messages go straight to their chats; otherwise to Requests.
                    $theyFollowMe = DB::table('follows')->where('follower_id', $other->id)->where('followee_id', $me->id)->exists();
                    DB::table('chat_members')->insert([
                        ['chat_id' => $chat->id, 'user_id' => $me->id, 'accepted_at' => now()],
                        ['chat_id' => $chat->id, 'user_id' => $other->id, 'accepted_at' => $theyFollowMe ? now() : null],
                    ]);

                    return $chat;
                });
            } catch (UniqueConstraintViolationException) {
                $chat = Chat::where('user_a_id', $a)->where('user_b_id', $b)->firstOrFail();
            }
        }

        return $this->ok($this->summary($chat, $me));
    }

    public function show(Request $request, int $id)
    {
        $me = $this->me($request);

        return $this->ok($this->summary($this->chatFor($id, $me), $me));
    }

    /**
     * Messages, oldest first. ?after=ID for new ones (the open chat checks every few seconds),
     * ?before=ID for older ones when scrolling up. The first page is the latest 40.
     */
    public function messages(Request $request, int $id)
    {
        $me = $this->me($request);
        $chat = $this->chatFor($id, $me);
        $mine = $this->memberRow($chat, $me->id);
        $theirs = $this->memberRow($chat, $chat->otherId($me->id));
        $q = ChatMessage::where('chat_id', $chat->id)->where('id', '>', $mine->cleared_before_id)
            ->with('sender.profile', 'post.author.profile', 'sharedUser.profile.orgUnit');
        if ($after = (int) $request->query('after')) {
            $rows = $q->where('id', '>', $after)->orderBy('id')->limit(100)->get();
        } else {
            if ($before = (int) $request->query('before')) {
                $q->where('id', '<', $before);
            }
            $rows = $q->orderByDesc('id')->limit(40)->get()->reverse()->values();
        }
        $replies = ChatMessage::whereIn('id', $rows->pluck('reply_to_id')->filter()->unique())->get()->keyBy('id');

        return $this->ok($rows->map(fn ($m) => $this->message($m, $me, $replies))->values(), 200, [
            'their_read_id' => (int) $theirs->last_read_id,
            'accepted' => $mine->accepted_at !== null,
            'they_accepted' => $theirs->accepted_at !== null,
            'has_more' => ! $request->query('after') && $rows->count() === 40,
        ]);
    }

    public function send(Request $request, int $id)
    {
        $me = $this->me($request);
        $chat = $this->chatFor($id, $me);
        $data = $request->validate([
            'text' => ['nullable', 'string', 'max:2000'],
            'post_id' => ['nullable', 'integer'],
            'member_id' => ['nullable', 'string', 'max:80'],
            'reply_to_id' => ['nullable', 'integer'],
        ]);
        $text = trim((string) ($data['text'] ?? ''));
        if ($text === '' && empty($data['post_id']) && empty($data['member_id'])) {
            throw new ApiException('EMPTY', 'Type a message first.');
        }
        $otherId = $chat->otherId($me->id);
        if (FeedController::blockedBetween($me->id, $otherId)) {
            throw new ApiException('BLOCKED', 'You cannot message this person.', 403);
        }
        $other = User::find($otherId);
        if (! $other || $other->status !== 'active') {
            throw new ApiException('UNAVAILABLE', 'This account is no longer available.', 403);
        }
        $mine = $this->memberRow($chat, $me->id);
        $theirs = $this->memberRow($chat, $otherId);
        // Replying to a request accepts it.
        if ($mine->accepted_at === null) {
            DB::table('chat_members')->where('chat_id', $chat->id)->where('user_id', $me->id)->update(['accepted_at' => now()]);
        }
        if ($theirs->accepted_at === null
            && ChatMessage::where('chat_id', $chat->id)->where('sender_id', $me->id)->count() >= self::REQUEST_LIMIT) {
            throw new ApiException('REQUEST_PENDING', 'Wait until they accept your message request.', 403);
        }

        $postId = null;
        if (! empty($data['post_id'])) {
            $postId = Post::visibleTo($me)->whereKey($data['post_id'])->value('id')
                ?? throw new ApiException('NOT_FOUND', 'This post is not available.', 404);
        }
        $sharedId = null;
        if (! empty($data['member_id'])) {
            $shared = MemberProfile::findByHandle($data['member_id'])?->user;
            $sharedId = $shared && $shared->status === 'active' ? $shared->id : throw new ApiException('NOT_FOUND', 'This member was not found.', 404);
        }
        $replyTo = null;
        if (! empty($data['reply_to_id'])) {
            $replyTo = ChatMessage::where('chat_id', $chat->id)->whereKey($data['reply_to_id'])->value('id');
        }

        $msg = DB::transaction(function () use ($chat, $me, $text, $postId, $sharedId, $replyTo) {
            $msg = ChatMessage::create([
                'chat_id' => $chat->id, 'sender_id' => $me->id, 'body' => $text !== '' ? $text : null,
                'post_id' => $postId, 'shared_user_id' => $sharedId, 'reply_to_id' => $replyTo, 'created_at' => now(),
            ]);
            $chat->update(['last_message_id' => $msg->id, 'last_message_at' => $msg->created_at]);
            // A chat someone deleted comes back when a new message arrives.
            DB::table('chat_members')->where('chat_id', $chat->id)->update(['hidden_at' => null]);
            DB::table('chat_members')->where('chat_id', $chat->id)->where('user_id', $me->id)->update(['last_read_id' => $msg->id]);

            return $msg;
        });

        $this->notify($chat, $me, $other, $msg, $theirs);
        $msg->load('sender.profile', 'post.author.profile', 'sharedUser.profile.orgUnit');
        $replies = $replyTo ? ChatMessage::whereKey($replyTo)->get()->keyBy('id') : collect();

        return $this->ok($this->message($msg, $me, $replies), 201);
    }

    public function read(Request $request, int $id)
    {
        $me = $this->me($request);
        $chat = $this->chatFor($id, $me);
        $upTo = min((int) $request->input('message_id', $chat->last_message_id), (int) $chat->last_message_id);
        DB::table('chat_members')->where('chat_id', $chat->id)->where('user_id', $me->id)
            ->where('last_read_id', '<', $upTo)->update(['last_read_id' => $upTo]);

        return $this->ok($this->counts($me));
    }

    public function accept(Request $request, int $id)
    {
        $me = $this->me($request);
        $chat = $this->chatFor($id, $me);
        DB::table('chat_members')->where('chat_id', $chat->id)->where('user_id', $me->id)->whereNull('accepted_at')->update(['accepted_at' => now()]);

        return $this->ok($this->summary($chat, $me));
    }

    public function mute(Request $request, int $id)
    {
        $me = $this->me($request);
        $chat = $this->chatFor($id, $me);
        $muted = $request->boolean('muted');
        DB::table('chat_members')->where('chat_id', $chat->id)->where('user_id', $me->id)->update(['muted' => $muted]);

        return $this->ok(['muted' => $muted]);
    }

    /** Delete the chat for me only (the other person keeps theirs). It comes back with a new message. */
    public function destroy(Request $request, int $id)
    {
        $me = $this->me($request);
        $chat = $this->chatFor($id, $me);
        DB::table('chat_members')->where('chat_id', $chat->id)->where('user_id', $me->id)
            ->update(['cleared_before_id' => (int) $chat->last_message_id, 'hidden_at' => now(), 'last_read_id' => (int) $chat->last_message_id]);

        return $this->ok(['deleted' => true] + $this->counts($me));
    }

    /** Unsend: my own message, within an hour, disappears for both of us. */
    public function unsend(Request $request, int $id, int $messageId)
    {
        $me = $this->me($request);
        $chat = $this->chatFor($id, $me);
        $msg = ChatMessage::where('chat_id', $chat->id)->findOrFail($messageId);
        if ($msg->sender_id !== $me->id) {
            throw new ApiException('NOT_YOURS', 'You can only delete your own messages.', 403);
        }
        if ($msg->created_at->lt(now()->subMinutes(self::UNSEND_MINUTES))) {
            throw new ApiException('TOO_LATE', 'Messages can be deleted for everyone only within an hour.', 403);
        }
        $msg->update(['body' => null, 'post_id' => null, 'shared_user_id' => null, 'deleted_at' => now()]);

        return $this->ok(['deleted' => true]);
    }

    public function report(Request $request, int $id, int $messageId)
    {
        $me = $this->me($request);
        $chat = $this->chatFor($id, $me);
        $data = $request->validate(['reason' => ['required', 'in:'.implode(',', array_keys(self::REPORT_REASONS))], 'note' => ['nullable', 'string', 'max:300']]);
        $msg = ChatMessage::where('chat_id', $chat->id)->findOrFail($messageId);
        if ($msg->sender_id === $me->id) {
            throw new ApiException('OWN_MESSAGE', 'You cannot report your own message.');
        }
        DB::table('chat_reports')->upsert([[
            'message_id' => $msg->id, 'chat_id' => $chat->id, 'reporter_id' => $me->id,
            'reason' => $data['reason'], 'note' => $data['note'] ?? null, 'reviewed_at' => null, 'created_at' => now(),
        ]], ['message_id', 'reporter_id'], ['reason', 'note', 'reviewed_at', 'created_at']);

        return $this->ok(['reported' => true]);
    }

    // ── helpers ──────────────────────────────────────────────────────────────

    private function me(Request $request): User
    {
        if (! self::enabled()) {
            throw new ApiException('CHAT_OFF', 'Chat is turned off right now.', 403);
        }
        $u = $request->user();
        if (blank($u->profile?->member_id) || blank($u->profile?->full_name ?: $u->name)) {
            throw new ApiException('PROFILE_REQUIRED', 'Complete your profile to use chat.', 403);
        }

        return $u;
    }

    /** The chat, only if I am one of its two people (otherwise it doesn't exist for me). */
    private function chatFor(int $id, User $me): Chat
    {
        $chat = Chat::find($id);
        if (! $chat || ! $chat->hasMember($me->id)) {
            throw new ApiException('NOT_FOUND', 'Chat not found.', 404);
        }

        return $chat;
    }

    private function memberRow(Chat $chat, int $userId): object
    {
        return DB::table('chat_members')->where('chat_id', $chat->id)->where('user_id', $userId)->first();
    }

    /** @return array{unread_chats: int, requests: int} */
    private function counts(User $me): array
    {
        $base = fn () => DB::table('chat_members as m')->join('chats as c', 'c.id', '=', 'm.chat_id')
            ->where('m.user_id', $me->id)->whereNull('m.hidden_at')->whereColumn('c.last_message_id', '>', 'm.cleared_before_id');

        return [
            'unread_chats' => $base()->whereNotNull('m.accepted_at')->whereColumn('c.last_message_id', '>', 'm.last_read_id')->count(),
            'requests' => $base()->whereNull('m.accepted_at')->count(),
            'official_unread' => $this->officialUnread($me),
            'official_last' => ChatAnnouncement::latest('id')->first()?->toApp(),
        ];
    }

    /** Official messages I have not read, counting only those sent since I joined. */
    private function officialUnread(User $me): int
    {
        return ChatAnnouncement::where('id', '>', (int) $me->official_read_id)
            ->where('created_at', '>=', $me->created_at ?? now()->subYears(10))->count();
    }

    private function summary(Chat $chat, User $me): array
    {
        $row = DB::table('chat_members')->where('chat_id', $chat->id)->where('user_id', $me->id)->first();

        return $this->summaries(collect([$chat]), $me, collect([$chat->id => $row]))[0];
    }

    private function summaries($chats, User $me, $rows): array
    {
        $others = User::with('profile.orgUnit')->whereIn('id', $chats->map(fn ($c) => $c->otherId($me->id)))->get()->keyBy('id');
        $last = ChatMessage::whereIn('id', $chats->pluck('last_message_id')->filter())->get()->keyBy('id');
        $theirRows = DB::table('chat_members')->whereIn('chat_id', $chats->pluck('id'))->where('user_id', '!=', $me->id)->get()->keyBy('chat_id');

        return $chats->map(function (Chat $c) use ($me, $others, $last, $rows, $theirRows) {
            $row = $rows[$c->id];
            $m = $last[$c->last_message_id] ?? null;
            $visible = $m && $m->id > $row->cleared_before_id;
            $unread = $c->last_message_id && $c->last_message_id > $row->last_read_id && $visible
                ? ChatMessage::where('chat_id', $c->id)->where('id', '>', max($row->last_read_id, $row->cleared_before_id))->where('sender_id', '!=', $me->id)->count()
                : 0;

            return [
                'id' => $c->id,
                'with' => $this->person($others[$c->otherId($me->id)] ?? null),
                'last' => $visible ? [
                    'text' => $this->preview($m),
                    'mine' => $m->sender_id === $me->id,
                    'at' => $m->created_at?->toIso8601String(),
                    'seen' => $m->sender_id === $me->id && ($theirRows[$c->id]->last_read_id ?? 0) >= $m->id,
                ] : null,
                'unread' => $unread,
                'accepted' => $row->accepted_at !== null,
                'they_accepted' => ($theirRows[$c->id]->accepted_at ?? null) !== null,
                'muted' => (bool) ($row->muted ?? false),
                'blocked' => FeedController::blockedBetween($me->id, $c->otherId($me->id)),
            ];
        })->values()->all();
    }

    private function preview(ChatMessage $m): string
    {
        if ($m->deleted_at) {
            return 'Message deleted';
        }
        if ($m->body) {
            return mb_strimwidth($m->body, 0, 80, '…');
        }

        return $m->post_id ? 'Shared a post' : ($m->shared_user_id ? 'Shared a profile' : '');
    }

    private function message(ChatMessage $m, User $me, $replies): array
    {
        $post = null;
        if ($m->post_id && $m->post) {
            $p = $m->post;
            $canSee = Post::visibleTo($me)->whereKey($p->id)->exists();
            $post = $canSee ? [
                'id' => $p->id,
                'text' => mb_strimwidth((string) $p->body, 0, 140, '…'),
                'thumb_url' => $p->thumbUrls(60)[0] ?? null,
                'has_video' => ! empty($p->videos),
                'author' => $this->person($p->author),
            ] : ['id' => $p->id, 'unavailable' => true];
        }
        $reply = $m->reply_to_id ? ($replies[$m->reply_to_id] ?? null) : null;

        return [
            'id' => $m->id,
            'mine' => $m->sender_id === $me->id,
            'text' => $m->deleted_at ? null : $m->body,
            'deleted' => $m->deleted_at !== null,
            'post' => $post,
            'member' => $m->shared_user_id && $m->sharedUser ? $this->person($m->sharedUser) : null,
            'reply_to' => $reply ? [
                'id' => $reply->id,
                'mine' => $reply->sender_id === $me->id,
                'text' => $reply->deleted_at ? 'Message deleted' : $this->preview($reply),
            ] : null,
            'can_unsend' => $m->sender_id === $me->id && ! $m->deleted_at && $m->created_at?->gte(now()->subMinutes(self::UNSEND_MINUTES)),
            'at' => $m->created_at?->toIso8601String(),
        ];
    }

    /** Name, photo and place only – never phone numbers or email. */
    private function person(?User $u): ?array
    {
        if (! $u) {
            return null;
        }
        $p = $u->profile;

        return [
            'name' => $p?->full_name ?: $u->name,
            'member_id' => $p?->member_id,
            'username' => $p?->username,
            'verified' => (bool) $p?->isVerified(),
            'place' => $p?->orgUnit?->name,
            'photo_url' => $p?->photo_path ? \App\Support\MediaUrl::make('media.photo', ['profile' => $p->id], $p->photo_path, 60) : null,
        ];
    }

    /** A push notification, unless they muted this chat. Requests only notify on the first message. */
    private function notify(Chat $chat, User $me, User $other, ChatMessage $msg, object $theirs): void
    {
        if ($theirs->muted) {
            return;
        }
        $name = (string) ($me->profile?->full_name ?: $me->name);
        if ($theirs->accepted_at === null) {
            if (ChatMessage::where('chat_id', $chat->id)->where('sender_id', $me->id)->count() > 1) {
                return;
            }
            \App\Services\Push::later([$other->id], $name, 'wants to send you a message', ['type' => 'chat', 'chat_id' => (string) $chat->id]);

            return;
        }
        \App\Services\Push::later([$other->id], $name, $this->preview($msg), ['type' => 'chat', 'chat_id' => (string) $chat->id]);
    }
}
