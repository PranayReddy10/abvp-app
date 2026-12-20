<?php

namespace App\Http\Controllers\Api\V1\Admin;

use App\Models\MemberProfile;
use App\Models\User;
use App\Models\WhatsAppCampaign;
use App\Models\WhatsAppMessage;
use App\Models\WhatsAppOptOut;
use App\Services\AccessControl;
use App\Services\SignInSettings;
use App\Services\WhatsAppMessages;
use App\Support\ApiException;
use App\Support\Mobile;
use Illuminate\Http\Request;
use Illuminate\Support\Collection;
use Illuminate\Support\Facades\DB;

/**
 * WhatsApp messages: an approved template to a group (like email announcements, but to everyone
 * with a mobile number, minus those who replied STOP), or to members picked by name and numbers
 * pasted from a sheet. Sent in batches every minute by abvp:send-whatsapp.
 */
class WhatsAppCampaignController extends BroadcastController
{
    public const MAX_LIST = 5000;

    public function __construct(private AccessControl $accessControl)
    {
        parent::__construct($accessControl);
    }

    public function index(Request $request)
    {
        $this->authorizeIn('notifications.send');
        $scopes = $this->scopes($request->user());
        $national = $scopes->isEmpty();
        $history = WhatsAppCampaign::with('sender.profile', 'orgUnit')->latest('id')
            ->when(! $national, fn ($q) => $q->where('sent_by', $request->user()->id))
            ->limit(50)->get();

        return $this->ok([
            'ready' => SignInSettings::whatsappMessagingReady(),
            'groups' => collect(self::GROUPS)->map(fn ($label, $key) => ['key' => $key, 'label' => $label])->values(),
            'national' => $national,
            'tokens' => collect(WhatsAppMessages::TOKENS)->map(fn ($label, $key) => ['key' => $key, 'label' => $label])->values(),
            'conference' => WhatsAppMessages::conference(),
            'max_list' => self::MAX_LIST,
            'opted_out' => WhatsAppOptOut::count(),
            'history' => $history->map(fn (WhatsAppCampaign $c) => $this->row($c)),
        ]);
    }

    public function templates(Request $request)
    {
        $this->authorizeIn('notifications.send');
        if (! SignInSettings::whatsappMessagingReady()) {
            return $this->ok([]);
        }

        return $this->ok(WhatsAppMessages::templates($request->boolean('fresh')));
    }

    /** How many people a group reaches on WhatsApp. */
    public function preview(Request $request)
    {
        [$group, $unit] = $this->audience($request);
        $ids = $this->recipients($group, $unit);
        $mobiles = User::whereIn('id', $ids)->whereNotNull('mobile')->where('mobile', '!=', '')->pluck('mobile')->unique();

        return $this->ok(['people' => $ids->count(), 'reachable' => $mobiles->diff(WhatsAppOptOut::whereIn('mobile', $mobiles)->pluck('mobile'))->count()]);
    }

    /** Members in the admin's area with a mobile number, by name, member ID, @username or mobile. */
    public function people(Request $request)
    {
        $this->authorizeIn('notifications.send');
        $q = trim((string) $request->validate(['q' => ['required', 'string', 'min:2', 'max:60']])['q']);
        $found = $this->members($request->user())
            ->where(fn ($w) => $w->where('full_name', 'like', "%$q%")
                ->orWhere('member_id', 'like', "%$q%")
                ->orWhere('username', 'like', '%'.ltrim($q, '@').'%')
                ->orWhereHas('user', fn ($u) => $u->where('mobile', 'like', '%'.preg_replace('/\D/', '', $q).'%')->whereRaw('? <> ""', [preg_replace('/\D/', '', $q)])))
            ->whereHas('user', fn ($u) => $u->where('status', 'active')->whereNotNull('mobile')->where('mobile', '!=', ''))
            ->with('user')->orderBy('full_name')->limit(8)->get();

        return $this->ok($found->map(fn (MemberProfile $p) => [
            'user_id' => $p->user_id, 'name' => $p->full_name, 'member_id' => $p->member_id,
            'mobile' => Mobile::mask($p->user->mobile), 'prant' => $p->user->prant,
        ])->values());
    }

