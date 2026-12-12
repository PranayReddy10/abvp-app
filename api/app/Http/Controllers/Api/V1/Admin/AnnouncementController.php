<?php

namespace App\Http\Controllers\Api\V1\Admin;

use App\Http\Controllers\Controller;
use App\Models\Setting;
use Illuminate\Http\Request;

/**
 * One pinned message at the top of the app and website, e.g. "Bus 4 leaves at 6 pm from Gate 2".
 * Optional link and an end time, after which it disappears by itself. People can close it;
 * it comes back for them when the message changes.
 */
class AnnouncementController extends Controller
{
    public const LEVELS = ['info', 'urgent', 'good'];

    /** What the app and website show, or null when there is nothing (or it has ended). */
    public static function current(bool $forAdmin = false): ?array
    {
        $s = Setting::allValues();
        $text = trim((string) ($s['announce.text'] ?? ''));
        $until = $s['announce.until'] ?? null;
        $on = ($s['announce.on'] ?? '0') === '1';
        $live = $on && $text !== '' && (! $until || now()->lt($until));
        if (! $live && ! $forAdmin) {
            return null;
        }

        return [
            'id' => $s['announce.updated'] ?? '0',
            'on' => $on,
            'live' => $live,
            'text' => $text,
            'link' => $s['announce.link'] ?? null,
            'link_label' => $s['announce.link_label'] ?? null,
            'level' => in_array($s['announce.level'] ?? 'info', self::LEVELS, true) ? $s['announce.level'] : 'info',
            'until' => $until,
            'web' => ($s['announce.web'] ?? '1') === '1',
            'app' => ($s['announce.app'] ?? '1') === '1',
        ];
    }

    public function show()
    {
        $this->authorizeIn('settings.manage');

        return $this->ok(self::current(true));
    }

    public function update(Request $request)
    {
        $this->authorizeIn('settings.manage');
        $data = $request->validate([
            'on' => ['required', 'boolean'],
            'text' => ['nullable', 'required_if:on,true', 'string', 'max:200'],
            // Our own pages (/guide, /community…) or any https link.
            'link' => ['nullable', 'string', 'max:300', 'regex:#^(https://\S+|/[A-Za-z0-9/_\-@.?=&]*)$#'],
            'link_label' => ['nullable', 'string', 'max:30'],
            'level' => ['nullable', 'in:'.implode(',', self::LEVELS)],
            'until' => ['nullable', 'date'],
            'web' => ['boolean'],
            'app' => ['boolean'],
        ], [
            'link.regex' => 'Use a page of this site like /guide, or a full link starting with https://',
            'text.required_if' => 'Write the message to show.',
        ]);
        Setting::putMany([
            'announce.on' => $data['on'] ? '1' : '0',
            'announce.text' => trim((string) ($data['text'] ?? '')) ?: null,
            'announce.link' => trim((string) ($data['link'] ?? '')) ?: null,
            'announce.link_label' => trim((string) ($data['link_label'] ?? '')) ?: null,
            'announce.level' => $data['level'] ?? 'info',
            // Typed in India time.
            'announce.until' => ! empty($data['until']) ? \Illuminate\Support\Carbon::parse($data['until'], 'Asia/Kolkata')->utc()->toIso8601String() : null,
            'announce.web' => ($data['web'] ?? true) ? '1' : '0',
            'announce.app' => ($data['app'] ?? true) ? '1' : '0',
            // A new id brings the banner back for people who closed the old one.
            'announce.updated' => (string) now()->timestamp,
        ], $request->user()->id);

        return $this->ok(self::current(true));
    }
}
