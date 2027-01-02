<?php

namespace App\Services;

use App\Models\AppNotification;
use App\Models\User;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Schema;

/**
 * Sign-in history, daily activity and IP blocking. Everything here is best effort:
 * a problem never stops someone signing in or using the app.
 */
class Security
{
    public const BLOCKED_CACHE = 'security.blocked_ips';

    public static function ready(): bool
    {
        if (Cache::get('security.ready')) {
            return true;
        }
        $ok = Schema::hasTable('login_events') && Schema::hasTable('blocked_ips') && Schema::hasTable('user_active_days');
        if ($ok) {
            Cache::put('security.ready', true, now()->addDay());
        }

        return $ok;
    }

    /** Platforms as admins see them. "app" is an app version from before Android and iPhone were told apart. */
    public const PLATFORMS = ['android' => 'Android app', 'ios' => 'iPhone app', 'app' => 'App (older version)', 'website' => 'Website', 'admin' => 'Admin panel'];

    /**
     * Where a request comes from: android, ios, website, admin, or app (older app versions).
     * The app sends X-Platform on every request (and device_name when signing in); the website and admin
     * send device_name when signing in, which becomes the name of their sign-in token.
     */
    public static function platform(Request $request): string
    {
        $h = strtolower((string) $request->header('X-Platform', ''));
        if (in_array($h, ['android', 'ios'], true)) {
            return $h;
        }
        $d = strtolower((string) ($request->input('device_name') ?: rescue(fn () => $request->user()?->currentAccessToken()?->name, null, false) ?: ''));

        return match (true) {
            str_contains($d, 'admin') => 'admin',
            $d === 'web' || $h === 'web' => 'website',
            $d === 'android', $d === 'ios' => $d,
            default => 'app',
        };
    }

    /**
     * The app build and version a phone sends with each request (X-App-Build, X-App-Version).
     * Null for the website and admin. Apps before 1.3.8 send only the build number.
     *
     * @return array{0: ?int, 1: ?string}
     */
    public static function appVersion(Request $request): array
    {
        $b = (string) $request->header('X-App-Build', '');
        $v = (string) $request->header('X-App-Version', '');

        return [
            preg_match('/^\d{1,6}$/', $b) ? (int) $b : null,
            preg_match('/^\d{1,3}(\.\d{1,3}){0,3}$/', $v) ? $v : null,
        ];
    }

    /** Remembers that this person uses this platform (at most every few minutes per person), and which app version. */
    public static function markPlatform(int $userId, string $platform, ?int $build = null, ?string $version = null): void
    {
        // A new app version is recorded straight away; otherwise at most every 10 minutes.
        if (! Cache::add("platform:$userId:$platform:".($build ?? '-'), 1, 600)) {
            return;
        }
        rescue(function () use ($userId, $platform, $build, $version) {
            if (! Schema::hasTable('user_platforms')) {
                return;
            }
            $extra = $build !== null && Schema::hasColumn('user_platforms', 'app_build')
                ? ['app_build' => $build, 'app_version' => $version] : [];
            $n = DB::table('user_platforms')->where('user_id', $userId)->where('platform', $platform)->update(['last_seen_at' => now()] + $extra);
            if ($n === 0) {
                DB::table('user_platforms')->insertOrIgnore(['user_id' => $userId, 'platform' => $platform, 'first_seen_at' => now(), 'last_seen_at' => now()] + $extra);
            }
        }, null, false);
    }

    /** "1.3.8 (38)", "Build 37", or null when unknown. */
    public static function versionLabel(?int $build, ?string $version): ?string
    {
        if ($build === null) {
            return null;
        }

        return $version ? "$version ($build)" : "Build $build";
    }

    /** @return list<array{platform: string, label: string, first_seen_at: ?string, last_seen_at: ?string}> newest first */
    public static function platformsOf(int $userId): array
    {
        if (! Schema::hasTable('user_platforms')) {
            return [];
        }

        return DB::table('user_platforms')->where('user_id', $userId)->orderByDesc('last_seen_at')->get()->map(fn ($r) => [
            'platform' => $r->platform,
            'label' => self::PLATFORMS[$r->platform] ?? $r->platform,
            'version' => self::versionLabel(isset($r->app_build) ? (int) $r->app_build : null, $r->app_version ?? null),
            'first_seen_at' => $r->first_seen_at ? \Illuminate\Support\Carbon::parse($r->first_seen_at)->toIso8601String() : null,
            'last_seen_at' => $r->last_seen_at ? \Illuminate\Support\Carbon::parse($r->last_seen_at)->toIso8601String() : null,
        ])->all();
    }

    public static function mask(?string $login): ?string
    {
        if (! $login) {
            return null;
        }
        $login = trim($login);
        if (str_contains($login, '@')) {
            [$a, $b] = explode('@', $login, 2);

            return mb_substr(mb_substr($a, 0, 2).'***@'.$b, 0, 40);
        }
        $d = preg_replace('/\D/', '', $login);

        return strlen($d) >= 6 ? substr($d, 0, 2).str_repeat('x', max(0, strlen($d) - 5)).substr($d, -3) : null;
    }

