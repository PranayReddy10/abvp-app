<?php

namespace App\Services;

use App\Models\EventRegistration;
use App\Models\User;
use App\Support\ApiException;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Str;
use RuntimeException;

/**
 * WhatsApp messages (announcements) through Meta's WhatsApp Cloud API.
 *
 * Meta only lets a business start a chat with an approved template, so a message here is always
 * a template: its {{1}}, {{2}}… (or {{name}}) are filled per person from what the admin typed,
 * where {first_name}, {prant}, {conference}… and the sheet's own columns ({Hostel}) are replaced
 * with that person's details.
 */
class WhatsAppMessages
{
    /** Tokens anyone can use in a value. Sheet columns work too, by their heading: {Hostel}. */
    public const TOKENS = [
        'first_name' => 'First name',
        'name' => 'Full name',
        'prant' => 'Prant',
        'member_id' => 'Member ID',
        'conference' => 'Conference name',
        'dates' => 'Conference dates',
        'venue' => 'Conference venue',
    ];

    /** Approved templates that can be sent as announcements (not the sign-in code ones). */
    public static function templates(bool $fresh = false): array
    {
        $w = SignInSettings::whatsapp();
        if (! $w['token'] || ! $w['waba_id']) {
            return [];
        }
        $key = 'whatsapp.templates.'.$w['waba_id'];
        if ($fresh) {
            Cache::forget($key);
        }

        return Cache::remember($key, 300, function () use ($w) {
            $r = Http::timeout(15)->withToken($w['token'])->acceptJson()
                ->get(self::url($w['waba_id'].'/message_templates'), ['fields' => 'name,status,category,language,components,parameter_format', 'limit' => 200]);
            if (! $r->successful()) {
                throw new ApiException('WHATSAPP_TEMPLATES', 'Meta did not give the templates: '.($r->json('error.message') ?: 'HTTP '.$r->status()), 422);
            }

            return collect($r->json('data') ?? [])
                ->filter(fn ($t) => ($t['status'] ?? '') === 'APPROVED' && in_array($t['category'] ?? '', ['MARKETING', 'UTILITY'], true))
                ->map(fn ($t) => self::describe($t))->sortBy('name')->values()->all();
        });
    }

    public static function template(string $name, string $language): array
    {
        $t = collect(self::templates())->first(fn ($t) => $t['name'] === $name && $t['language'] === $language)
            ?? collect(self::templates(true))->first(fn ($t) => $t['name'] === $name && $t['language'] === $language);

        return $t ?? throw new ApiException('TEMPLATE_NOT_FOUND', 'That template is not approved in WhatsApp Manager (or was deleted).', 422);
    }

    /** What the admin panel needs: the texts, and the slots to fill in. */
    public static function describe(array $t): array
    {
        $header = null;
        $body = '';
        $footer = null;
        $buttons = [];
        $slots = [];
        foreach ($t['components'] ?? [] as $c) {
            $type = strtoupper($c['type'] ?? '');
            if ($type === 'HEADER') {
                $header = ['format' => strtoupper($c['format'] ?? 'TEXT'), 'text' => $c['text'] ?? null];
                foreach (self::placeholders($c['text'] ?? '') as $p) {
                    $slots[] = ['key' => 'header:'.$p, 'where' => 'header', 'param' => $p, 'label' => 'Heading {{'.$p.'}}'];
                }
            } elseif ($type === 'BODY') {
                $body = $c['text'] ?? '';
                foreach (self::placeholders($body) as $p) {
                    $slots[] = ['key' => 'body:'.$p, 'where' => 'body', 'param' => $p, 'label' => '{{'.$p.'}}'];
                }
            } elseif ($type === 'FOOTER') {
                $footer = $c['text'] ?? null;
            } elseif ($type === 'BUTTONS') {
                foreach ($c['buttons'] ?? [] as $i => $b) {
                    $buttons[] = ['type' => $b['type'] ?? '', 'text' => $b['text'] ?? '', 'url' => $b['url'] ?? null];
                    if (($b['type'] ?? '') === 'URL' && self::placeholders($b['url'] ?? '')) {
                        $slots[] = ['key' => 'button:'.$i, 'where' => 'button', 'param' => (string) $i, 'label' => 'End of the link in “'.($b['text'] ?? 'button').'”'];
                    }
                }
            }
        }

        return [
            'name' => $t['name'], 'language' => $t['language'], 'category' => $t['category'],
            'named' => ($t['parameter_format'] ?? 'POSITIONAL') === 'NAMED',
            'header' => $header, 'body' => $body, 'footer' => $footer, 'buttons' => $buttons, 'slots' => $slots,
        ];
    }

    /** @return list<string> "1", "2"… or names, in order, once each */
    public static function placeholders(string $text): array
    {
        preg_match_all('/\{\{\s*([A-Za-z0-9_]+)\s*\}\}/', $text, $m);

        return array_values(array_unique($m[1]));
    }

    /** One person's details, for the tokens. A sheet column with the same heading wins. */
    public static function person(?User $user, array $fields = []): array
    {
        $name = trim((string) ($user?->profile?->full_name ?: $user?->name ?: ''));
        $prant = $user?->prant;
        if ($user && ! $prant && ($event = ConferenceTeams::current())) {
            $prant = EventRegistration::where('event_id', $event->id)->where('user_id', $user->id)->latest('id')->value('details')['prant'] ?? null;
        }
        $data = ['name' => $name, 'first_name' => Str::before($name, ' '), 'prant' => (string) $prant, 'member_id' => (string) $user?->profile?->member_id];
        foreach ($fields as $k => $v) {
            $data[Str::lower(trim((string) $k))] = trim((string) $v);
        }
        if (($data['name'] ?? '') !== '' && empty($data['first_name'])) {
            $data['first_name'] = Str::before($data['name'], ' ');
        }

        return $data + self::conference();
    }

