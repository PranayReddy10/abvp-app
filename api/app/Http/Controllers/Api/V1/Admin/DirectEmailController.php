<?php

namespace App\Http\Controllers\Api\V1\Admin;

use App\Http\Controllers\Controller;
use App\Models\DirectEmail;
use App\Models\MemberProfile;
use App\Models\User;
use App\Services\AccessControl;
use App\Services\EmailUpdates;
use App\Services\SignInSettings;
use App\Support\ApiException;
use Illuminate\Http\Request;
use Illuminate\Support\Str;

/**
 * Email → Send an email: a message to members the admin picks, or to addresses typed in.
 * Sent straight away (up to 20 at a time), logged with who sent it.
 */
class DirectEmailController extends Controller
{
    public const MAX = 20;

    public function __construct(private AccessControl $access) {}

    public function index(Request $request)
    {
        $this->authorizeIn('notifications.send');
        $rows = DirectEmail::with('sender.profile', 'user.profile')->latest('id')
            ->when(! $this->national($request->user()), fn ($q) => $q->where('sent_by', $request->user()->id))
            ->limit(50)->get();

        return $this->ok([
            'mail_ready' => SignInSettings::mailReady(),
            'max' => self::MAX,
            'history' => $rows->map(fn (DirectEmail $d) => [
                'id' => $d->id,
                'to' => $d->user ? EmailUpdates::name($d->user).' · '.self::maskEmail($d->to_email) : $d->to_email,
                'subject' => $d->subject, 'body' => $d->body, 'status' => $d->status, 'error' => $d->error,
                'sent_by' => $d->sender ? EmailUpdates::name($d->sender) : null,
                'at' => $d->created_at->toIso8601String(),
            ]),
        ]);
    }

    /** Members in the admin's area who have an email address, by name, member ID, @username or mobile. */
    public function people(Request $request)
    {
        $this->authorizeIn('notifications.send');
        $q = trim((string) $request->validate(['q' => ['required', 'string', 'min:2', 'max:60']])['q']);

        $found = $this->members($request->user())
            ->where(fn ($w) => $w->where('full_name', 'like', "%$q%")
                ->orWhere('member_id', 'like', "%$q%")
                ->orWhere('username', 'like', '%'.ltrim($q, '@').'%')
                ->orWhereHas('user', fn ($u) => $u->where('mobile', 'like', "%$q%")->orWhere('email', 'like', "%$q%")))
            ->whereHas('user', fn ($u) => $u->where('status', 'active')->whereNotNull('email')->where('email', '!=', ''))
            ->with('user')->orderBy('full_name')->limit(8)->get();

        return $this->ok($found->map(fn (MemberProfile $p) => [
            'user_id' => $p->user_id, 'name' => $p->full_name, 'member_id' => $p->member_id,
            'username' => $p->username, 'email' => self::maskEmail($p->user->email),
        ])->values());
    }

    public function send(Request $request, EmailUpdates $mail)
    {
        $this->authorizeIn('notifications.send');
        $data = $request->validate([
            'user_ids' => ['nullable', 'array', 'max:'.self::MAX],
            'user_ids.*' => ['integer'],
            'emails' => ['nullable', 'array', 'max:'.self::MAX],
            'emails.*' => ['email:rfc', 'max:190'],
            'subject' => ['required', 'string', 'min:3', 'max:150'],
            'body' => ['required', 'string', 'min:2', 'max:5000'],
            'button_label' => ['nullable', 'string', 'max:40', 'required_with:button_url'],
            'button_url' => ['nullable', 'url:https', 'max:500'],
        ], ['emails.*.email' => 'One of the email addresses is not valid.']);
        if (! SignInSettings::mailReady()) {
            throw new ApiException('MAIL_NOT_SET_UP', 'Set up email first: Settings → Sign-in & members → Email (SMTP).', 422);
        }

        $admin = $request->user();
        $ids = collect($data['user_ids'] ?? [])->unique();
        $users = $ids->isEmpty() ? collect() : User::with('profile')->whereIn('id',
            $this->members($admin)->whereIn('user_id', $ids)->select('user_id'))->get();
        if ($users->count() !== $ids->count()) {
            throw new ApiException('NOT_IN_AREA', 'Some of the members you picked are not in your area.', 403);
        }

        // One email per address: a picked member, else a typed address (matched to a member if one uses it).
        $to = [];
        foreach ($users as $u) {
            if ($u->email) {
                $to[Str::lower($u->email)] = $u;
            }
        }
        foreach ($data['emails'] ?? [] as $e) {
            $key = Str::lower(trim($e));
            $to[$key] ??= User::with('profile')->where('email', $key)->where('status', 'active')->first() ?? $key;
        }
        if (! $to) {
            throw new ApiException('NO_RECIPIENTS', 'Pick a member or type an email address.', 422);
        }
        if (count($to) > self::MAX) {
            throw new ApiException('TOO_MANY', 'Send to at most '.self::MAX.' people at a time. For more, use an email announcement.', 422);
        }

        $msg = [
            'subject' => trim($data['subject']), 'body' => trim($data['body']),
            'button_label' => ($data['button_label'] ?? null) ?: null, 'button_url' => ($data['button_url'] ?? null) ?: null,
        ];
        $sent = 0;
        $failed = [];
        foreach ($to as $address => $who) {
            $user = $who instanceof User ? $who : null;
            $row = ['to_email' => $address, 'user_id' => $user?->id, 'sent_by' => $admin->id] + $msg;
            try {
                $mail->sendDirect($address, $user, $msg, $admin);
                DirectEmail::create($row + ['status' => 'sent']);
                $sent++;
            } catch (\Throwable $e) {
                report($e);
                DirectEmail::create($row + ['status' => 'failed', 'error' => Str::limit($e->getMessage(), 190)]);
                $failed[] = $user ? EmailUpdates::name($user) : $address;
            }
        }

        return $this->ok(['sent' => $sent, 'failed' => $failed,
            'message' => $sent.' '.($sent === 1 ? 'email' : 'emails').' sent.'.($failed ? ' Could not send to: '.implode(', ', $failed).'.' : '')]);
    }

    public static function maskEmail(?string $email): ?string
    {
        if (! $email || ! str_contains($email, '@')) {
            return $email;
        }
        [$local, $domain] = explode('@', $email, 2);

        return mb_substr($local, 0, 2).str_repeat('•', max(1, min(6, mb_strlen($local) - 2))).'@'.$domain;
    }

    private function national(User $admin): bool
    {
        return $this->access->grants($admin, 'notifications.send')->map->orgUnit->filter()
            ->contains(fn ($u) => $u->type === 'national' || $u->parent_id === null);
    }

    private function members(User $admin)
    {
        return $this->national($admin) ? MemberProfile::query() : $this->access->scopeQuery(MemberProfile::query(), $admin, 'notifications.send');
    }
}
