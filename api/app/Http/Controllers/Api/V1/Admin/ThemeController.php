<?php

namespace App\Http\Controllers\Api\V1\Admin;

use App\Http\Controllers\Controller;
use App\Models\Setting;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Storage;
use Illuminate\Support\Str;

/**
 * Settings → Occasion theme: dresses the top of the app and website home for a conference
 * or a festival (like shopping apps do at Diwali or Christmas). The header behind the
 * member's name takes the theme colours, a skyline picture along its bottom edge and an
 * optional marigold garland. Admin picks a ready-made design or uploads their own picture,
 * with a festive line, an optional link and dates. No app update needed.
 */
class ThemeController extends Controller
{
    /** Ready-made designs: a transparent skyline picture and the header colours. */
    public const PRESETS = [
        'telangana' => [
            'label' => 'Telangana heritage – Kakatiya Kala Thoranam, Statue of Equality, Rani Rudrama Devi, Bathukamma',
            'image' => '/themes/telangana-sunset-skyline.webp',
            'ratio' => 617 / 997,
            'garland' => true,
            'garland_image' => '/themes/telangana-lights.webp',
            'title' => 'Swagatam to Bhagyanagar',
            'subtitle' => 'The land of the Kakatiyas welcomes you to the conference',
            'top' => '#a02000',
            'bottom' => '#cc3a03',
            'ground' => '#1e0600',
        ],
        'custom' => [
            'label' => 'Your own picture (upload)',
            'ground' => null,
            'image' => null,
            'ratio' => null,
            'garland' => false,
            'garland_image' => '/themes/marigold-garland.png',
            'title' => '',
            'subtitle' => '',
            'top' => '#7a1f0e',
            'bottom' => '#e8590c',
        ],
    ];

    private static function color(?string $c, string $d): string
    {
        return $c && preg_match('/^#[0-9a-fA-F]{6}$/', $c) ? $c : $d;
    }

    /** What the app and website show, or null when no theme is on right now. */
    public static function current(bool $forAdmin = false): ?array
    {
        $s = Setting::allValues();
        $key = array_key_exists($s['theme.preset'] ?? '', self::PRESETS) ? $s['theme.preset'] : 'telangana';
        $p = self::PRESETS[$key];
        $from = $s['theme.from'] ?? null;
        $until = $s['theme.until'] ?? null;
        $on = ($s['theme.on'] ?? '0') === '1';
        $custom = $s['theme.banner_path'] ?? null;
        $image = $key === 'custom'
            ? ($custom ? url('/api/v1/theme/banner').'?v='.($s['theme.banner_version'] ?? '1') : null)
            : rtrim((string) config('abvp.web_url', 'https://abvpconnect.org'), '/').$p['image'];
        $live = $on && $image !== null && (! $from || now()->gte($from)) && (! $until || now()->lt($until));
        if (! $live && ! $forAdmin) {
            return null;
        }
        $title = trim((string) ($s['theme.title'] ?? ''));
        $web = rtrim((string) config('abvp.web_url', 'https://abvpconnect.org'), '/');
        $garland = ($s['theme.garland'] ?? ($p['garland'] ? '1' : '0')) === '1';
        $subtitle = trim((string) ($s['theme.subtitle'] ?? ''));

        return [
            'id' => $key.'-'.($s['theme.updated'] ?? '0'),
            'on' => $on,
            'live' => $live,
            'preset' => $key,
            'image_url' => $image,
            'garland' => $garland,
            'garland_url' => $garland ? $web.$p['garland_image'] : null,
            'ratio' => $p['ratio'],
            'title' => $title !== '' ? $title : $p['title'],
            'subtitle' => $subtitle !== '' ? $subtitle : $p['subtitle'],
            'link' => $s['theme.link'] ?? null,
            'link_label' => $s['theme.link_label'] ?? null,
            'top' => self::color($s['theme.top'] ?? null, $p['top']),
            'bottom' => self::color($s['theme.bottom'] ?? null, $p['bottom']),
            'ground' => $p['ground'],
            'from' => $from,
            'until' => $until,
            'web' => ($s['theme.web'] ?? '1') === '1',
            'app' => ($s['theme.app'] ?? '1') === '1',
            'has_custom_banner' => $custom !== null,
        ];
    }

    /** The uploaded banner (no sign-in, cached). */
    public function banner()
    {
        $path = Setting::value('theme.banner_path');
        $disk = Storage::disk(config('abvp.media_disk'));
        abort_unless($path && $disk->exists($path), 404);

        return response($disk->get($path), 200, [
            'Content-Type' => $disk->mimeType($path) ?: 'image/jpeg',
            'Cache-Control' => 'public, max-age=31536000, immutable',
        ]);
    }

