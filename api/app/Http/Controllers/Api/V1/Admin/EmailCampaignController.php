<?php

namespace App\Http\Controllers\Api\V1\Admin;

use App\Models\EmailCampaign;
use App\Models\EmailCampaignRecipient;
use App\Models\Setting;
use App\Models\User;
use App\Services\EmailUpdates;
use App\Services\SignInSettings;
use App\Support\ApiException;
use Illuminate\Http\Request;
use Illuminate\Support\Collection;
use Illuminate\Support\Facades\DB;

/**
 * Email announcements: the same groups and areas as "Send notification", but only to members
 * who switched on "Email me updates" and have an email address. Sent in batches every minute.
 */
class EmailCampaignController extends BroadcastController
{
    public function index(Request $request)
    {
        $this->authorizeIn('notifications.send');
        $scopes = $this->scopes($request->user());
        $national = $scopes->isEmpty();

        $history = EmailCampaign::with('sender.profile', 'orgUnit')->latest('id')
            ->when(! $national, fn ($q) => $q->whereIn('sent_by', [$request->user()->id]))
            ->limit(50)->get();

        return $this->ok([
            'groups' => collect(self::GROUPS)->map(fn ($label, $key) => ['key' => $key, 'label' => $label])->values(),
            'areas' => $national
                ? [['id' => null, 'name' => 'All of Bharat']]
                : $scopes->map(fn ($u) => ['id' => $u->id, 'name' => $u->label() ?: $u->name])->values(),
            'national' => $national,
            'mail_ready' => SignInSettings::mailReady(),
            'opted_in' => User::where('status', 'active')->where('email_updates', true)->whereNotNull('email')->count(),
            'with_email' => User::where('status', 'active')->whereNotNull('email')->count(),
            'welcome' => EmailUpdates::welcomeEnabled(),
            'digest' => \App\Services\WeeklyDigest::enabled(),
            'history' => $history->map(fn (EmailCampaign $c) => $this->row($c)),
        ]);
    }

    public function preview(Request $request)
    {
        [$group, $unit] = $this->audience($request);
        $all = $this->recipients($group, $unit);

        return $this->ok(['people' => $all->count(), 'opted_in' => $this->optedIn($all)->count()]);
    }

    /** Sends the email to the admin's own address (or the one given), with the admin's name. */
    public function test(Request $request, EmailUpdates $mail)
    {
        $this->authorizeIn('notifications.send');
        $data = $this->validated($request) + $request->validate(['to' => ['nullable', 'email:rfc', 'max:190']]);
        $to = $data['to'] ?? $request->user()->email ?? throw new ApiException('EMAIL_REQUIRED', 'Type an email address to send the test to.', 422);
        $this->ready();
        try {
            $mail->sendCampaign(new EmailCampaign($data), $request->user(), $to);
        } catch (\Throwable $e) {
            report($e);
            throw new ApiException('EMAIL_FAILED', 'The test email could not be sent: '.str($e->getMessage())->limit(160), 422);
        }

        return $this->ok(['message' => 'Test email sent to '.$to.'.']);
    }

    public function store(Request $request)
    {
        $data = $this->validated($request);
        [$group, $unit] = $this->audience($request);
        $this->ready();
        $ids = $this->optedIn($this->recipients($group, $unit));
        if ($ids->isEmpty()) {
            throw new ApiException('NO_RECIPIENTS', 'No one in this group has “Email me updates” on.', 422);
        }

        $c = DB::transaction(function () use ($data, $group, $unit, $ids, $request) {
            $c = EmailCampaign::create($data + [
                'group' => $group, 'org_unit_id' => $unit?->id, 'status' => 'sending',
                'recipients' => $ids->count(), 'sent_by' => $request->user()->id,
            ]);
            foreach ($ids->chunk(500) as $chunk) {
                EmailCampaignRecipient::insert($chunk->map(fn ($id) => ['email_campaign_id' => $c->id, 'user_id' => $id, 'status' => 'pending'])->values()->all());
            }

            return $c;
        });

        return $this->ok($this->row($c->load('sender.profile', 'orgUnit')), 201);
    }

    public function cancel(Request $request, EmailCampaign $campaign)
    {
        $this->authorizeIn('notifications.send');
        if ($campaign->status === 'sending') {
            $campaign->recipientRows()->where('status', 'pending')->update(['status' => 'skipped']);
            $campaign->update(['status' => 'cancelled', 'finished_at' => now(), 'skipped' => $campaign->recipientRows()->where('status', 'skipped')->count()]);
        }

        return $this->ok($this->row($campaign->fresh()->load('sender.profile', 'orgUnit')));
    }

    public function welcome(Request $request)
    {
        $this->authorizeIn('settings.manage');
        $on = $request->validate(['on' => ['required', 'boolean']])['on'];
        Setting::putMany(['email.welcome' => $on ? '1' : '0']);

        return $this->ok(['welcome' => (bool) $on]);
    }

    /** The Sunday weekly digest: on or off. */
    public function digest(Request $request)
    {
        $this->authorizeIn('settings.manage');
        $on = $request->validate(['on' => ['required', 'boolean']])['on'];
        Setting::putMany(['email.digest' => $on ? '1' : '0']);

        return $this->ok(['digest' => (bool) $on]);
    }

    private function validated(Request $request): array
    {
        $d = $request->validate([
            'subject' => ['required', 'string', 'min:3', 'max:150'],
            'body' => ['required', 'string', 'min:10', 'max:5000'],
            'button_label' => ['nullable', 'string', 'max:40', 'required_with:button_url'],
            'button_url' => ['nullable', 'url:https', 'max:500'],
        ]);

        return ['subject' => trim($d['subject']), 'body' => trim($d['body']),
            'button_label' => ($d['button_label'] ?? null) ?: null, 'button_url' => ($d['button_url'] ?? null) ?: null];
    }

    private function ready(): void
    {
        if (! SignInSettings::mailReady()) {
            throw new ApiException('MAIL_NOT_SET_UP', 'Set up email first: Settings → Sign-in & members → Email (SMTP).', 422);
        }
    }

    private function optedIn(Collection $ids): Collection
    {
        return User::whereIn('id', $ids)->where('email_updates', true)->whereNotNull('email')->where('email', '!=', '')->pluck('id');
    }

    private function row(EmailCampaign $c): array
    {
        return [
            'id' => $c->id, 'subject' => $c->subject, 'body' => $c->body,
            'button_label' => $c->button_label, 'button_url' => $c->button_url,
            'group' => self::GROUPS[$c->group] ?? $c->group,
            'area' => $c->orgUnit ? ($c->orgUnit->label() ?: $c->orgUnit->name) : 'All of Bharat',
            'status' => $c->status, 'recipients' => $c->recipients, 'sent' => $c->sent, 'failed' => $c->failed, 'skipped' => $c->skipped,
            'sent_by' => $c->sender ? ($c->sender->profile?->full_name ?: $c->sender->name) : null,
            'at' => $c->created_at->toIso8601String(), 'finished_at' => $c->finished_at?->toIso8601String(),
        ];
    }
}
