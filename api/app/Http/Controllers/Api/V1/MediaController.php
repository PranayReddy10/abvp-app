<?php

namespace App\Http\Controllers\Api\V1;

use App\Http\Controllers\Controller;
use App\Models\ActivityReport;
use App\Models\Circular;
use App\Models\MemberProfile;
use App\Services\MediaStorage;

/** Streams private photos through short-lived signed URLs. */
class MediaController extends Controller
{
    public function photo(MemberProfile $profile)
    {
        abort_unless($profile->photo_path, 404);

        return $this->stream($profile->photo_path);
    }

    public function circular(Circular $circular)
    {
        return $this->stream($circular->attachment_path);
    }

    public function post(\App\Models\Post $post, int $index)
    {
        return $this->stream($post->photos[$index] ?? null);
    }

    /** The feed-size copy, made now if this older post does not have one yet; the original if that fails. */
    public function postThumb(\App\Models\Post $post, int $index)
    {
        abort_unless(isset($post->photos[$index]), 404);
        $thumb = ($post->photo_thumbs ?? [])[$index] ?? (\App\Support\Thumbnail::forPost($post)[$index] ?? null);

        return $this->stream($thumb && MediaStorage::read($thumb) ? $thumb : $post->photos[$index]);
    }

    public function eventCover(\App\Models\Event $event)
    {
        return $this->stream($event->cover_path);
    }

    public function campusMap(\App\Models\Event $event)
    {
        return $this->stream($event->campus_map_path);
    }

    public function guide(\App\Models\GuideItem $item, int $index)
    {
        return $this->stream($item->photos[$index] ?? null);
    }

    /** Videos need byte ranges so players can seek: a real file response, or a short-lived Spaces link. */
    public function guideVideo(\App\Models\GuideItem $item, int $index)
    {
        $path = $item->videos[$index]['path'] ?? null;
        $disk = $path ? MediaStorage::read($path) : null;
        abort_unless($disk !== null, 404);

        return $this->serve($disk, $path, 120);
    }

    public function postVideo(\App\Models\Post $post, int $index)
    {
        $path = $post->videos[$index]['path'] ?? null;
        $disk = $path ? MediaStorage::read($path) : null;
        abort_unless($disk !== null, 404);

        return $this->serve($disk, $path, 120);
    }

    public function postVideoCover(\App\Models\Post $post, int $index)
    {
        return $this->stream($post->videos[$index]['cover'] ?? null);
    }

    public function report(ActivityReport $report, int $index)
    {
        return $this->stream($report->photos[$index] ?? null);
    }

    private function stream(?string $path)
    {
        // Files saved before a switch to Spaces are still read from the server.
        $disk = $path ? MediaStorage::read($path) : null;
        abort_unless($disk !== null, 404);

        return $this->serve($disk, $path, 60);
    }

    /**
     * Files in DigitalOcean Spaces go straight from DigitalOcean to the phone or browser through a
     * short-lived private link – the server never downloads them. Files still on the server are sent
     * from here (with byte ranges, so videos can seek).
     */
    private function serve(\Illuminate\Contracts\Filesystem\Filesystem $disk, string $path, int $minutes)
    {
        if (! MediaStorage::isLocal($disk)) {
            return redirect()->away($disk->temporaryUrl($path, now()->addMinutes($minutes)), 302, ['Cache-Control' => 'private, max-age='.(($minutes - 5) * 60)]);
        }

        return response()->file($disk->path($path), ['Cache-Control' => 'private, max-age=1800']);
    }
}