    /** Sends the message to one number now, filled with the admin's own details (or a sheet row's). */
    public function test(Request $request)
    {
        $this->authorizeIn('notifications.send');
        $d = $this->validatedMessage($request) + $request->validate([
            'mobile' => ['required', 'string', 'max:20'],
            'fields' => ['nullable', 'array', 'max:30'],
        ]);
        $mobile = Mobile::normalize($d['mobile']) ?? throw new ApiException('BAD_MOBILE', 'Type a 10-digit mobile number.', 422);
        $tpl = WhatsAppMessages::template($d['template'], $d['language']);
        $person = WhatsAppMessages::person(User::with('profile')->where('mobile', $mobile)->first() ?? $request->user()->loadMissing('profile'), $d['fields'] ?? []);
        try {
            WhatsAppMessages::send($mobile, $tpl, WhatsAppMessages::components($tpl, $d['values'], $person, $d['header_url']));
        } catch (\Throwable $e) {
            throw new ApiException('WHATSAPP_FAILED', 'WhatsApp refused it: '.str($e->getMessage())->limit(250), 422);
        }

        return $this->ok(['message' => 'Sent to '.Mobile::mask($mobile).'. If it does not arrive within a minute, see “Delivery reports” in Settings → WhatsApp.']);
    }

    public function store(Request $request)
    {
        $this->authorizeIn('notifications.send');
        $d = $this->validatedMessage($request) + $request->validate([
            'audience' => ['required', 'in:group,list'],
            'user_ids' => ['nullable', 'array', 'max:'.self::MAX_LIST],
            'user_ids.*' => ['integer'],
            'rows' => ['nullable', 'array', 'max:'.self::MAX_LIST],
            'rows.*.mobile' => ['required', 'string', 'max:20'],
            'rows.*.fields' => ['nullable', 'array', 'max:30'],
            'rows.*.fields.*' => ['nullable', 'string', 'max:300'],
        ]);
        if (! SignInSettings::whatsappMessagingReady()) {
            throw new ApiException('WHATSAPP_NOT_SET_UP', 'Set up WhatsApp first: Settings → Sign-in & members → WhatsApp (with the business account ID).', 422);
        }
        $tpl = WhatsAppMessages::template($d['template'], $d['language']);
        $admin = $request->user();
        $group = null;
        $unit = null;

        // mobile => [user_id, fields]
        $to = [];
        if ($d['audience'] === 'group') {
            [$group, $unit] = $this->audience($request);
            foreach (User::whereIn('id', $this->recipients($group, $unit))->whereNotNull('mobile')->pluck('mobile', 'id') as $id => $m) {
                if ($m = Mobile::normalize($m)) {
                    $to[$m] ??= [$id, null];
                }
            }
        } else {
            $ids = collect($d['user_ids'] ?? [])->unique();
            if ($ids->isNotEmpty()) {
                $ok = $this->members($admin)->whereIn('user_id', $ids)->pluck('user_id');
                if ($ok->count() !== $ids->count()) {
                    throw new ApiException('NOT_IN_AREA', 'Some of the members you picked are not in your area.', 403);
                }
                foreach (User::whereIn('id', $ids)->where('status', 'active')->pluck('mobile', 'id') as $id => $m) {
                    if ($m = Mobile::normalize($m)) {
                        $to[$m] ??= [$id, null];
                    }
                }
            }
            $bad = 0;
            foreach ($d['rows'] ?? [] as $row) {
                $m = Mobile::normalize($row['mobile']);
                if (! $m) {
                    $bad++;

                    continue;
                }
                $fields = collect($row['fields'] ?? [])->filter(fn ($v) => $v !== null && trim((string) $v) !== '')->map(fn ($v) => trim((string) $v))->all();
                $to[$m] = [$to[$m][0] ?? null, $fields ?: null];
            }
            // Typed numbers that belong to members get the member's details too.
            $known = User::whereIn('mobile', array_keys($to))->where('status', 'active')->pluck('id', 'mobile');
            foreach ($to as $m => [$id, $fields]) {
                $to[$m] = [$id ?? $known[$m] ?? null, $fields];
            }
        }
        foreach (WhatsAppOptOut::whereIn('mobile', array_keys($to))->pluck('mobile') as $m) {
            unset($to[$m]);
        }
        if (! $to) {
            throw new ApiException('NO_RECIPIENTS', 'No one to send to: pick a group, members or paste mobile numbers.', 422);
        }
        if (count($to) > self::MAX_LIST && $d['audience'] === 'list') {
            throw new ApiException('TOO_MANY', 'Send to at most '.self::MAX_LIST.' numbers at a time.', 422);
        }

        [$firstMobile, [$firstId, $firstFields]] = [array_key_first($to), reset($to)];
        $preview = WhatsAppMessages::render($tpl, $d['values'], WhatsAppMessages::person($firstId ? User::with('profile')->find($firstId) : null, $firstFields ?? []));

        $c = DB::transaction(function () use ($d, $tpl, $group, $unit, $to, $admin, $preview) {
            $c = WhatsAppCampaign::create([
                'template' => $tpl['name'], 'language' => $tpl['language'], 'category' => $tpl['category'],
                'preview' => $preview, 'values' => $d['values'], 'header_url' => $d['header_url'],
                'audience' => $d['audience'], 'group' => $group, 'org_unit_id' => $unit?->id,
                'status' => 'sending', 'recipients' => count($to), 'sent_by' => $admin->id,
            ]);
            $now = now();
            foreach (array_chunk($to, 500, true) as $chunk) {
                $rows = [];
                foreach ($chunk as $m => [$id, $fields]) {
                    $rows[] = ['whatsapp_campaign_id' => $c->id, 'user_id' => $id, 'mobile' => $m,
                        'fields' => $fields ? json_encode($fields, JSON_UNESCAPED_UNICODE) : null, 'status' => 'pending', 'updated_at' => $now];
                }
                WhatsAppMessage::insert($rows);
            }

            return $c;
        });

        return $this->ok($this->row($c->load('sender.profile', 'orgUnit')), 201);
    }

