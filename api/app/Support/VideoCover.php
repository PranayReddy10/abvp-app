<?php

namespace App\Support;

use App\Services\MediaStorage;
use Illuminate\Support\Facades\Process;
use Illuminate\Support\Facades\Storage;
use Illuminate\Support\Str;
use Throwable;

/**
 * A cover picture for an uploaded video: one frame (about a second in), saved as a JPEG next to
 * the video. Needs ffmpeg on the server; without it videos simply have no cover.
 */
class VideoCover
{
    public static function available(): bool
    {
        static $ok = null;

        return $ok ??= Process::run(['sh', '-c', 'command -v '.escapeshellarg(self::bin())])->successful();
    }

    private static function bin(): string
    {
        return (string) config('abvp.ffmpeg', 'ffmpeg');
    }

    /** From a video file on this machine (e.g. the upload). Returns the saved cover's path, or null. */
    public static function fromFile(string $local, string $videoPath): ?string
    {
        if (! self::available() || ! is_file($local)) {
            return null;
        }
        $out = tempnam(sys_get_temp_dir(), 'cover').'.jpg';
        try {
            foreach (['1', '0'] as $at) {
                $r = Process::timeout(40)->run([
                    self::bin(), '-y', '-loglevel', 'error', '-ss', $at, '-i', $local,
                    '-frames:v', '1', '-vf', 'scale=720:-2', '-q:v', '4', $out,
                ]);
                if ($r->successful() && is_file($out) && filesize($out) > 0) {
                    break;
                }
            }
            if (! is_file($out) || filesize($out) === 0) {
                return null;
            }
            $cover = preg_replace('#^(.*?)([^/]+?)(\.\w+)?$#', '$1covers/$2', $videoPath).'.jpg';
            $disk = MediaStorage::read($videoPath) ?? Storage::disk(config('abvp.media_disk'));
            $disk->put($cover, file_get_contents($out), ['visibility' => 'private']);

            return $cover;
        } catch (Throwable $e) {
            report($e);

            return null;
        } finally {
            @unlink($out);
        }
    }

    /** For a video already saved (in Spaces or on the server): fetch it, make the cover, save it. */
    public static function forStored(string $videoPath): ?string
    {
        if (! self::available()) {
            return null;
        }
        $disk = MediaStorage::read($videoPath);
        if (! $disk) {
            return null;
        }
        $tmp = sys_get_temp_dir().'/'.Str::uuid().'.'.(pathinfo($videoPath, PATHINFO_EXTENSION) ?: 'mp4');
        try {
            $in = $disk->readStream($videoPath);
            if (! $in) {
                return null;
            }
            $outF = fopen($tmp, 'w');
            stream_copy_to_stream($in, $outF);
            fclose($outF);
            if (is_resource($in)) {
                fclose($in);
            }

            return self::fromFile($tmp, $videoPath);
        } catch (Throwable $e) {
            report($e);

            return null;
        } finally {
            @unlink($tmp);
        }
    }
}
