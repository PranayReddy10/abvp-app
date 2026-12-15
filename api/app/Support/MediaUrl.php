<?php

namespace App\Support;

use Illuminate\Support\Facades\Storage;
use Illuminate\Support\Facades\URL;
use Throwable;

/**
 * The link a phone or browser uses to load a private photo, video or PDF.
 *
 * With DigitalOcean Spaces on, it is a direct, private, time-limited Spaces link: the file goes
 * straight from DigitalOcean to the person and the Hostinger server is not touched at all. The
 * link only changes every 6 hours, so phones and browsers cache images instead of downloading them
 * again on every screen. Files still on the server (saved before the switch) keep the old signed
 * server link.
 */
class MediaUrl
{
    private const WINDOW = 21600; // 6 hours

    public static function make(string $route, array $params, ?string $path, int $minutes): string
    {
        if ($path && config('abvp.media_disk') === 'spaces' && ! self::onServer($path)) {
            try {
                // Sign from the start of the current 6-hour window, so the link stays the same for
                // everyone during that window (cacheable) and is always valid for at least $minutes.
                $from = intdiv(now()->timestamp, self::WINDOW) * self::WINDOW;
                $until = \Illuminate\Support\Carbon::createFromTimestamp($from + self::WINDOW + max($minutes, 30) * 60);

                return Storage::disk('spaces')->temporaryUrl($path, $until, [
                    'start_time' => $from,
                    'ResponseCacheControl' => 'private, max-age='.self::WINDOW,
                ]);
            } catch (Throwable) {
                // Fall back to the server link below.
            }
        }

        // "v" changes when the file changes (a new profile photo), so apps that cache by link
        // never show the old photo.
        return URL::temporarySignedRoute($route, now()->addMinutes($minutes), $params + ($path ? ['v' => substr(md5($path), 0, 8)] : []));
    }

    /** A cheap local check (no network): was this file saved on the server before the switch? */
    private static function onServer(string $path): bool
    {
        return Storage::disk('local')->exists($path);
    }
}