    /** The current conference's name, dates and venue, for {conference}, {dates}, {venue}. */
    public static function conference(): array
    {
        $e = ConferenceTeams::current();
        if (! $e) {
            return ['conference' => '', 'dates' => '', 'venue' => ''];
        }
        $tz = 'Asia/Kolkata';
        $s = $e->starts_at?->copy()->setTimezone($tz);
        $f = $e->ends_at?->copy()->setTimezone($tz);
        $dates = ! $s ? '' : (! $f || $s->isSameDay($f) ? $s->format('j F Y')
            : ($s->isSameMonth($f) ? $s->format('j').'–'.$f->format('j F Y') : $s->format('j M').' – '.$f->format('j M Y')));

        return ['conference' => (string) $e->title, 'dates' => $dates, 'venue' => (string) $e->venue];
    }

    /** "{first_name} ji" → "Ravi ji". Unknown tokens are left as typed. */
    public static function fill(string $value, array $person): string
    {
        $out = preg_replace_callback('/\{([^{}]{1,60})\}/', function ($m) use ($person) {
            $k = Str::lower(trim($m[1]));

            return array_key_exists($k, $person) ? $person[$k] : $m[0];
        }, $value);

        return trim(preg_replace('/\s+/u', ' ', $out));
    }

    /** The template's components for one person. Empty names become "Karyakarta", other empties "-". */
    public static function components(array $tpl, array $values, array $person, ?string $headerUrl): array
    {
        $param = function (array $slot) use ($values, $person, $tpl) {
            $v = self::fill((string) ($values[$slot['key']] ?? ''), $person);
            if ($v === '') {
                $v = preg_match('/name/i', (string) ($values[$slot['key']] ?? '')) ? 'Karyakarta' : '-';
            }
            $p = ['type' => 'text', 'text' => Str::limit($v, 1000, '')];
            if ($tpl['named'] && ! ctype_digit($slot['param']) && $slot['where'] !== 'button') {
                $p['parameter_name'] = $slot['param'];
            }

            return $p;
        };
        $slots = collect($tpl['slots']);
        $out = [];

        $format = $tpl['header']['format'] ?? null;
        if (in_array($format, ['IMAGE', 'VIDEO', 'DOCUMENT'], true)) {
            if (! $headerUrl) {
                throw new RuntimeException('This template needs a '.strtolower($format).' link for its heading.');
            }
            $kind = strtolower($format);
            $media = ['link' => $headerUrl] + ($kind === 'document' ? ['filename' => basename(parse_url($headerUrl, PHP_URL_PATH) ?: 'file.pdf')] : []);
            $out[] = ['type' => 'header', 'parameters' => [['type' => $kind, $kind => $media]]];
        } elseif ($h = $slots->where('where', 'header')->values()->all()) {
            $out[] = ['type' => 'header', 'parameters' => array_map($param, $h)];
        }
        if ($b = $slots->where('where', 'body')->values()->all()) {
            $out[] = ['type' => 'body', 'parameters' => array_map($param, $b)];
        }
        foreach ($slots->where('where', 'button') as $s) {
            $out[] = ['type' => 'button', 'sub_type' => 'url', 'index' => $s['param'], 'parameters' => [$param($s)]];
        }

        return $out;
    }

    /** The body as one person sees it (for the preview and the history). */
    public static function render(array $tpl, array $values, array $person): string
    {
        $text = $tpl['body'];
        foreach ($tpl['slots'] as $s) {
            if ($s['where'] === 'body') {
                $v = self::fill((string) ($values[$s['key']] ?? ''), $person);
                $text = preg_replace('/\{\{\s*'.preg_quote($s['param'], '/').'\s*\}\}/', $v === '' ? '-' : $v, $text);
            }
        }

        return $text;
    }

    /** Sends one template message. Returns Meta's message ID (wamid). */
    public static function send(string $mobile, array $tpl, array $components): string
    {
        $w = SignInSettings::whatsapp();
        if (! $w['phone_number_id'] || ! $w['token']) {
            throw new RuntimeException('WhatsApp is not set up: Settings → Sign-in & members → WhatsApp.');
        }
        $r = Http::timeout(15)->withToken($w['token'])->acceptJson()->post(self::url(rawurlencode($w['phone_number_id']).'/messages'), [
            'messaging_product' => 'whatsapp', 'recipient_type' => 'individual',
            'to' => preg_replace('/\D/', '', $mobile),
            'type' => 'template',
            'template' => ['name' => $tpl['name'], 'language' => ['code' => $tpl['language']], 'components' => $components],
        ]);
        $id = $r->json('messages.0.id');
        if (! $r->successful() || ! $id) {
            $code = $r->json('error.code');
            $why = $r->json('error.error_data.details') ?: $r->json('error.message') ?: 'HTTP '.$r->status();
            throw new RuntimeException(($code ? '('.$code.') ' : '').$why, (int) $code);
        }

        return $id;
    }

    public static function url(string $path): string
    {
        return 'https://graph.facebook.com/'.SignInSettings::WHATSAPP_API_VERSION.'/'.$path;
    }
}
