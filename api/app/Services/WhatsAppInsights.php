<?php

namespace App\Services;

use App\Models\WhatsAppCampaign;
use App\Models\WhatsAppChatMessage;
use App\Models\WhatsAppMessage;
use App\Models\WhatsAppOptOut;
use Illuminate\Support\Carbon;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Str;
use Throwable;

/**
 * WhatsApp usage for the admin panel: Meta's own numbers for the business account (every message
 * sent, OTPs included, what was delivered, and what it cost by category) plus what this server
 * recorded (announcements, people reached, inbox conversations).
 */
class WhatsAppInsights
{
    public const TIERS = [
        'TIER_250' => 250, 'TIER_1K' => 1000, 'TIER_2K' => 2000, 'TIER_10K' => 10000, 'TIER_100K' => 100000, 'TIER_UNLIMITED' => null,
    ];

    public static function get(int $days, bool $fresh = false): array
    {
        $key = 'whatsapp.insights.'.$days;
        if ($fresh) {
            Cache::forget($key);
        }

        return Cache::remember($key, 600, fn () => [
            'days' => $days,
            'meta' => self::meta($days),
            'ours' => self::ours($days),
            'checked_at' => now()->toIso8601String(),
        ]);
    }

    /** What this server recorded. */
    public static function ours(int $days): array
    {
        $from = now()->subDays($days);
        $msgs = WhatsAppMessage::where('sent_at', '>=', $from);
        $byStatus = (clone $msgs)->selectRaw('status, count(*) as n')->groupBy('status')->pluck('n', 'status');
        $inbox = WhatsAppChatMessage::where('created_at', '>=', $from);

        return [
            'announcements' => WhatsAppCampaign::where('created_at', '>=', $from)->count(),
            'announcement_messages' => (int) $byStatus->sum(),
            'reached' => (clone $msgs)->whereIn('status', ['delivered', 'read'])->distinct()->count('mobile'),
            'delivered' => (int) (($byStatus['delivered'] ?? 0) + ($byStatus['read'] ?? 0)),
            'read' => (int) ($byStatus['read'] ?? 0),
            'failed' => (int) ($byStatus['failed'] ?? 0),
            'inbox_in' => (clone $inbox)->where('direction', 'in')->count(),
            'inbox_people' => (clone $inbox)->where('direction', 'in')->distinct()->count('whatsapp_chat_id'),
            'inbox_replies' => (clone $inbox)->where('direction', 'out')->where('type', '!=', 'template')->count(),
            'inbox_templates' => (clone $inbox)->where('direction', 'out')->where('type', 'template')->count(),
            'opted_out' => WhatsAppOptOut::count(),
            'top_failures' => (clone $msgs)->where('status', 'failed')->whereNotNull('error')
                ->selectRaw('error, count(*) as n')->groupBy('error')->orderByDesc('n')->limit(5)->get()
                ->map(fn ($r) => ['error' => $r->error, 'count' => (int) $r->n])->values(),
        ];
    }

    /** Meta's numbers for the WhatsApp Business Account. Each part fails on its own. */
    public static function meta(int $days): array
    {
        $w = SignInSettings::whatsapp();
        if (! $w['token'] || ! $w['waba_id']) {
            return ['ok' => false, 'error' => 'Add the WhatsApp Business Account ID and token in Settings → WhatsApp to see Meta’s numbers.'];
        }
        $end = now()->timestamp;
        $start = now()->subDays($days)->startOfDay()->timestamp;
        $get = fn (string $path, string $fields) => Http::timeout(20)->withToken($w['token'])->acceptJson()
            ->get(WhatsAppMessages::url($path), ['fields' => $fields]);
        $why = fn ($r) => Str::limit((string) ($r->json('error.error_user_msg') ?: $r->json('error.message') ?: 'HTTP '.$r->status()), 200);

        $out = ['ok' => true, 'errors' => []];

        // Messages sent and delivered per day (all messages: OTPs, announcements, replies).
        try {
            $r = $get(rawurlencode($w['waba_id']), "currency,analytics.start($start).end($end).granularity(DAY)");
            if ($r->successful()) {
                $out['currency'] = $r->json('currency');
                $daily = [];
                foreach ($r->json('analytics.data_points', []) as $p) {
                    $d = Carbon::createFromTimestamp((int) ($p['start'] ?? 0))->timezone(config('app.timezone'))->toDateString();
                    $daily[$d] = ['date' => $d, 'sent' => ($daily[$d]['sent'] ?? 0) + (int) ($p['sent'] ?? 0), 'delivered' => ($daily[$d]['delivered'] ?? 0) + (int) ($p['delivered'] ?? 0)];
                }
                ksort($daily);
                $out['daily'] = array_values($daily);
                $out['sent'] = array_sum(array_column($daily, 'sent'));
                $out['delivered'] = array_sum(array_column($daily, 'delivered'));
            } else {
                $out['errors'][] = 'Messages: '.$why($r);
            }
        } catch (Throwable $e) {
            $out['errors'][] = 'Messages: could not reach Meta.';
        }

        // What it cost, by category (authentication = OTPs, utility, marketing, service) and free vs paid.
        try {
            $r = $get(rawurlencode($w['waba_id']), 'pricing_analytics.start('.$start.').end('.$end.').granularity(DAILY).dimensions(["PRICING_CATEGORY","PRICING_TYPE"])');
            if ($r->successful()) {
                $cats = [];
                foreach ($r->json('pricing_analytics.data', []) as $block) {
                    foreach ($block['data_points'] ?? [] as $p) {
                        $c = Str::lower((string) ($p['pricing_category'] ?? 'other'));
                        $free = str_starts_with((string) ($p['pricing_type'] ?? ''), 'FREE');
                        $cats[$c] ??= ['category' => $c, 'volume' => 0, 'free' => 0, 'cost' => 0.0];
                        $cats[$c]['volume'] += (int) ($p['volume'] ?? 0);
                        $cats[$c]['free'] += $free ? (int) ($p['volume'] ?? 0) : 0;
                        $cats[$c]['cost'] += (float) ($p['cost'] ?? 0);
                    }
                }
                uasort($cats, fn ($a, $b) => $b['volume'] <=> $a['volume']);
                $out['by_category'] = array_values(array_map(fn ($c) => $c + ['cost' => round($c['cost'], 2)], $cats));
                $out['cost'] = round(array_sum(array_column($cats, 'cost')), 2);
            } else {
                $out['errors'][] = 'Cost: '.$why($r);
            }
        } catch (Throwable $e) {
            $out['errors'][] = 'Cost: could not reach Meta.';
        }

        // The number's health: quality and how many new people it may message a day.
        if ($w['phone_number_id']) {
            try {
                $r = $get(rawurlencode($w['phone_number_id']), 'display_phone_number,verified_name,quality_rating,messaging_limit_tier,name_status');
                if ($r->successful()) {
                    $tier = (string) $r->json('messaging_limit_tier');
                    $out['phone'] = [
                        'number' => $r->json('display_phone_number'), 'name' => $r->json('verified_name'),
                        'quality' => $r->json('quality_rating'), 'tier' => $tier,
                        'daily_limit' => array_key_exists($tier, self::TIERS) ? self::TIERS[$tier] : null,
                        'unlimited' => $tier === 'TIER_UNLIMITED', 'name_status' => $r->json('name_status'),
                    ];
                } else {
                    $out['errors'][] = 'Number: '.$why($r);
                }
            } catch (Throwable $e) {
                $out['errors'][] = 'Number: could not reach Meta.';
            }
        }

        $out['ok'] = count($out['errors']) < 3;

        return $out;
    }
}
