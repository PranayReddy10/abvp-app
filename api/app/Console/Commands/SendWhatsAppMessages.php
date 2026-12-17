<?php

namespace App\Console\Commands;

use App\Models\WhatsAppCampaign;
use App\Models\WhatsAppMessage;
use App\Models\WhatsAppOptOut;
use App\Services\SignInSettings;
use App\Services\WhatsAppMessages;
use Illuminate\Console\Command;

/** Runs every minute: the next batch of WhatsApp messages (announcements). */
class SendWhatsAppMessages extends Command
{
    protected $signature = 'abvp:send-whatsapp {--batch=200}';

    protected $description = 'Send the next batch of WhatsApp messages';

    /**
     * Meta errors that stop the whole send until someone fixes them (token, payment, account, rate):
     * the messages stay pending and are tried again next minute.
     */
    public const PAUSE = [0, 4, 10, 190, 200, 368, 80007, 130429, 131031, 131042, 131048, 131056, 133010, 132001];

    public function handle(): int
    {
        if (! SignInSettings::whatsappMessagingReady()) {
            return self::SUCCESS;
        }
        @set_time_limit(55);
        $started = microtime(true);
        $budget = (int) $this->option('batch');

        while ($budget > 0 && microtime(true) - $started < 45) {
            $c = WhatsAppCampaign::where('status', 'sending')->oldest('id')->first();
            if (! $c) {
                break;
            }
            try {
                $tpl = WhatsAppMessages::template($c->template, $c->language);
            } catch (\Throwable $e) {
                $c->messages()->where('status', 'pending')->update(['status' => 'failed', 'error' => 'Template no longer approved in WhatsApp Manager']);
                $c->forceFill(['last_error' => 'The template “'.$c->template.'” is no longer approved, so nothing more was sent.'])->save();
                $c->recount();

                continue;
            }
            $rows = $c->messages()->with('user.profile')->where('status', 'pending')->orderBy('id')->limit($budget)->get();
            $optedOut = WhatsAppOptOut::whereIn('mobile', $rows->pluck('mobile'))->pluck('mobile')->flip();
            $paused = false;
            foreach ($rows as $m) {
                if (microtime(true) - $started >= 45) {
                    break;
                }
                $budget--;
                if (isset($optedOut[$m->mobile]) || ($m->user && $m->user->status !== 'active')) {
                    $m->update(['status' => 'skipped', 'error' => isset($optedOut[$m->mobile]) ? 'Replied STOP' : 'Account not active']);

                    continue;
                }
                try {
                    $person = WhatsAppMessages::person($m->user, $m->fields ?? []);
                    $id = WhatsAppMessages::send($m->mobile, $tpl, WhatsAppMessages::components($tpl, $c->values ?? [], $person, $c->header_url));
                    // A delivery report may already have arrived; never move it backwards.
                    WhatsAppMessage::whereKey($m->id)->where('status', 'pending')->update(['status' => 'sent', 'wamid' => $id, 'sent_at' => now(), 'error' => null, 'updated_at' => now()]);
                } catch (\Throwable $e) {
                    if (in_array((int) $e->getCode(), self::PAUSE, true)) {
                        $c->forceFill(['last_error' => str('Paused: '.$e->getMessage())->limit(240)->toString()])->save();
                        $paused = true;
                        break;
                    }
                    $m->update(['status' => 'failed', 'error' => str($e->getMessage())->limit(240)->toString()]);
                }
            }
            if (! $paused && $c->last_error && str_starts_with($c->last_error, 'Paused:')) {
                $c->last_error = null;
            }
            $c->recount();
            if ($paused) {
                break;
            }
        }

        return self::SUCCESS;
    }
}
