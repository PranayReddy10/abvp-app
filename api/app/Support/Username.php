<?php

namespace App\Support;

use App\Models\MemberProfile;
use Illuminate\Support\Str;

/**
 * Instagram-style usernames: abvpconnect.org/@sumanth.neriya.
 * 3–30 characters: lowercase letters, digits, dots and underscores; not starting or ending
 * with a dot, no two dots together, not only digits. The ABVP member number stays as well.
 */
class Username
{
    public const PATTERN = '/^(?!.*\.\.)(?![.])(?!.*[.]$)(?![0-9._]+$)[a-z0-9._]{3,30}$/';

    /** Words that are pages of the website, or that would look official. */
    public const RESERVED = [
        'abvp', 'abvpconnect', 'admin', 'administrator', 'api', 'app', 'apps', 'about', 'blocked', 'community',
        'conference', 'delegate', 'delete-account', 'events', 'explore', 'guide', 'help', 'helpdesk', 'home',
        'login', 'logout', 'me', 'members', 'moderator', 'official', 'people', 'privacy', 'register', 'reels',
        'root', 'search', 'settings', 'signup', 'support', 'staff', 'team', 'terms', 'test', 'www', 'abvp.official',
    ];

    public static function valid(string $u): bool
    {
        return (bool) preg_match(self::PATTERN, $u) && ! in_array($u, self::RESERVED, true);
    }

    /** "@Sumanth.Neriya " → "sumanth.neriya". */
    public static function clean(?string $u): string
    {
        return Str::lower(ltrim(trim((string) $u), '@'));
    }

    public static function taken(string $u, ?int $exceptProfileId = null): bool
    {
        return MemberProfile::where('username', $u)->when($exceptProfileId, fn ($q) => $q->where('id', '!=', $exceptProfileId))->exists();
    }

    /** A free username made from the person's name: "Sumanth Neriya" → sumanth.neriya (or sumanth.neriya2…). */
    public static function suggest(?string $name, ?int $exceptProfileId = null): string
    {
        $base = Str::lower(Str::ascii((string) $name));
        $base = preg_replace('/[^a-z0-9]+/', '.', $base);
        $base = trim(preg_replace('/\.{2,}/', '.', $base), '.');
        $base = substr($base, 0, 24);
        $base = rtrim($base, '.');
        if (strlen($base) < 3 || preg_match('/^[0-9.]+$/', $base)) {
            $base = 'member'.($base !== '' ? '.'.$base : '');
            $base = rtrim(substr($base, 0, 24), '.');
        }
        $try = $base;
        for ($i = 2; ! self::valid($try) || self::taken($try, $exceptProfileId); $i++) {
            $try = $base.$i;
            if ($i > 500) {
                $try = $base.'.'.Str::lower(Str::random(5));
            }
        }

        return $try;
    }
}
