<?php

namespace App\Http\Controllers\Api\V1;

use App\Http\Controllers\Controller;
use App\Models\WhatsAppCampaign;
use App\Models\WhatsAppMessage;
use App\Models\WhatsAppOptOut;
use App\Services\SignInSettings;
use App\Support\Mobile;
use Illuminate\Http\Request;
use Illuminate\Support\Str;

/**
 * Meta's WhatsApp webhook: delivery reports (sent → delivered → read, or failed with the reason)
 * for WhatsApp messages, STOP replies, which opt the number out of announcements, and every
 * reply people send, which lands in the admin WhatsApp inbox.
 */
class WhatsAppWebhookController extends Controller
{
    public const STOP_WORDS = ['stop', 'stop updates', 'unsubscribe', 'stop all', 'band karo', 'बंद', 'रोकें'];

    /** Meta's handshake when the webhook is added in the Meta app. */
    public function verify(Request $request)
    {
        $token = SignInSettings::whatsapp()['webhook_token'];
        if ($token && $request->query('hub_mode') === 'subscribe' && hash_equals($token, (string) $request->query('hub_verify_token'))) {
            return response((string) $request->query('hub_challenge'), 200)->header('Content-Type', 'text/plain');
        }

        return response('Forbidden', 403);
    }

    public function receive(Request $request)
    {
        $secret = SignInSettings::whatsapp()['app_secret'];
        $signed = $secret && hash_equals('sha256='.hash_hmac('sha256', $request->getContent(), $secret), (string) $request->header('X-Hub-Signature-256'));
        // Remembered for the inbox's connection check.
        $seen = fn (string $k) => rescue(fn () => \Illuminate\Support\Facades\Cache::forever('whatsapp.webhook.'.$k, now()->toIso8601String()), null, false);
        $seen('any');
        if ($secret && ! $signed) {
            $seen($request->header('X-Hub-Signature-256') ? 'bad_signature' : 'unsigned');

            return response('Bad signature', 403);
        }
        if (! $secret) {
            $seen('no_secret');
        }
        $seen('ok');

        $touched = [];
        $download = [];
        foreach ($request->input('entry', []) as $entry) {
            foreach ($entry['changes'] ?? [] as $change) {
                $v = $change['value'] ?? [];
                // Delivery reports: matched by Meta's message ID, which only Meta and we know.
                foreach ($v['statuses'] ?? [] as $s) {
                    \App\Services\WhatsAppInbox::status($s);
                    $status = $s['status'] ?? null;
                    if (! isset(WhatsAppMessage::RANK[$status]) || empty($s['id'])) {
                        continue;
                    }
                    $m = WhatsAppMessage::where('wamid', $s['id'])->first();
                    if (! $m || WhatsAppMessage::RANK[$status] <= WhatsAppMessage::RANK[$m->status]) {
                        continue;
                    }
                    $err = null;
                    if ($status === 'failed') {
                        $e = $s['errors'][0] ?? [];
                        $err = Str::limit(trim('('.($e['code'] ?? '?').') '.($e['error_data']['details'] ?? $e['message'] ?? $e['title'] ?? 'Failed')), 240);
                    }
                    $m->update(['status' => $status, 'error' => $err]);
                    $touched[$m->whatsapp_campaign_id] = true;
                }
                // STOP replies: only trusted when Meta signed the request.
                if ($signed) {
                    foreach ($v['messages'] ?? [] as $msg) {
                        $text = Str::lower(trim((string) ($msg['text']['body'] ?? $msg['button']['text'] ?? '')));
                        $mobile = Mobile::normalize($msg['from'] ?? '');
                        if ($mobile && in_array($text, self::STOP_WORDS, true)) {
                            WhatsAppOptOut::firstOrCreate(['mobile' => $mobile]);
                        }
                    }
                    // Everything they write lands in the admin WhatsApp inbox.
                    if (! empty($v['messages'])) {
                        $seen('message');
                    }
                    $download = array_merge($download, \App\Services\WhatsAppInbox::receive($v));
                }
            }
        }
        if ($download) {
            // Photos and files are fetched after Meta has its answer (Meta wants one quickly).
            dispatch(function () use ($download) {
                foreach (\App\Models\WhatsAppChatMessage::whereIn('id', $download)->get() as $m) {
                    \App\Services\WhatsAppInbox::download($m);
                }
            })->afterResponse();
        }
        foreach (array_keys($touched) as $id) {
            WhatsAppCampaign::find($id)?->recount();
        }

        return response()->json(['ok' => true]);
    }
}
