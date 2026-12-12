<?php

namespace App\Http\Controllers\Api\V1\Admin;

use App\Http\Controllers\Controller;
use App\Models\Setting;
use App\Support\ApiException;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Storage;
use Illuminate\Support\Str;

/**
 * Settings → Logo & app icon.
 *  - Logo: an image admins upload, shown inside the app (opening screen, sign-in, headers)
 *    and on the website. Changes without a new app build. Empty = the built-in ABVP emblem.
 *  - App icon: which home-screen icon the app uses. Phones only allow icons built into the
 *    app, so this picks one of ICONS; a new design needs a new app build.
 */
class BrandingController extends Controller
{
    public const ICONS = ['default', 'night', 'tiranga', 'utsav', 'adhiveshan'];

    public static function current(): array
    {
        $s = Setting::allValues();
        $path = $s['brand.logo_path'] ?? null;
        $icon = $s['brand.app_icon'] ?? 'default';

        return [
            // Public, cacheable link; the version changes whenever a new logo is uploaded.
            'logo_url' => $path ? url('/api/v1/brand/logo').'?v='.($s['brand.logo_version'] ?? '1') : null,
            'logo_version' => $path ? ($s['brand.logo_version'] ?? '1') : null,
            'app_icon' => in_array($icon, self::ICONS, true) ? $icon : 'default',
        ];
    }

    /** The uploaded logo itself, for the app and the website (no sign-in). */
    public function logo()
    {
        $path = Setting::value('brand.logo_path');
        $disk = Storage::disk(config('abvp.media_disk'));
        if (! $path || ! $disk->exists($path)) {
            abort(404);
        }

        return response($disk->get($path), 200, [
            'Content-Type' => $disk->mimeType($path) ?: 'image/png',
            'Cache-Control' => 'public, max-age=31536000, immutable',
        ]);
    }

    public function show()
    {
        $this->authorizeIn('settings.manage');

        return $this->ok(self::current());
    }

    public function uploadLogo(Request $request)
    {
        $this->authorizeIn('settings.manage');
        $request->validate([
            'logo' => ['required', 'file', 'mimes:png,jpg,jpeg,webp', 'max:2048', 'dimensions:min_width=256,min_height=256'],
        ], [
            'logo.dimensions' => 'Use an image at least 256 × 256 pixels (512 × 512 or larger looks best).',
            'logo.max' => 'The logo can be up to 2 MB.',
        ]);
        $file = $request->file('logo');
        [$w, $h] = getimagesize($file->getRealPath()) ?: [0, 0];
        if ($w && $h && max($w, $h) / min($w, $h) > 1.25) {
            throw new ApiException('LOGO_SHAPE', 'Use a square logo (the same width and height). It is shown in a circle.', 422);
        }

        $old = Setting::value('brand.logo_path');
        $path = $file->storeAs('brand', 'logo-'.Str::random(10).'.'.$file->extension(),
            ['disk' => config('abvp.media_disk'), 'visibility' => 'private']);
        Setting::putMany([
            'brand.logo_path' => $path,
            'brand.logo_version' => substr(sha1($path), 0, 10),
        ], $request->user()->id);
        if ($old && $old !== $path) {
            Storage::disk(config('abvp.media_disk'))->delete($old);
        }

        return $this->ok(self::current());
    }

    public function removeLogo(Request $request)
    {
        $this->authorizeIn('settings.manage');
        $old = Setting::value('brand.logo_path');
        Setting::putMany(['brand.logo_path' => null, 'brand.logo_version' => null], $request->user()->id);
        if ($old) {
            Storage::disk(config('abvp.media_disk'))->delete($old);
        }

        return $this->ok(self::current());
    }

    public function setIcon(Request $request)
    {
        $this->authorizeIn('settings.manage');
        $data = $request->validate(['app_icon' => ['required', 'string', 'in:'.implode(',', self::ICONS)]]);
        Setting::putMany(['brand.app_icon' => $data['app_icon']], $request->user()->id);

        return $this->ok(self::current());
    }
}
