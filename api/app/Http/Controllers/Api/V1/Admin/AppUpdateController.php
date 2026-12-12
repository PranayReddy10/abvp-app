<?php

namespace App\Http\Controllers\Api\V1\Admin;

use App\Http\Controllers\Controller;
use App\Models\Setting;
use App\Support\ApiException;
use Illuminate\Http\Request;

/**
 * Settings → App updates. For each platform:
 *  - minimum version: older apps are blocked with an "Update now" screen (force update);
 *  - latest version: older apps get a gentle "Update available" prompt they can skip.
 * The app asks GET /app/version when it starts and when it comes back to the front.
 */
class AppUpdateController extends Controller
{
    private const VERSION = '/^\d{1,3}(\.\d{1,3}){0,3}$/';

    /** What the app reads: no sign-in needed. */
    public static function current(): array
    {
        $s = Setting::allValues();
        $links = AppLinksController::current();
        $one = fn (string $os) => [
            'min' => $s["app.min_{$os}"] ?? null,
            'latest' => $s["app.latest_{$os}"] ?? null,
            'url' => $links[$os] ?? null,
        ];

        return [
            'android' => $one('android'),
            'ios' => $one('ios'),
            'message' => $s['app.update_message'] ?? null,
            // "Not now" on the Update required screen. On unless the admin switched it off.
            'allow_skip' => ($s['app.allow_skip'] ?? '1') !== '0',
        ];
    }

    public function public()
    {
        return $this->ok(self::current());
    }

    public function show()
    {
        $this->authorizeIn('settings.manage');

        return $this->ok(self::current());
    }

    public function update(Request $request)
    {
        $this->authorizeIn('settings.manage');
        $v = ['nullable', 'string', 'max:20', 'regex:'.self::VERSION];
        $data = $request->validate([
            'min_android' => $v, 'latest_android' => $v,
            'min_ios' => $v, 'latest_ios' => $v,
            'message' => ['nullable', 'string', 'max:300'],
            'allow_skip' => ['sometimes', 'boolean'],
        ], ['*.regex' => 'Write the version like 1.2.0 – the "Version" in Play Console or App Store Connect.']);

        foreach (['android', 'ios'] as $os) {
            $min = $data["min_{$os}"] ?? null;
            $latest = $data["latest_{$os}"] ?? null;
            if ($min && $latest && version_compare($min, $latest, '>')) {
                throw new ApiException('VERSION_ORDER', 'The minimum version cannot be newer than the latest version.', 422);
            }
        }

        Setting::putMany([
            'app.min_android' => ($data['min_android'] ?? null) ?: null,
            'app.latest_android' => ($data['latest_android'] ?? null) ?: null,
            'app.min_ios' => ($data['min_ios'] ?? null) ?: null,
            'app.latest_ios' => ($data['latest_ios'] ?? null) ?: null,
            'app.update_message' => trim((string) ($data['message'] ?? '')) ?: null,
            'app.allow_skip' => array_key_exists('allow_skip', $data) ? ($data['allow_skip'] ? '1' : '0') : (Setting::value('app.allow_skip') ?? '1'),
        ], $request->user()->id);

        return $this->ok(self::current());
    }
}
