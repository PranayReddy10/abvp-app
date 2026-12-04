<?php

namespace App\Http\Controllers\Api\V1\Admin;

use App\Http\Controllers\Controller;
use App\Models\Setting;
use Illuminate\Http\Request;

/**
 * Settings → Site status: Live, Maintenance or Coming soon, for the website and/or the app.
 * Admins still see everything (with a banner), and the admin panel is never closed.
 */
class SiteStatusController extends Controller
{
    public const MODES = ['live', 'maintenance', 'coming_soon'];

    public static function current(): array
    {
        $s = Setting::allValues();
        $mode = in_array($s['site.mode'] ?? 'live', self::MODES, true) ? ($s['site.mode'] ?? 'live') : 'live';
        $until = $s['site.mode_until'] ?? null;
        // A "back at" time in the past ends maintenance by itself; coming soon waits for the admin.
        if ($mode === 'maintenance' && $until && now()->gt($until)) {
            $mode = 'live';
        }

        return [
            'mode' => $mode,
            'title' => $s['site.mode_title'] ?? null,
            'message' => $s['site.mode_message'] ?? null,
            'until' => $until,
            'web' => ($s['site.mode_web'] ?? '1') === '1',
            'app' => ($s['site.mode_app'] ?? '1') === '1',
        ];
    }

    public function show()
    {
        $this->authorizeIn('settings.manage');

        return $this->ok(self::current());
    }

    public function update(Request $request)
    {
        $this->authorizeIn('settings.manage');
        $data = $request->validate([
            'mode' => ['required', 'in:'.implode(',', self::MODES)],
            'title' => ['nullable', 'string', 'max:120'],
            'message' => ['nullable', 'string', 'max:600'],
            'until' => ['nullable', 'date'],
            'web' => ['boolean'],
            'app' => ['boolean'],
        ]);
        Setting::putMany([
            'site.mode' => $data['mode'],
            'site.mode_title' => trim((string) ($data['title'] ?? '')) ?: null,
            'site.mode_message' => trim((string) ($data['message'] ?? '')) ?: null,
            // Typed in India time.
            'site.mode_until' => ! empty($data['until']) ? \Illuminate\Support\Carbon::parse($data['until'], 'Asia/Kolkata')->utc()->toIso8601String() : null,
            'site.mode_web' => ($data['web'] ?? true) ? '1' : '0',
            'site.mode_app' => ($data['app'] ?? true) ? '1' : '0',
        ], $request->user()->id);

        return $this->ok(self::current());
    }
}