    public function cancel(Request $request, WhatsAppCampaign $campaign)
    {
        $this->authorizeIn('notifications.send');
        if ($campaign->status === 'sending') {
            $campaign->messages()->where('status', 'pending')->update(['status' => 'skipped', 'error' => 'Stopped by an admin']);
            $campaign->forceFill(['status' => 'cancelled', 'finished_at' => now()])->save();
            $campaign->recount();
        }

        return $this->ok($this->row($campaign->fresh()->load('sender.profile', 'orgUnit')));
    }

    /** The failed messages of a campaign, with Meta's reason, for the admin to fix and resend. */
    public function failures(Request $request, WhatsAppCampaign $campaign)
    {
        $this->authorizeIn('notifications.send');

        return $this->ok($campaign->messages()->with('user.profile')->where('status', 'failed')->limit(500)->get()
            ->map(fn (WhatsAppMessage $m) => [
                'mobile' => Mobile::mask($m->mobile),
                'name' => $m->user?->profile?->full_name ?: ($m->fields['name'] ?? $m->fields['Name'] ?? null),
                'error' => $m->error,
            ]));
    }

    protected function validatedMessage(Request $request): array
    {
        $d = $request->validate([
            'template' => ['required', 'string', 'max:512', 'regex:/^[a-z0-9_]+$/'],
            'language' => ['required', 'string', 'max:12'],
            'values' => ['nullable', 'array', 'max:40'],
            'values.*' => ['nullable', 'string', 'max:500'],
            'header_url' => ['nullable', 'url:https', 'max:500'],
        ]);

        return ['template' => $d['template'], 'language' => $d['language'], 'values' => $d['values'] ?? [], 'header_url' => ($d['header_url'] ?? null) ?: null];
    }

    private function members(User $admin)
    {
        return $this->scopes($admin)->isEmpty() ? MemberProfile::query() : $this->accessControl->scopeQuery(MemberProfile::query(), $admin, 'notifications.send');
    }

    private function row(WhatsAppCampaign $c): array
    {
        return [
            'id' => $c->id, 'template' => $c->template, 'language' => $c->language, 'category' => $c->category, 'preview' => $c->preview,
            'to' => $c->audience === 'group'
                ? (self::GROUPS[$c->group] ?? $c->group).' · '.($c->orgUnit ? ($c->orgUnit->label() ?: $c->orgUnit->name) : 'All of Bharat')
                : 'Picked people and numbers',
            'status' => $c->status, 'recipients' => $c->recipients, 'sent' => $c->sent, 'delivered' => $c->delivered, 'read' => $c->read,
            'failed' => $c->failed, 'skipped' => $c->skipped, 'last_error' => $c->last_error,
            'sent_by' => $c->sender ? ($c->sender->profile?->full_name ?: $c->sender->name) : null,
            'at' => $c->created_at->toIso8601String(), 'finished_at' => $c->finished_at?->toIso8601String(),
        ];
    }
}