    public function show()
    {
        $this->authorizeIn('settings.manage');

        return $this->ok([
            'theme' => self::current(true),
            'presets' => collect(self::PRESETS)->map(fn ($p, $k) => [
                'key' => $k, 'label' => $p['label'], 'title' => $p['title'], 'subtitle' => $p['subtitle'],
                'image_url' => $p['image'] ? rtrim((string) config('abvp.web_url', 'https://abvpconnect.org'), '/').$p['image'] : null,
                'garland' => $p['garland'], 'top' => $p['top'], 'bottom' => $p['bottom'],
            ])->values(),
        ]);
    }

    public function update(Request $request)
    {
        $this->authorizeIn('settings.manage');
        $d = $request->validate([
            'on' => ['required', 'boolean'],
            'preset' => ['required', 'in:'.implode(',', array_keys(self::PRESETS))],
            'title' => ['nullable', 'string', 'max:60'],
            'subtitle' => ['nullable', 'string', 'max:120'],
            'link' => ['nullable', 'string', 'max:300', 'regex:#^(https://\S+|/[A-Za-z0-9/_\-@.?=&]*)$#'],
            'link_label' => ['nullable', 'string', 'max:30'],
            'from' => ['nullable', 'date'],
            'until' => ['nullable', 'date', 'after:from'],
            'web' => ['nullable', 'boolean'],
            'app' => ['nullable', 'boolean'],
            'garland' => ['nullable', 'boolean'],
            'top' => ['nullable', 'regex:/^#[0-9a-fA-F]{6}$/'],
            'bottom' => ['nullable', 'regex:/^#[0-9a-fA-F]{6}$/'],
        ], ['link.regex' => 'Use a full https:// link or a page like /guide.']);
        if ($d['on'] && $d['preset'] === 'custom' && ! Setting::value('theme.banner_path')) {
            throw new \App\Support\ApiException('NO_BANNER', 'Upload your picture first.', 422);
        }
        Setting::putMany([
            'theme.on' => $d['on'] ? '1' : '0',
            'theme.preset' => $d['preset'],
            'theme.title' => $d['title'] ?? null,
            'theme.subtitle' => $d['subtitle'] ?? null,
            'theme.link' => ($d['link'] ?? null) ?: null,
            'theme.link_label' => ($d['link_label'] ?? null) ?: null,
            'theme.from' => isset($d['from']) ? \Illuminate\Support\Carbon::parse($d['from'])->toIso8601String() : null,
            'theme.until' => isset($d['until']) ? \Illuminate\Support\Carbon::parse($d['until'])->toIso8601String() : null,
            'theme.web' => ($d['web'] ?? true) ? '1' : '0',
            'theme.app' => ($d['app'] ?? true) ? '1' : '0',
            'theme.garland' => array_key_exists('garland', $d) && $d['garland'] !== null ? ($d['garland'] ? '1' : '0') : null,
            'theme.top' => ($d['top'] ?? null) ?: null,
            'theme.bottom' => ($d['bottom'] ?? null) ?: null,
            'theme.updated' => (string) now()->timestamp,
        ], $request->user()->id);

        return $this->ok(self::current(true));
    }

    public function upload(Request $request)
    {
        $this->authorizeIn('settings.manage');
        $request->validate([
            'banner' => ['required', 'file', 'mimes:png,webp,jpg,jpeg', 'max:3072', 'dimensions:min_width=1000,min_height=200'],
        ], [
            'banner.dimensions' => 'Use a wide picture at least 1000 × 200 pixels (1500 × 490 with a see-through PNG background looks best).',
            'banner.max' => 'The banner can be up to 3 MB.',
        ]);
        $old = Setting::value('theme.banner_path');
        $path = $request->file('banner')->storeAs('brand', 'theme-'.Str::random(10).'.'.$request->file('banner')->extension(),
            ['disk' => config('abvp.media_disk'), 'visibility' => 'private']);
        Setting::putMany([
            'theme.banner_path' => $path,
            'theme.banner_version' => substr(sha1($path), 0, 10),
            'theme.updated' => (string) now()->timestamp,
        ], $request->user()->id);
        if ($old && $old !== $path) {
            Storage::disk(config('abvp.media_disk'))->delete($old);
        }

        return $this->ok(self::current(true));
    }
}
