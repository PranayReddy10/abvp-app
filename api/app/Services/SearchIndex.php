<?php

namespace App\Services;

use App\Http\Controllers\Api\V1\PublicCommunityController;
use App\Http\Controllers\Api\V1\ShareController;
use App\Models\Event;
use App\Models\Setting;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Str;
use Throwable;

/**
 * Everything search engines should know about: the site's public pages, upcoming events, every
 * public profile and every public post. Also tells search engines about new pages straight away
 * through IndexNow (Bing, Yandex, Seznam, Naver…). Google reads the sitemap on its own schedule.
 */
class SearchIndex
{
    public const STATIC_PAGES = ['/', '/events', '/community', '/conference/team', '/privacy', '/terms', '/delete-account', '/child-safety'];

    /** The IndexNow key; made once and served at https://abvpconnect.org/<key>.txt */
    public static function key(): string
    {
        $key = Setting::value('seo.indexnow_key');
        if (! $key) {
            $key = Str::lower(Str::random(32));
            Setting::putMany(['seo.indexnow_key' => $key]);
        }

        return $key;
    }

    /** @return array{pages: list<array>, events: list<array>, members: list<array>, posts: list<array>} */
    public static function entries(): array
    {
        $posts = PublicCommunityController::publicPosts()->where(fn ($q) => $q->whereNull('repost_of_id')->orWhereNotNull('body'))
            ->latest('id')->limit(20000)->get(['id', 'user_id', 'photos', 'updated_at', 'created_at']);
        $lastPost = $posts->groupBy('user_id')->map(fn ($g) => $g->max('created_at'));
        // Only profiles with something on them: a public post, a bio or a current responsibility.
        // Empty profiles would be reported by Google as "soft 404"; they join once they have content.
        $withRole = \App\Models\Responsibility::where(fn ($q) => $q->whereNull('ends_on')->orWhere('ends_on', '>=', now()->toDateString()))->select('user_id');
        $people = PublicCommunityController::publicProfiles()
            ->where(fn ($q) => $q->whereIn('user_id', PublicCommunityController::publicPosts()->select('user_id'))
                ->orWhere(fn ($b) => $b->whereNotNull('bio')->where('bio', '!=', ''))
                ->orWhereIn('user_id', $withRole))
            ->latest('updated_at')->limit(20000)
            ->get(['id', 'user_id', 'member_id', 'full_name', 'photo_path', 'updated_at']);
        $events = Event::where('status', 'published')->where('ends_at', '>=', now()->subDays(60))
            ->orderBy('starts_at')->limit(500)->get(['id', 'title', 'updated_at', 'starts_at']);

        return [
            'pages' => array_map(fn ($p) => ['loc' => ShareController::SITE.$p], self::STATIC_PAGES),
            'events' => $events->map(fn ($e) => ['id' => $e->id, 'loc' => ShareController::SITE.'/events/'.$e->id, 'updated_at' => $e->updated_at?->toIso8601String()])->values()->all(),
            'members' => $people->map(fn ($m) => [
                'member_id' => $m->member_id,
                'loc' => ShareController::SITE.'/people/'.rawurlencode($m->member_id),
                // Fresh when the profile changes or they post.
                'updated_at' => collect([$m->updated_at, $lastPost[$m->user_id] ?? null])->filter()->max()?->toIso8601String(),
                'image' => $m->photo_path ? route('share.memberPhoto', ['memberId' => $m->member_id]) : null,
                'title' => $m->full_name,
            ])->values()->all(),
            'posts' => $posts->map(fn ($p) => [
                'id' => $p->id,
                'loc' => ShareController::SITE.'/community/post/'.$p->id,
                'updated_at' => ($p->updated_at ?? $p->created_at)->toIso8601String(),
                'image' => ! empty($p->photos) ? route('share.postImage', ['id' => $p->id]) : null,
            ])->values()->all(),
        ];
    }

    /** Every URL, in the order search engines should care about. */
    public static function urls(): array
    {
        $e = self::entries();

        return array_values(array_unique(array_merge(
            array_column($e['pages'], 'loc'), array_column($e['events'], 'loc'), array_column($e['members'], 'loc'), array_column($e['posts'], 'loc'),
        )));
    }

    /**
     * Tell IndexNow search engines about these URLs (10 000 per call). Returns null when it
     * worked, or a short reason. Never throws: indexing must not break posting.
     */
    public static function submit(array $urls): ?string
    {
        $urls = array_values(array_unique(array_filter($urls)));
        if (! $urls || app()->runningUnitTests() && ! config('abvp.indexnow_in_tests', false)) {
            return null;
        }
        try {
            $key = self::key();
            foreach (array_chunk($urls, 10000) as $chunk) {
                $r = Http::timeout(8)->acceptJson()->post('https://api.indexnow.org/indexnow', [
                    'host' => parse_url(ShareController::SITE, PHP_URL_HOST),
                    'key' => $key,
                    'keyLocation' => ShareController::SITE."/$key.txt",
                    'urlList' => $chunk,
                ]);
                if (! in_array($r->status(), [200, 202], true)) {
                    return match ($r->status()) {
                        403 => 'IndexNow could not read the key file yet. Update the website (git pull) so '.ShareController::SITE."/$key.txt works, then try again.",
                        422 => 'IndexNow refused some links (they must all be on abvpconnect.org).',
                        429 => 'Too many submissions – try again in a few hours.',
                        default => 'IndexNow answered with status '.$r->status().'.',
                    };
                }
            }
            Setting::putMany(['seo.indexnow_last' => now()->toIso8601String(), 'seo.indexnow_count' => (string) count($urls)]);

            return null;
        } catch (Throwable $e) {
            return 'Could not reach IndexNow: '.Str::limit($e->getMessage(), 120);
        }
    }

    /** After the response is sent, so the person posting never waits for it. */
    public static function submitLater(array $urls): void
    {
        if (app()->runningUnitTests()) {
            return;
        }
        app()->terminating(fn () => self::submit($urls));
    }
}
