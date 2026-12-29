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

    public const PACKAGE = 'com.abvp.connect';

    /** Paths on abvpconnect.org that open in the app when it is installed (else the website). */
    public const APP_PATHS = ['/@*', '/people/*', '/community/post/*', '/events/*', '/app'];

    public function show()
    {
        $this->authorizeIn('settings.manage');
        $s = Setting::allValues();

        return $this->ok(self::current() + [
            'ios_team_id' => $s['app.ios_team_id'] ?? null,
            'android_sha256' => $s['app.android_sha256'] ?? null,
        ]);
    }

    /**
     * The files phones read to open abvpconnect.org links straight in the app, like WhatsApp:
     * /.well-known/apple-app-site-association (iPhone) and /.well-known/assetlinks.json (Android).
     */
    public function association(string $kind)
    {
        $s = Setting::allValues();
        if ($kind === 'apple') {
            $team = $s['app.ios_team_id'] ?? null;

            return response()->json(['applinks' => ['details' => $team ? [[
                'appIDs' => [$team.'.'.self::PACKAGE],
                'components' => array_map(fn ($p) => ['/' => $p], self::APP_PATHS),
            ]] : []]]);
        }
        abort_unless($kind === 'android', 404);
        $prints = array_values(array_filter(preg_split('/[\s,]+/', strtoupper((string) ($s['app.android_sha256'] ?? '')))));

        return response()->json($prints ? [[
            'relation' => ['delegate_permission/common.handle_all_urls'],
            'target' => ['namespace' => 'android_app', 'package_name' => self::PACKAGE, 'sha256_cert_fingerprints' => $prints],
        ]] : []);
    }

    public function update(Request $request)
    {
        $this->authorizeIn('settings.manage');
        $data = $request->validate([
            'android' => ['nullable', 'string', 'max:300', 'regex:'.self::ANDROID],
            'ios' => ['nullable', 'string', 'max:300', 'regex:'.self::IOS],
            'ios_team_id' => ['nullable', 'string', 'regex:/^[A-Z0-9]{10}$/'],
            // One or more SHA-256 fingerprints (Play Console → App integrity), separated by spaces or new lines.
            'android_sha256' => ['nullable', 'string', 'max:500', 'regex:/^\s*([0-9A-Fa-f]{2}(:[0-9A-Fa-f]{2}){31}[\s,]*)+$/'],
        ], [
            'ios_team_id.regex' => 'The Team ID is 10 capital letters and numbers, at the top right of developer.apple.com.',
            'android_sha256.regex' => 'Paste the SHA-256 certificate fingerprint, like AB:CD:12:… (32 pairs).',
            'android.regex' => 'Paste the Google Play link, like https://play.google.com/store/apps/details?id=com.abvp.connect',
            'ios.regex' => 'Paste the App Store link, like https://apps.apple.com/in/app/abvp-connect/id1234567890',
        ]);
        Setting::putMany([
            'app.android_url' => trim((string) ($data['android'] ?? '')) ?: null,
            'app.ios_url' => trim((string) ($data['ios'] ?? '')) ?: null,
        ] + ($request->has('ios_team_id') ? ['app.ios_team_id' => trim((string) ($data['ios_team_id'] ?? '')) ?: null] : [])
          + ($request->has('android_sha256') ? ['app.android_sha256' => strtoupper(trim((string) ($data['android_sha256'] ?? ''))) ?: null] : []), $request->user()->id);

        return $this->show();
    }

    private static function clean(?string $url, string $pattern): ?string
    {
        return $url && preg_match($pattern, $url) ? $url : null;
    }
}
