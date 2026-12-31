<?php

namespace App\Console\Commands;

use App\Models\EmailCampaign;
use App\Models\EmailCampaignRecipient;
use App\Models\MemberProfile;
use App\Models\User;
use App\Services\EmailUpdates;
use App\Services\SignInSettings;
use App\Services\WeeklyDigest;
use Illuminate\Console\Command;

/** Runs every minute: welcome emails for newly approved members, the Sunday digest, then a batch of announcement emails. */
class SendMemberEmails extends Command
{
    protected $signature = 'abvp:send-member-emails {--batch=100}';

    protected $description = 'Send welcome emails and the next batch of email announcements';

    public function handle(EmailUpdates $mail): int
    {
        if (! SignInSettings::mailReady()) {
            return self::SUCCESS;
        }
        @set_time_limit(55);
        $started = microtime(true);
        $budget = (int) $this->option('batch');

        if (EmailUpdates::welcomeEnabled()) {
            $users = User::with('profile')->where('status', 'active')->whereNull('welcome_emailed_at')
                ->whereNotNull('email')->where('email', '!=', '')
                ->whereIn('id', MemberProfile::where('membership_status', MemberProfile::STATUS_APPROVED)->select('user_id'))
                ->limit(min(30, $budget))->get();
            foreach ($users as $u) {
                // Marked first, so a failure never sends it twice.
                $u->forceFill(['welcome_emailed_at' => now()])->save();
                try {
                    $mail->sendWelcome($u);
                } catch (\Throwable $e) {
                    report($e);
                }
                $budget--;
            }
        }

        // Sunday: the weekly digest, in batches.
        if ($budget > 0 && WeeklyDigest::enabled() && WeeklyDigest::due()) {
            $week = WeeklyDigest::week();
            $digest = app(WeeklyDigest::class);
            foreach (WeeklyDigest::pending()->with('profile.orgUnit')->limit(min(50, $budget))->get() as $u) {
                if (microtime(true) - $started >= 40) {
                    break;
                }
                $u->forceFill(['digest_week' => $week])->save();
                try {
                    if ($digest->send($u)) {
                        $budget--;
                    }
                } catch (\Throwable $e) {
                    report($e);
                }
            }
        }

        while ($budget > 0 && microtime(true) - $started < 45) {
            $c = EmailCampaign::where('status', 'sending')->oldest('id')->first();
            if (! $c) {
                break;
            }
            $rows = $c->recipientRows()->with('user.profile')->where('status', 'pending')->limit($budget)->get();
            foreach ($rows as $r) {
                if (microtime(true) - $started >= 45) {
                    break;
                }
                $u = $r->user;
                if (! $u || $u->status !== 'active' || ! $u->email_updates || ! $u->email) {
                    $r->update(['status' => 'skipped']);
                } else {
                    try {
                        $mail->sendCampaign($c, $u);
                        $r->update(['status' => 'sent', 'sent_at' => now()]);
                    } catch (\Throwable $e) {
                        report($e);
                        $r->update(['status' => 'failed', 'error' => str($e->getMessage())->limit(190)->toString()]);
                    }
                }
                $budget--;
            }
            $counts = $c->recipientRows()->selectRaw('status, count(*) n')->groupBy('status')->pluck('n', 'status');
            $c->forceFill(['sent' => $counts['sent'] ?? 0, 'failed' => $counts['failed'] ?? 0, 'skipped' => $counts['skipped'] ?? 0]);
            if (($counts['pending'] ?? 0) === 0) {
                $c->forceFill(['status' => 'sent', 'finished_at' => now()]);
            }
            $c->save();
        }

        return self::SUCCESS;
    }
}
