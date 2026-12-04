<?php

namespace App\Http\Controllers\Api\V1\Admin;

use App\Http\Controllers\Controller;
use App\Models\Setting;
use Illuminate\Http\Request;

/**
 * Settings → App store links. The website shows "Get it on Google Play" to Android phones,
 * "Download on the App Store" to iPhones and iPads, and both on laptops and computers.
 * Only real store addresses are accepted, so a wrong or harmful link can never be shown.
 */
class AppLinksController extends Controller
{
    private const ANDROID = '#^https://play\.google\.com/store/apps/details\?(.*&)?id=[A-Za-z0-9._]+([&\#].*)?$#';

    private const IOS = '#^https://(apps|itunes)\.apple\.com/[a-z/-]*app/[^\s?\#]*id[0-9]+([?\#].*)?$#';

    public static function current(): array
    {
        $s = Setting::allValues();

        return [
            'android' => self::clean($s['app.android_url'] ?? null, self::ANDROID),
            'ios' => self::clean($s['app.ios_url'] ?? null, self::IOS),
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
            'android' => ['nullable', 'string', 'max:300', 'regex:'.self::ANDROID],
            'ios' => ['nullable', 'string', 'max:300', 'regex:'.self::IOS],
        ], [
            'android.regex' => 'Paste the Google Play link, like https://play.google.com/store/apps/details?id=com.abvp.connect',
            'ios.regex' => 'Paste the App Store link, like https://apps.apple.com/in/app/abvp-connect/id1234567890',
        ]);
        Setting::putMany([
            'app.android_url' => trim((string) ($data['android'] ?? '')) ?: null,
            'app.ios_url' => trim((string) ($data['ios'] ?? '')) ?: null,
        ], $request->user()->id);

        return $this->ok(self::current());
    }

    private static function clean(?string $url, string $pattern): ?string
    {
        return $url && preg_match($pattern, $url) ? $url : null;
    }
}
