<?php

namespace App\Http\Controllers\Api\V1\Admin;

use App\Http\Controllers\Controller;
use App\Models\MemberProfile;
use App\Models\OrgUnit;
use App\Models\Post;
use App\Services\AccessControl;
use App\Support\ApiException;
use Illuminate\Http\Request;
use Illuminate\Support\Carbon;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;

/**
 * Community content in an area: posts, photos and videos per day, totals, engagement and the top
 * posts (most liked, viewed, commented, reposted and reported). Grouping is done in PHP so the
 * same code runs on MySQL and SQLite.
 */
class ContentInsightsController extends Controller
{
    public function __invoke(Request $request, AccessControl $access)
    {
        $request->validate([
            'days' => ['nullable', 'integer', 'in:0,1,7,30,90,365'],
            'unit_id' => ['nullable', 'integer', 'exists:org_units,id'],
        ]);
        $user = $request->user();
        $this->authorizeIn('analytics.view');
        $scope = $request->filled('unit_id') ? OrgUnit::find($request->integer('unit_id')) : $access->primaryScope($user);
        if (! $scope || ! $access->canIn($user, 'analytics.view', $scope)) {
            throw new ApiException('FORBIDDEN_SCOPE', 'That area is outside your scope.', 403);
        }

        $days = $request->integer('days', 30);
        $from = $days ? now()->subDays($days - 1)->startOfDay() : null;
        // Bharat (the whole country) counts every post, like admin → Community does; an area counts its members' posts.
        $national = $scope->type === 'national' || $scope->parent_id === null;
        $userIds = $national ? null : MemberProfile::whereIn('org_unit_id', OrgUnit::within($scope)->select('id'))->pluck('user_id');

        $all = Post::when($userIds !== null, fn ($q) => $q->whereIn('user_id', $userIds))->get(['id', 'user_id', 'body', 'photos', 'videos', 'repost_of_id', 'hidden_at', 'created_at']);
        $posts = $from ? $all->filter(fn ($p) => $p->created_at && $p->created_at->gte($from)) : $all;
        $ids = $posts->pluck('id');

        $count = fn (string $table, $col = 'post_id') => DB::table($table)->whereIn($col, $ids)
            ->select($col, DB::raw('count(*) as n'))->groupBy($col)->pluck('n', $col);
        $likes = $count('post_likes');
        $views = $count('post_views');
        $comments = $count('post_comments');
        $reports = $count('post_reports');
        $reposts = DB::table('posts')->whereIn('repost_of_id', $ids)->select('repost_of_id', DB::raw('count(*) as n'))
            ->groupBy('repost_of_id')->pluck('n', 'repost_of_id');

        $photoCount = fn ($p) => count($p->photos ?? []);
        $videoFiles = fn ($p) => collect($p->videos ?? [])->filter(fn ($v) => ! empty($v['path']))->count();
        $videoLinks = fn ($p) => collect($p->videos ?? [])->filter(fn ($v) => empty($v['path']) && ! empty($v['url']))->count();
        $original = $posts->filter(fn ($p) => ! $p->repost_of_id);

        // Day buckets (week buckets for a year or all time).
        $start = $from ?? ($all->min('created_at') ?? now())->copy()->startOfDay();
        $byWeek = ! $days || $days > 90;
        $key = fn (Carbon $d) => $byWeek ? $d->copy()->startOfWeek()->toDateString() : $d->toDateString();
        $series = [];
        for ($d = $start->copy(); $d->lte(now()); $d->addDays($byWeek ? 7 : 1)) {
            $series[$key($d)] = ['date' => $key($d), 'posts' => 0, 'photos' => 0, 'videos' => 0, 'text' => 0, 'likes' => 0, 'comments' => 0, 'views' => 0];
        }
        foreach ($original as $p) {
            $k = $key($p->created_at);
            if (! isset($series[$k])) {
                continue;
            }
            $ph = $photoCount($p);
            $vi = $videoFiles($p) + $videoLinks($p);
            $series[$k]['posts']++;
            $series[$k]['photos'] += $ph;
            $series[$k]['videos'] += $vi;
            $series[$k]['text'] += ($ph + $vi) ? 0 : 1;
        }
        foreach (['post_likes' => 'likes', 'post_comments' => 'comments', 'post_views' => 'views'] as $table => $field) {
            $q = DB::table($table)->whereIn('post_id', $all->pluck('id'));
            if ($from) {
                $q->where('created_at', '>=', $from);
            }
            foreach ($q->pluck('created_at') as $at) {
                if ($at && isset($series[$k = $key(Carbon::parse($at))])) {
                    $series[$k][$field]++;
                }
            }
        }

        // The top posts for each measure.
        $authors = MemberProfile::whereIn('user_id', $posts->pluck('user_id')->unique())->get(['user_id', 'full_name', 'username'])->keyBy('user_id');
        $card = function ($p, int $n) use ($authors, $likes, $views, $comments, $reports, $reposts) {
            $thumbs = $p->thumbUrls(60);
            $vid = collect($p->videoList())->first();

            return [
                'id' => $p->id,
                'count' => $n,
                'author' => $authors[$p->user_id]->full_name ?? 'Member',
                'username' => $authors[$p->user_id]->username ?? null,
                'text' => Str::limit(trim((string) $p->body), 120),
                'thumb' => $thumbs[0] ?? ($vid['thumb_url'] ?? null),
                'kind' => count($p->photos ?? []) ? 'photo' : ($vid ? 'video' : 'text'),
                'hidden' => (bool) $p->hidden_at,
                'likes' => (int) ($likes[$p->id] ?? 0),
                'views' => (int) ($views[$p->id] ?? 0),
                'comments' => (int) ($comments[$p->id] ?? 0),
                'reposts' => (int) ($reposts[$p->id] ?? 0),
                'reports' => (int) ($reports[$p->id] ?? 0),
                'at' => $p->created_at?->toIso8601String(),
                'url' => 'https://abvpconnect.org/community/post/'.$p->id,
            ];
        };
        $byId = $posts->keyBy('id');
        $top = fn ($counts, int $n = 5) => collect($counts)->sortDesc()->take($n)
            ->map(fn ($c, $id) => isset($byId[$id]) ? $card($byId[$id], (int) $c) : null)->filter()->values();

        // Who posts the most, and the hashtags used most.
        $creators = $original->groupBy('user_id')->map(fn ($g, $uid) => [
            'name' => $authors[$uid]->full_name ?? 'Member',
            'username' => $authors[$uid]->username ?? null,
            'posts' => $g->count(),
            'photos' => $g->sum($photoCount),
            'videos' => $g->sum(fn ($p) => $videoFiles($p) + $videoLinks($p)),
            'likes' => $g->sum(fn ($p) => (int) ($likes[$p->id] ?? 0)),
        ])->sortByDesc('posts')->take(10)->values();
        $tags = [];
        foreach ($original as $p) {
            preg_match_all('/#([\p{L}\p{N}_]{2,40})/u', (string) $p->body, $m);
            foreach (array_unique(array_map('mb_strtolower', $m[1])) as $t) {
                $tags[$t] = ($tags[$t] ?? 0) + 1;
            }
        }
        arsort($tags);

        $busiest = collect($series)->sortByDesc('posts')->first();
        $today = $all->filter(fn ($p) => ! $p->repost_of_id && $p->created_at && $p->created_at->isToday());

        return $this->ok([
            'scope' => ['id' => $scope->id, 'name' => $scope->name, 'label' => $scope->label() ?: $scope->name],
            'days' => $days,
            'by_week' => $byWeek,
            'totals' => [
                'posts' => $original->count(),
                'reposts' => $posts->count() - $original->count(),
                'photos' => $original->sum($photoCount),
                'videos' => $original->sum($videoFiles),
                'youtube' => $original->sum($videoLinks),
                'text_only' => $original->filter(fn ($p) => ! $photoCount($p) && ! ($videoFiles($p) + $videoLinks($p)))->count(),
                'likes' => (int) $likes->sum(),
                'views' => (int) $views->sum(),
                'comments' => (int) $comments->sum(),
                'reports' => (int) $reports->sum(),
                'reported_posts' => $reports->count(),
                'hidden' => $posts->whereNotNull('hidden_at')->count(),
                'live' => $posts->whereNull('hidden_at')->count(),
                'posters' => $original->pluck('user_id')->unique()->count(),
            ],
            'all_time' => [
                // Same rule as "Approved" in admin → Community: everything live now, reposts included.
                'live' => $all->whereNull('hidden_at')->count(),
                'posts' => $all->whereNull('repost_of_id')->count(),
                'photos' => $all->whereNull('repost_of_id')->sum($photoCount),
                'videos' => $all->whereNull('repost_of_id')->sum(fn ($p) => $videoFiles($p) + $videoLinks($p)),
            ],
            'today' => [
                'posts' => $today->count(),
                'photos' => $today->sum($photoCount),
                'videos' => $today->sum(fn ($p) => $videoFiles($p) + $videoLinks($p)),
            ],
            'busiest' => $busiest && $busiest['posts'] ? $busiest : null,
            'series' => array_values($series),
            'top' => [
                'liked' => $top($likes),
                'viewed' => $top($views),
                'commented' => $top($comments),
                'reposted' => $top($reposts),
                'reported' => $top($reports),
            ],
            'creators' => $creators,
            'hashtags' => collect(array_slice($tags, 0, 12, true))->map(fn ($n, $t) => ['tag' => '#'.$t, 'posts' => $n])->values(),
        ]);
    }
}
