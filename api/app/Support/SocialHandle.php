<?php

namespace App\Support;

/**
 * Instagram and Facebook on a profile. People paste a username, "@username" or a full link;
 * we keep only the username (or a Facebook numeric ID) and build the link ourselves.
 */
class SocialHandle
{
    /** null = clear it; false = not a valid handle. */
    public static function instagram(?string $in): string|false|null
    {
        $v = self::strip($in, ['instagram.com', 'instagr.am']);
        if ($v === null) {
            return null;
        }

        return preg_match('/^[A-Za-z0-9._]{1,30}$/', $v) && ! str_contains($v, '..') ? strtolower($v) : false;
    }

    public static function facebook(?string $in): string|false|null
    {
        $raw = trim((string) $in);
        // facebook.com/profile.php?id=1000123 → the number.
        if (preg_match('/[?&]id=(\d{5,20})/', $raw, $m)) {
            return $m[1];
        }
        $v = self::strip($raw, ['facebook.com', 'fb.com', 'm.facebook.com']);
        if ($v === null) {
            return null;
        }

        return preg_match('/^[A-Za-z0-9.\-]{2,80}$/', $v) ? $v : false;
    }

    public static function instagramUrl(?string $h): ?string
    {
        return $h ? 'https://www.instagram.com/'.$h.'/' : null;
    }

    public static function facebookUrl(?string $h): ?string
    {
        if (! $h) {
            return null;
        }

        return ctype_digit($h) ? 'https://www.facebook.com/profile.php?id='.$h : 'https://www.facebook.com/'.$h;
    }

    /** What the app and website show: the handle and the link. */
    public static function present(?string $instagram, ?string $facebook): array
    {
        return [
            'instagram' => $instagram ? ['handle' => $instagram, 'url' => self::instagramUrl($instagram)] : null,
            'facebook' => $facebook ? ['handle' => $facebook, 'url' => self::facebookUrl($facebook)] : null,
        ];
    }

    private static function strip(?string $in, array $hosts): ?string
    {
        $v = trim((string) $in);
        if ($v === '') {
            return null;
        }
        $v = preg_replace('#^(https?://)?(www\.|m\.)?#i', '', $v);
        foreach ($hosts as $h) {
            if (stripos($v, $h.'/') === 0) {
                $v = substr($v, strlen($h) + 1);
            }
        }
        $v = preg_replace('/[?#].*$/', '', $v);
        $v = trim(ltrim($v, '@'), '/');

        return $v === '' ? null : $v;
    }
}
