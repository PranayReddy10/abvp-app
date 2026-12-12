<?php

namespace App\Support;

use App\Services\MediaStorage;
use Throwable;

/**
 * Feed-size copies of community photos: at most 1080 px on the longest side, WebP. A phone photo
 * of 0.5–5 MB becomes about 80–200 KB, so the feed loads fast; tapping a photo still opens the
 * full one.
 */
class Thumbnail
{
    public const SIZE = 1080;

    /** Makes the copy next to the original and returns its path, or the original's path when it is already small. */
    public static function make(string $path): ?string
    {
        try {
            $disk = MediaStorage::read($path);
            if (! $disk) {
                return null;
            }
            $bytes = $disk->get($path);
            if (! $bytes) {
                return null;
            }
            $info = @getimagesizefromstring($bytes);
            if (! $info) {
                return null;
            }
            [$w, $h] = $info;
            $orientation = self::orientation($bytes, $info[2] ?? 0);
            // Small enough already: the feed uses the original.
            if (max($w, $h) <= self::SIZE && strlen($bytes) <= 250 * 1024 && $orientation <= 1) {
                return $path;
            }

            @ini_set('memory_limit', '512M');
            $src = @imagecreatefromstring($bytes);
            unset($bytes);
            if (! $src) {
                return null;
            }
            $src = self::rotate($src, $orientation);
            $w = imagesx($src);
            $h = imagesy($src);
            $scale = min(1, self::SIZE / max($w, $h));
            $nw = max(1, (int) round($w * $scale));
            $nh = max(1, (int) round($h * $scale));
            $dst = imagecreatetruecolor($nw, $nh);
            imagefill($dst, 0, 0, imagecolorallocate($dst, 255, 255, 255)); // transparent PNGs on white
            imagecopyresampled($dst, $src, 0, 0, 0, 0, $nw, $nh, $w, $h);
            imagedestroy($src);

            ob_start();
            function_exists('imagewebp') ? imagewebp($dst, null, 78) : imagejpeg($dst, null, 80);
            $out = ob_get_clean();
            imagedestroy($dst);

            $thumb = preg_replace('#^(.*?)([^/]+?)(\.\w+)?$#', '$1thumbs/$2', $path).(function_exists('imagewebp') ? '.webp' : '.jpg');
            $disk->put($thumb, $out, ['visibility' => 'private']);

            return $thumb;
        } catch (Throwable $e) {
            report($e);

            return null;
        }
    }

    /** Thumbnails for a post's photos, made where missing. Saves them on the post. */
    public static function forPost(\App\Models\Post $post): array
    {
        $photos = $post->photos ?? [];
        $thumbs = $post->photo_thumbs ?? [];
        $changed = false;
        foreach ($photos as $i => $p) {
            if (empty($thumbs[$i]) && ($t = self::make($p))) {
                $thumbs[$i] = $t;
                $changed = true;
            }
        }
        if ($changed) {
            ksort($thumbs);
            $post->forceFill(['photo_thumbs' => $thumbs])->saveQuietly();
        }

        return $thumbs;
    }

    /** Removes the copies (not the originals) when a post goes. */
    public static function delete(array $thumbs, array $photos): void
    {
        foreach ($thumbs as $t) {
            if ($t && ! in_array($t, $photos, true)) {
                rescue(fn () => MediaStorage::read($t)?->delete($t), null, false);
            }
        }
    }

    private static function orientation(string $bytes, int $type): int
    {
        if ($type !== IMAGETYPE_JPEG || ! function_exists('exif_read_data')) {
            return 1;
        }
        $exif = @exif_read_data('data://image/jpeg;base64,'.base64_encode($bytes));

        return (int) ($exif['Orientation'] ?? 1);
    }

    private static function rotate(\GdImage $img, int $o): \GdImage
    {
        if (in_array($o, [2, 4, 5, 7], true)) {
            imageflip($img, IMG_FLIP_HORIZONTAL);
        }
        $angle = match ($o) { 3, 4 => 180, 5, 6 => -90, 7, 8 => 90, default => 0 };

        return $angle ? imagerotate($img, $angle, 0) : $img;
    }
}
