<?php

namespace App\Http\Controllers\Api\V1;

use App\Http\Controllers\Controller;
use App\Models\Post;
use App\Services\MediaStorage;
use Illuminate\Support\Str;

/**
 * What a shared post link shows in WhatsApp, Facebook, X and search results. Only posts meant for
 * all members, live and from an active account, show their text and photo; anything else (district
 * or Vibhag posts, hidden or waiting posts) gets a plain ABVP Connect card, so nothing private leaks.
 */
class ShareController extends Controller
{
    public const SITE = 'https://abvpconnect.org';

    public function post(int $id)
    {
        $p = $this->shareable($id);
        $url = self::SITE.'/community/post/'.$id;
        if (! $p) {
            return $this->ok([
                'public' => false, 'url' => $url,
                'title' => 'A post on ABVP Connect',
                'description' => 'Sign in to ABVP Connect to see this post from the ABVP community.',
                'image' => self::SITE.'/og-image.jpg', 'image_alt' => 'ABVP Connect',
            ]);
        }

        $src = $p->original && ! $p->body ? $p->original : $p; // a plain repost previews the original
        $author = $src->author?->profile?->full_name ?: $src->author?->name ?: 'A member';
        $text = trim(preg_replace('/\s+/u', ' ', (string) $src->body));
        $video = $src->videoList()[0] ?? null;
        $image = ! empty($src->photos)
            ? route('share.postImage', ['id' => $src->id])
            : ($video['thumb_url'] ?? self::SITE.'/og-image.jpg');

        return $this->ok([
            'public' => true,
            'url' => $url,
            'title' => Str::limit($text !== '' ? "$author: $text" : "$author on ABVP Connect", 70, '…'),
            'description' => $text !== '' ? Str::limit($text, 200, '…') : ($video ? 'Watch the video on ABVP Connect.' : 'See the photos on ABVP Connect.'),
            'image' => $image,
            'image_alt' => $text !== '' ? Str::limit($text, 100, '…') : "Post by $author",
            'author' => $author,
            'published_at' => $src->created_at->toIso8601String(),
            'has_video' => (bool) $video,
            'photos' => count($src->photos ?? []),
        ]);
    }

    /** The first photo of a shareable post, for link previews (cached by WhatsApp and others). */
    public function image(int $id)
    {
        $p = $this->shareable($id);
        $path = $p?->photos[0] ?? null;
        $disk = $path ? MediaStorage::read($path) : null;
        abort_unless($disk !== null, 404);
        if (! MediaStorage::isLocal($disk)) {
            return redirect()->away($disk->temporaryUrl($path, now()->addHours(6)), 302, ['Cache-Control' => 'public, max-age=3600']);
        }

        return response()->file($disk->path($path), ['Cache-Control' => 'public, max-age=86400']);
    }

    private function shareable(int $id): ?Post
    {
        $p = Post::with('author.profile', 'original.author.profile')->find($id);
        if (! $p || $p->hidden_at || $p->audience !== 'members' || $p->author?->status !== 'active') {
            return null;
        }
        if ($p->original && ! $p->body && ($p->original->hidden_at || $p->original->audience !== 'members')) {
            return null;
        }

        return $p;
    }
}