    /** One sign-in attempt. On success: last IP, active today, and a "new sign-in" alert for a new IP. */
    public static function recordLogin(Request $request, ?User $user, string $method, bool $success = true, ?string $reason = null, ?string $login = null): void
    {
        rescue(function () use ($request, $user, $method, $success, $reason, $login) {
            if (! self::ready()) {
                return;
            }
            $ip = $request->ip();
            $isNewPlace = $success && $user && $ip
                && DB::table('login_events')->where('user_id', $user->id)->where('success', true)->exists()
                && ! DB::table('login_events')->where('user_id', $user->id)->where('success', true)->where('ip', $ip)->exists();

            DB::table('login_events')->insert([
                'user_id' => $user?->id,
                'login' => self::mask($login ?? $user?->mobile),
                'method' => $method,
                'success' => $success,
                'reason' => $reason,
                'ip' => $ip,
                'platform' => self::platform($request),
                'device' => mb_substr((string) $request->input('device_name', ''), 0, 60) ?: null,
                'user_agent' => mb_substr((string) $request->userAgent(), 0, 255) ?: null,
                'created_at' => now(),
            ]);

            if ($success && $user) {
                $user->forceFill(['last_ip' => $ip, 'last_seen_at' => now()])->saveQuietly();
                self::markActive($user->id);
                self::markPlatform($user->id, self::platform($request));
                if ($isNewPlace) {
                    AppNotification::sendMany([$user->id], 'security_new_sign_in', 'New sign-in to your account',
                        'Signed in on '.match (self::platform($request)) { 'android' => 'an Android phone', 'ios' => 'an iPhone', 'website' => 'the website', 'admin' => 'the admin panel', default => 'the app' }.' at '.now()->timezone('Asia/Kolkata')->format('j M, g:i A')
                        .'. If this was not you, change your password and tell the help desk.');
                }
            }
        }, null, true);
    }

    /** Counts the person as active today (once per day per person). */
    public static function markActive(int $userId): void
    {
        $day = now()->timezone('Asia/Kolkata')->toDateString();
        if (Cache::add("active:$userId:$day", 1, now()->addHours(26))) {
            rescue(fn () => DB::table('user_active_days')->insertOrIgnore(['user_id' => $userId, 'day' => $day]), null, false);
        }
    }

    /** @return array<string, ?string> ip => expires_at (null = for good) */
    public static function blockedIps(): array
    {
        if (! self::ready()) {
            return [];
        }

        return Cache::remember(self::BLOCKED_CACHE, 300, fn () => DB::table('blocked_ips')
            ->where(fn ($q) => $q->whereNull('expires_at')->orWhere('expires_at', '>', now()))
            ->pluck('expires_at', 'ip')->all());
    }

    public static function isBlocked(?string $ip): bool
    {
        if (! $ip) {
            return false;
        }
        $list = self::blockedIps();
        if (! array_key_exists($ip, $list)) {
            return false;
        }
        $until = $list[$ip];

        return $until === null || now()->lt($until);
    }

    /**
     * Where IP addresses are (city, region, country). Looked up when an admin opens the list – never
     * during sign-in – and remembered for 30 days. Private and local addresses are skipped.
     *
     * @param  array<int, string>  $ips
     * @return array<string, array{country: ?string, region: ?string, city: ?string, isp: ?string}>
     */
    public static function locate(array $ips): array
    {
        $ips = array_values(array_unique(array_filter($ips)));
        if (! $ips || ! Schema::hasTable('ip_locations')) {
            return [];
        }
        $known = DB::table('ip_locations')->whereIn('ip', $ips)->where('looked_up_at', '>', now()->subDays(30))->get()->keyBy('ip');
        $public = fn (string $ip) => filter_var($ip, FILTER_VALIDATE_IP, FILTER_FLAG_NO_PRIV_RANGE | FILTER_FLAG_NO_RES_RANGE) !== false;
        $missing = array_values(array_filter($ips, fn ($ip) => ! $known->has($ip) && $public($ip)));

        if ($missing && config('abvp.ip_lookup', true)) {
            rescue(function () use ($missing, &$known) {
                // ip-api.com batch: up to 100 addresses per call, free, no key.
                $res = Http::timeout(4)->post('http://ip-api.com/batch?fields=status,query,country,regionName,city,isp', array_slice($missing, 0, 100));
                foreach ((array) $res->json() as $r) {
                    if (($r['status'] ?? '') !== 'success') {
                        continue;
                    }
                    $row = ['ip' => $r['query'], 'country' => $r['country'] ?? null, 'region' => $r['regionName'] ?? null,
                        'city' => $r['city'] ?? null, 'isp' => mb_substr((string) ($r['isp'] ?? ''), 0, 120) ?: null, 'looked_up_at' => now()];
                    DB::table('ip_locations')->updateOrInsert(['ip' => $row['ip']], $row);
                    $known[$row['ip']] = (object) $row;
                }
            }, null, false);
        }

        $out = [];
        foreach ($ips as $ip) {
            $l = $known[$ip] ?? null;
            $out[$ip] = $public($ip)
                ? ['country' => $l->country ?? null, 'region' => $l->region ?? null, 'city' => $l->city ?? null, 'isp' => $l->isp ?? null]
                : ['country' => null, 'region' => null, 'city' => 'Local network', 'isp' => null];
        }

        return $out;
    }

    /** Keeps the history small: sign-ins 180 days, activity 400 days. Runs at most once a day. */
    public static function prune(): void
    {
        if (! self::ready() || ! Cache::add('security.pruned:'.now()->toDateString(), 1, now()->addDay())) {
            return;
        }
        rescue(function () {
            DB::table('login_events')->where('created_at', '<', now()->subDays(180))->delete();
            DB::table('user_active_days')->where('day', '<', now()->subDays(400)->toDateString())->delete();
            DB::table('blocked_ips')->whereNotNull('expires_at')->where('expires_at', '<', now()->subDays(30))->delete();
        }, null, false);
    }
}
