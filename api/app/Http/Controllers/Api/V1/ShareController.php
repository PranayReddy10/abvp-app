<?php

namespace App\Http\Controllers\Api\V1;

use App\Http\Controllers\Controller;
use App\Models\MemberProfile;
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
            'text' => $text !== '' ? $text : null,
            'member_id' => $src->author?->profile?->member_id,
            'username' => $src->author?->profile?->username,
            'author_url' => $src->author?->profile ? self::SITE.$src->author->profile->profilePath() : null,
            'photos' => count($src->photos ?? []),
            // Every photo, so Facebook/X/Google can show them all, like Instagram's carousel.
            'images' => collect(range(0, max(0, count($src->photos ?? []) - 1)))->filter(fn ($i) => ! empty($src->photos[$i] ?? null))
                ->map(fn ($i) => route('share.postImage', ['id' => $src->id, 'n' => $i]))->values()->all(),
            // Uploaded videos play inside Facebook/X previews; YouTube links are shown as YouTube.
            'video' => $video ? [
                'kind' => $video['kind'],
                'url' => $video['kind'] === 'file' ? route('share.postVideo', ['id' => $src->id]) : $video['url'],
                'youtube_id' => $video['youtube_id'],
                'thumb_url' => $video['thumb_url'] ?? (! empty($src->photos) ? route('share.postImage', ['id' => $src->id]) : null),
            ] : null,
            'likes' => (int) $src->likes_count,
            'comments' => $src->comments()->count(),
            'views' => (int) ($src->views_count ?? 0),
            'modified_at' => ($src->updated_at ?? $src->created_at)->toIso8601String(),
            'tags' => array_values(array_unique(array_map(fn ($t) => mb_strtolower($t), self::tags($text)))),
        ]);
    }

    /** #hashtags in a post. */
    public static function tags(string $text): array
    {
        preg_match_all('/#([\p{L}\p{M}\p{N}_]{2,40})/u', $text, $m);

        return $m[1] ?? [];
    }

    /** A shareable post's photo (the first, or ?n=2 …), for link previews (cached by WhatsApp and others). */
    public function image(int $id)
    {
        $p = $this->shareable($id);
        $p = $p && $p->original && ! $p->body ? $p->original : $p;
        $n = max(0, min(9, (int) request()->query('n', 0)));
        $path = $p?->photos[$n] ?? null;
        $disk = $path ? MediaStorage::read($path) : null;
        abort_unless($disk !== null, 404);
        if (! MediaStorage::isLocal($disk)) {
            return redirect()->away($disk->temporaryUrl($path, now()->addHours(6)), 302, ['Cache-Control' => 'public, max-age=3600']);
        }

        return response()->file($disk->path($path), ['Cache-Control' => 'public, max-age=86400']);
    }

    /** An uploaded video of a shareable post, for players in Facebook/X previews and Google video results. */
    public function video(int $id)
    {
        $p = $this->shareable($id);
        $p = $p && $p->original && ! $p->body ? $p->original : $p;
        $i = collect($p?->videos ?? [])->search(fn ($v) => ! empty($v['path']));
        abort_if($i === false || $i === null, 404);

        return redirect()->away(\App\Support\MediaUrl::make('media.postVideo', ['post' => $p->id, 'index' => $i], $p->videos[$i]['path'], 180), 302, ['Cache-Control' => 'public, max-age=600']);
    }

    /** Link preview for a member's public profile page. Private profiles get a plain card. */
    public function member(string $memberId)
    {
        $p = MemberProfile::findByHandle($memberId, PublicCommunityController::publicProfiles()->with('orgUnit'));
        $url = self::SITE.(str_starts_with($memberId, '@') ? '/'.$memberId : '/people/'.rawurlencode($memberId));
        if (! $p) {
            return $this->ok(['public' => false, 'url' => $url, 'title' => 'A member of ABVP Connect',
                'description' => 'Sign in to ABVP Connect to see this profile.', 'image' => self::SITE.'/og-image.jpg', 'image_alt' => 'ABVP Connect']);
        }
        $place = ($p->orgUnit?->ancestorOfType('district') ?? $p->orgUnit)?->name;
        $posts = PublicCommunityController::publicPosts()->where('user_id', $p->user_id)->count();
        $bio = trim(preg_replace('/\s+/u', ' ', (string) $p->bio));
        $roles = \App\Models\Responsibility::where('user_id', $p->user_id)
            ->where(fn ($q) => $q->whereNull('ends_on')->orWhere('ends_on', '>=', now()->toDateString()))
            ->with('orgUnit')->get()->map(fn ($r) => trim($r->title.($r->orgUnit ? ', '.$r->orgUnit->name : '')))->values()->all();
        $recent = PublicCommunityController::publicPosts()->where('user_id', $p->user_id)->whereNotNull('body')
            ->latest('id')->limit(6)->get(['id', 'body', 'created_at'])
            ->map(fn ($x) => ['id' => $x->id, 'text' => Str::limit(trim(preg_replace('/\s+/u', ' ', (string) $x->body)), 220, '…'), 'at' => $x->created_at->toIso8601String()])->values()->all();

        $followers = \Illuminate\Support\Facades\DB::table('follows')->where('followee_id', $p->user_id)->count();
        $following = \Illuminate\Support\Facades\DB::table('follows')->where('follower_id', $p->user_id)->count();
        $handle = $p->username ? '@'.$p->username : null;

        return $this->ok([
            'public' => true,
            'kind' => 'profile',
            // Always the @username address, even when the member number link was opened.
            'url' => self::SITE.$p->profilePath(),
            'username' => $p->username,
            'verified' => $p->isVerified(),
            'followers' => $followers,
            'following' => $following,
            // Like Instagram: "Name (@username) • ABVP Connect".
            'title' => $p->full_name.($handle ? " ($handle)" : '').($place ? " · $place" : ''),
            'description' => Str::plural('follower', $followers, true).", $following following, ".Str::plural('post', $posts, true).' – see '.($handle ? "{$p->full_name} ($handle)" : $p->full_name).' on ABVP Connect'.($place ? " · $place" : '').'.'.($bio !== '' ? ' '.Str::limit($bio, 150, '…') : ''),
            'image' => $p->photo_path ? route('share.memberPhoto', ['memberId' => $p->member_id]) : self::SITE.'/og-image.jpg',
            'image_alt' => $p->full_name,
            'author' => $p->full_name,
            'member_id' => $p->member_id,
            'published_at' => ($p->updated_at ?? now())->toIso8601String(),
            // A profile with nothing on it yet (no posts, bio or role) is kept out of search results,
            // otherwise Google reports it as an empty page ("soft 404"). It joins once there is content.
            'indexable' => self::profileHasContent($posts, $bio, $roles),
            'place' => $place,
            'bio' => $bio !== '' ? $bio : null,
            'roles' => $roles,
            'posts_count' => $posts,
            'recent_posts' => $recent,
        ]);
    }

    public static function profileHasContent(int $posts, ?string $bio, array $roles): bool
    {
        return $posts > 0 || trim((string) $bio) !== '' || $roles !== [];
    }

    /** A public profile's photo, for link previews. */
    public function memberPhoto(string $memberId)
    {
        $p = MemberProfile::findByHandle($memberId, PublicCommunityController::publicProfiles());
        $disk = $p?->photo_path ? MediaStorage::read($p->photo_path) : null;
        abort_unless($disk !== null, 404);
        if (! MediaStorage::isLocal($disk)) {
            return redirect()->away($disk->temporaryUrl($p->photo_path, now()->addHours(6)), 302, ['Cache-Control' => 'public, max-age=3600']);
        }

        return response()->file($disk->path($p->photo_path), ['Cache-Control' => 'public, max-age=86400']);
    }

    /** Link preview and search details for a published event page (/events/<id>). */
    public function event(int $id)
    {
        $e = \App\Models\Event::where('status', 'published')->find($id);
        $url = self::SITE.'/events/'.$id;
        if (! $e) {
            return $this->ok(['public' => false, 'url' => $url, 'title' => 'ABVP Connect event', 'description' => 'Events of Akhil Bharatiya Vidyarthi Parishad on ABVP Connect.',
                'image' => self::SITE.'/og-image.jpg', 'image_alt' => 'ABVP Connect']);
        }
        $ist = fn ($d) => $d->copy()->setTimezone('Asia/Kolkata');
        $when = $ist($e->starts_at)->format('j M Y').($ist($e->ends_at)->isSameDay($ist($e->starts_at)) ? '' : ' – '.$ist($e->ends_at)->format('j M Y'));
        $about = trim(preg_replace('/\s+/u', ' ', (string) $e->description));

        return $this->ok([
            'public' => true,
            'kind' => 'event',
            'url' => $url,
            'title' => Str::limit($e->title, 70, '…'),
            'description' => Str::limit(($about !== '' ? $about.' ' : '')."$when · {$e->venue}", 200, '…'),
            'image' => $e->cover_path ? route('share.eventCover', ['id' => $e->id]) : self::SITE.'/og-image.jpg',
            'image_alt' => $e->title,
            'author' => 'Akhil Bharatiya Vidyarthi Parishad',
            'published_at' => ($e->published_at ?? $e->updated_at ?? now())->toIso8601String(),
            'event' => [
                'name' => $e->title,
                'start' => $ist($e->starts_at)->toIso8601String(),
                'end' => $ist($e->ends_at)->toIso8601String(),
                'venue' => $e->venue,
                'lat' => $e->venue_lat, 'lng' => $e->venue_lng,
                'status' => $e->ends_at->isPast() ? 'past' : 'scheduled',
            ],
        ]);
    }

    /** A published event's cover, for link previews. */
    public function eventCover(int $id)
    {
        $e = \App\Models\Event::where('status', 'published')->find($id);
        $disk = $e?->cover_path ? MediaStorage::read($e->cover_path) : null;
        abort_unless($disk !== null, 404);
        if (! MediaStorage::isLocal($disk)) {
            return redirect()->away($disk->temporaryUrl($e->cover_path, now()->addHours(6)), 302, ['Cache-Control' => 'public, max-age=3600']);
        }

        return response()->file($disk->path($e->cover_path), ['Cache-Control' => 'public, max-age=86400']);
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
