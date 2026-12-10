<?php

namespace App\Http\Controllers\Api\V1\Admin;

use App\Http\Controllers\Controller;
use App\Models\Setting;
use Illuminate\Http\Request;

/** Settings → Website: Google Analytics ID and search-engine verification codes. Super admins only. */
class SiteSettingsController extends Controller
{
    private const KEYS = [
        'ga_id' => 'analytics.ga_id', 'google_verification' => 'seo.google_verification', 'bing_verification' => 'seo.bing_verification',
        // Firebase (Google Analytics for the app). Public client values, the same as inside every copy of the app.
        'firebase_api_key' => 'firebase.api_key', 'firebase_project_id' => 'firebase.project_id', 'firebase_sender_id' => 'firebase.sender_id',
        'firebase_android_app_id' => 'firebase.android_app_id', 'firebase_ios_app_id' => 'firebase.ios_app_id',
        // The iPhone app has its own key in GoogleService-Info.plist.
        'firebase_ios_api_key' => 'firebase.ios_api_key',
    ];

    public function show()
    {
        $this->authorizeIn('settings.manage');
        $s = Setting::allValues();

        return $this->ok(collect(self::KEYS)->map(fn ($k) => $s[$k] ?? null)->all());
    }

    public function update(Request $request)
    {
        $this->authorizeIn('settings.manage');
        $data = $request->validate([
            'ga_id' => ['nullable', 'string', 'regex:/^G-[A-Z0-9]{4,20}$/'],
            // People often paste the whole <meta> tag: keep just the code.
            'google_verification' => ['nullable', 'string', 'max:300'],
            'bing_verification' => ['nullable', 'string', 'max:300'],
            'firebase_api_key' => ['nullable', 'string', 'regex:/^AIza[0-9A-Za-z_\-]{20,60}$/'],
            'firebase_project_id' => ['nullable', 'string', 'regex:/^[a-z0-9\-]{4,40}$/'],
            'firebase_sender_id' => ['nullable', 'string', 'regex:/^[0-9]{6,20}$/'],
            'firebase_android_app_id' => ['nullable', 'string', 'regex:/^1:[0-9]+:android:[0-9a-f]+$/'],
            'firebase_ios_app_id' => ['nullable', 'string', 'regex:/^1:[0-9]+:ios:[0-9a-f]+$/'],
            'firebase_ios_api_key' => ['nullable', 'string', 'regex:/^AIza[0-9A-Za-z_\-]{20,60}$/'],
        ], [
            'ga_id.regex' => 'The Measurement ID looks like G-ABC123XYZ (from Google Analytics → Admin → Data streams).',
            'firebase_api_key.regex' => 'The API key starts with AIza.',
            'firebase_ios_api_key.regex' => 'The iPhone API key starts with AIza.',
            'firebase_project_id.regex' => 'The project ID is lower-case letters, numbers and dashes, e.g. abvp-connect.',
            'firebase_sender_id.regex' => 'The sender ID (project number) is only digits.',
            'firebase_android_app_id.regex' => 'The Android app ID looks like 1:1234567890:android:abc123…',
            'firebase_ios_app_id.regex' => 'The iOS app ID looks like 1:1234567890:ios:abc123…',
        ]);

        $clean = fn (?string $v) => $v === null || trim($v) === '' ? null
            : (preg_match('/content=["\']([^"\']+)["\']/', $v, $m) ? $m[1] : trim($v));
        $values = [];
        foreach (self::KEYS as $field => $key) {
            $values[$key] = in_array($field, ['google_verification', 'bing_verification'], true) ? $clean($data[$field] ?? null) : (trim((string) ($data[$field] ?? '')) ?: null);
        }
        Setting::putMany($values, $request->user()->id);

        return $this->show();
    }
}
