<?php

namespace App\Http\Controllers\Api\V1\Admin;

use App\Http\Controllers\Api\V1\FeedController;
use App\Http\Controllers\Controller;
use App\Models\AppNotification;
use App\Models\MemberProfile;
use App\Models\Post;
use App\Models\PostComment;
use App\Services\AccessControl;
use App\Support\ApiException;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\URL;

/** Community posts inside the admin's area: all of them, the reported ones, and the hidden ones. */
class ModerationController extends Controller
{
    public function __construct(private AccessControl $access) {}

    public function index(Request $request)
    {
        $request->validate(['status' => ['nullable', 'in:approved,all,reported,hidden,pending,rejected,boosted'], 'q' => ['nullable', 'string', 'max:60'], 'before' => ['nullable', 'integer'], 'page' => ['nullable', 'integer', 'min:1']]);
        $this->authorizeIn('feed.moderate');
        $status = $request->input('status', 'approved');
        $rej = Post::canReject();

        $query = Post::query()
            ->when(! $this->national($request), fn ($q) => $q->whereIn('user_id', $this->access->scopeQuery(MemberProfile::query(), $request->user(), 'feed.moderate')->select('user_id')))
            ->when($status === 'approved', fn ($q) => $q->whereNull('hidden_at'))
            ->when($status === 'hidden', fn ($q) => (Post::canHoldForApproval() ? $q->whereNotNull('hidden_at')->whereNull('pending_at') : $q->whereNotNull('hidden_at'))->when($rej, fn ($w) => $w->whereNull('rejected_at')))
            ->when($status === 'rejected', fn ($q) => $rej ? $q->whereNotNull('rejected_at')->whereNotNull('hidden_at') : $q->whereRaw('1 = 0'))
            ->when($status === 'pending', fn ($q) => Post::canHoldForApproval() ? $q->whereNotNull('pending_at')->whereNotNull('hidden_at') : $q->whereRaw('1 = 0'))
            ->when($status === 'reported', fn ($q) => $q->reportsToReview()->orderByDesc('reports_count'))
            ->when($status === 'boosted', fn ($q) => Post::hasBoost() ? $q->whereNotNull('boosted_at')->orderByRaw('boosted_until > ? desc', [now()])->orderByDesc('boosted_at') : $q->whereRaw('1 = 0'))
            ->when($request->input('q'), fn ($q, $t) => $q->where('body', 'like', "%$t%"))
            ->when($request->integer('before'), fn ($q, $b) => $q->where('id', '<', $b));
        // 50 a page; the admin page loads older ones with "Load more" and shows the full count.
        $perPage = 50;
        $page = max(1, $request->integer('page', 1));
        $total = (clone $query)->toBase()->getCountForPagination();
        $posts = $query->with(['author.profile.orgUnit', 'original.author.profile'])->latest('id')
            ->offset(($page - 1) * $perPage)->limit($perPage)->get();

        $reports = DB::table('post_reports')->whereIn('post_id', $posts->pluck('id'))->orderByDesc('created_at')->get()->groupBy('post_id');
        // Who reported: name, member number and @username, so the admin can judge the report.
        $reporters = \App\Models\User::with('profile')->whereIn('id', $reports->flatten()->pluck('user_id')->unique())->get()->keyBy('id');

        return $this->ok($posts->map(fn (Post $p) => [
            'id' => $p->id,
            'body' => $p->body,
            'photo_urls' => collect($p->photos ?? [])->keys()->map(fn ($i) => \App\Support\MediaUrl::make('media.post', ['post' => $p->id, 'index' => $i], ($p->photos[$i] ?? null), 60))->values(),
            'videos' => $p->videoList(),
            'share_url' => 'https://abvpconnect.org/community/post/'.$p->id,
            'author' => ['user_id' => $p->user_id, 'name' => $p->author->profile?->full_name ?: $p->author->name, 'member_id' => $p->author->profile?->member_id, 'place' => $p->author->profile?->orgUnit?->name ?? $p->author->prant, 'verified' => (bool) $p->author->profile?->isVerified(), 'mobile' => \App\Support\Mobile::mask($p->author->mobile)],
            'is_repost' => $p->repost_of_id !== null && ! $p->body,
            'reposts' => $p->reposts_count,
            // What was reposted and by whom, so admins can see it without opening the post.
            'repost_of' => $p->repost_of_id ? ($p->original ? [
                'id' => $p->original->id,
                'body' => $p->original->body,
                'at' => $p->original->created_at?->toIso8601String(),
                'hidden' => $p->original->hidden_at !== null,
                'photo_urls' => collect($p->original->photos ?? [])->keys()->map(fn ($i) => \App\Support\MediaUrl::make('media.post', ['post' => $p->original->id, 'index' => $i], ($p->original->photos[$i] ?? null), 60))->values(),
                'videos' => $p->original->videoList(),
                'share_url' => 'https://abvpconnect.org/community/post/'.$p->original->id,
                'author' => ['user_id' => $p->original->user_id, 'name' => $p->original->author?->profile?->full_name ?: ($p->original->author?->name ?? 'Deleted account'), 'member_id' => $p->original->author?->profile?->member_id, 'username' => $p->original->author?->profile?->username],
            ] : ['id' => $p->repost_of_id, 'deleted' => true]) : null,
            'audience' => $p->audience,
            'likes' => $p->likes_count, 'comments' => $p->comments_count,
            // Views are counted when a video is watched in Reels (one per person).
            'views' => (int) ($p->views_count ?? 0),
            'has_video' => ! empty($p->videos),
            'reports_count' => $p->reports_count,
            'reasons' => collect($reports[$p->id] ?? [])->groupBy('reason')->map(fn ($g, $r) => ['reason' => FeedController::REPORT_REASONS[$r] ?? $r, 'count' => $g->count()])->values(),
            'notes' => collect($reports[$p->id] ?? [])->pluck('note')->filter()->values(),
            // One person reporting two comments on a post is stored as one report with "a | b".
            'reports' => collect($reports[$p->id] ?? [])->flatMap(fn ($r) => collect(explode(' | ', (string) $r->note))->map(fn ($n) => (object) ['user_id' => $r->user_id, 'reason' => $r->reason, 'created_at' => $r->created_at, 'note' => $n]))->map(function ($r) use ($reporters, $p) {
                $u = $reporters[$r->user_id] ?? null;
                $note = trim($r->note);
                // Comments are reported on their post, quoted as "Comment #12 by Name: text – note".
                $comment = null;
                if (preg_match('/^Comment #(\d+) by (.*?): (.*?)(?: – (.*))?$/su', $note, $m)) {
                    $comment = ['id' => (int) $m[1], 'author' => $m[2], 'text' => $m[3]];
                    $note = $m[4] ?? '';
                }

                return [
                    'reason' => FeedController::REPORT_REASONS[$r->reason] ?? $r->reason,
                    'note' => $note !== '' ? $note : null,
                    'comment' => $comment,
                    'at' => $r->created_at ? \Illuminate\Support\Carbon::parse($r->created_at)->toIso8601String() : null,
                    'new' => $p->reviewed_at === null || ($r->created_at && \Illuminate\Support\Carbon::parse($r->created_at)->gt($p->reviewed_at)),
                    'by' => $u ? ['user_id' => $u->id, 'name' => $u->profile?->full_name ?: $u->name, 'member_id' => $u->profile?->member_id, 'username' => $u->profile?->username] : ['user_id' => null, 'name' => 'Deleted account', 'member_id' => null, 'username' => null],
                ];
            })->values(),
            'reviewed_at' => $p->reviewed_at?->toIso8601String(),
            'hidden' => $p->hidden_at !== null,
            'pending' => $p->pending_at !== null && $p->hidden_at !== null,
            'hidden_reason' => $p->hidden_reason,
            'status' => $p->status(),
            'at' => $p->created_at->toIso8601String(),
            'edited_at' => $p->edited_at?->toIso8601String(),
            // Boost: until when, and how many times it was shown at the top of the feed.
            'boost' => Post::hasBoost() && $p->boosted_at ? [
                'active' => $p->isBoosted(),
                'from' => $p->boosted_at->toIso8601String(),
                'until' => $p->boosted_until?->toIso8601String(),
                'views' => (int) $p->boost_views,
            ] : null,
        ]), 200, ['page' => $page, 'per_page' => $perPage, 'total' => $total, 'has_more' => $page * $perPage < $total]);
    }

    /** Boost a live post: it shows at the top of everyone's "For you" feed for some days. */
    public function boost(Request $request, Post $post)
    {
        $this->authorizeIn('feed.moderate');
        $this->nationalOnly($request);
        $data = $request->validate(['days' => ['required', 'integer', 'min:1', 'max:30']]);
        if (! Post::hasBoost()) {
            throw new ApiException('MIGRATE', 'Run the database update (php artisan migrate) to use boosting.', 409);
        }
        if ($post->hidden_at !== null) {
            throw new ApiException('NOT_LIVE', 'Only live posts can be boosted. Approve or restore it first.', 422);
        }
        if ($post->audience !== 'members') {
            throw new ApiException('NOT_PUBLIC', 'Only posts shared with everyone can be boosted.', 422);
        }
        $fresh = ! $post->isBoosted();
        $post->forceFill([
            'boosted_at' => $fresh ? now() : $post->boosted_at,
            'boosted_until' => now()->addDays($data['days']),
            'boosted_by' => $request->user()->id,
            'boost_views' => $fresh ? 0 : $post->boost_views,
        ])->save();

        return $this->ok(['until' => $post->boosted_until->toIso8601String()]);
    }

    /** Stop a boost now. */
    public function unboost(Request $request, Post $post)
    {
        $this->authorizeIn('feed.moderate');
        $this->nationalOnly($request);
        if (Post::hasBoost() && $post->isBoosted()) {
            $post->forceFill(['boosted_until' => now()])->save();
        }

        return $this->ok(['active' => false]);
    }

    public function act(Request $request, Post $post)
    {
        $data = $request->validate(['action' => ['required', 'in:hide,restore,dismiss,approve'], 'reason' => ['nullable', 'required_if:action,hide', 'string', 'max:200']]);
        $unit = $post->author->profile?->orgUnit;
        if (! $this->national($request) && ! $this->access->canIn($request->user(), 'feed.moderate', $unit)) {
            throw new ApiException('FORBIDDEN_SCOPE', "This member is outside your area.", 403);
        }

        $wasPending = Post::canHoldForApproval() && $post->pending_at !== null;
        // Never shown to anyone yet: waiting for approval, or marked "Not approved" earlier.
        $neverLive = $wasPending || (Post::canReject() && $post->rejected_at !== null);
        match ($data['action']) {
            'hide' => $post->forceFill(['hidden_at' => now(), 'hidden_by' => $request->user()->id, 'hidden_reason' => $data['reason'], 'reviewed_at' => now()] + ($wasPending ? ['pending_at' => null] : []) + ($wasPending && Post::canReject() ? ['rejected_at' => now()] : []))->save(),
            'restore', 'approve' => $post->forceFill(['hidden_at' => null, 'hidden_by' => null, 'hidden_reason' => null, 'reviewed_at' => now()] + ($wasPending ? ['pending_at' => null] : []) + (Post::canReject() ? ['rejected_at' => null] : []))->save(),
            'dismiss' => $post->forceFill(['reviewed_at' => now()])->save(),
        };
        // A post that was never live (waiting, or not approved before) goes live now: top of the feed, with the approval time.
        if ($neverLive && in_array($data['action'], ['approve', 'restore'], true) && Post::hasPublishedAt()) {
            $post->markPublished();
        }
        if ($data['action'] === 'hide') {
            AppNotification::sendMany([$post->user_id], 'post_hidden', $wasPending ? 'Your post was not approved' : 'One of your posts was hidden', $data['reason'], ['post_id' => $post->id]);
        }
        if (in_array($data['action'], ['approve', 'restore'], true)) {
            \App\Support\PostPeople::notifyPending($post->fresh());
        }
        if ($wasPending && in_array($data['action'], ['approve', 'restore'], true)) {
            AppNotification::sendMany([$post->user_id], 'post_approved', 'Your post is live', \Illuminate\Support\Str::limit((string) $post->body, 80), ['post_id' => $post->id]);
        }

        if ($post->hidden_at === null && $post->audience === 'members') {
            \App\Services\SearchIndex::submitLater([\App\Http\Controllers\Api\V1\ShareController::SITE.'/community/post/'.$post->id]);
        }

        return $this->ok(['hidden' => $post->hidden_at !== null]);
    }

    /** The replies on a post, newest last, with who wrote them – for admins checking a post. */
    public function comments(Request $request, Post $post)
    {
        $this->checkScope($request, $post);
        $rows = PostComment::with('author.profile')->where('post_id', $post->id)->oldest('id')->limit(300)->get();

        return $this->ok($rows->map(fn (PostComment $c) => [
            'id' => $c->id,
            'body' => $c->body,
            'at' => $c->created_at?->toIso8601String(),
            'author' => $this->person($c->author),
        ])->values());
    }

    /** Who liked a post, latest first. */
    public function likes(Request $request, Post $post)
    {
        $this->checkScope($request, $post);
        $rows = DB::table('post_likes')->where('post_id', $post->id)->orderByDesc('created_at')->limit(300)->get();
        $users = \App\Models\User::with('profile')->whereIn('id', $rows->pluck('user_id'))->get()->keyBy('id');

        return $this->ok($rows->map(fn ($r) => ['at' => $r->created_at ? \Illuminate\Support\Carbon::parse($r->created_at)->toIso8601String() : null] + $this->person($users[$r->user_id] ?? null))->values());
    }

    /** Remove one reply. The writer is told why. */
    public function destroyComment(Request $request, PostComment $comment)
    {
        $data = $request->validate(['reason' => ['required', 'string', 'min:3', 'max:200']]);
        $this->checkScope($request, $comment->post);
        DB::transaction(function () use ($comment) {
            Post::whereKey($comment->post_id)->where('comments_count', '>', 0)->decrement('comments_count');
            $comment->delete();
        });
        if ($comment->user_id !== $request->user()->id) {
            AppNotification::sendMany([$comment->user_id], 'post_hidden', 'One of your replies was removed', $data['reason'], ['post_id' => $comment->post_id]);
        }

        return $this->ok(['deleted' => true]);
    }

    private function checkScope(Request $request, Post $post): void
    {
        $this->authorizeIn('feed.moderate');
        $unit = $post->author?->profile?->orgUnit;
        if (! $this->national($request) && ! $this->access->canIn($request->user(), 'feed.moderate', $unit)) {
            throw new ApiException('FORBIDDEN_SCOPE', 'This member is outside your area.', 403);
        }
    }

    private function person(?\App\Models\User $u): array
    {
        return $u
            ? ['user_id' => $u->id, 'name' => $u->profile?->full_name ?: ($u->name ?: 'Member'), 'username' => $u->profile?->username, 'member_id' => $u->profile?->member_id]
            : ['user_id' => null, 'name' => 'Deleted account', 'username' => null, 'member_id' => null];
    }

    /**
     * Delete a post for good: its text, photos, videos, likes, comments and reports. Reposts of it
     * go too. The author is told why. Hiding is the gentler choice when it may come back.
     */
    public function destroy(Request $request, Post $post)
    {
        $data = $request->validate(['reason' => ['required', 'string', 'min:3', 'max:200']]);
        $unit = $post->author?->profile?->orgUnit;
        if (! $this->national($request) && ! $this->access->canIn($request->user(), 'feed.moderate', $unit)) {
            throw new ApiException('FORBIDDEN_SCOPE', 'This member is outside your area.', 403);
        }

        DB::transaction(function () use ($post) {
            if ($post->repost_of_id) {
                Post::whereKey($post->repost_of_id)->where('reposts_count', '>', 0)->decrement('reposts_count');
            }
            // Plain reposts of this post have nothing left to show.
            Post::where('repost_of_id', $post->id)->whereNull('body')->get()->each->delete();
            Post::where('repost_of_id', $post->id)->update(['repost_of_id' => null]);
            $post->delete(); // photos and videos are removed by the model
        });

        \Illuminate\Support\Facades\Log::info('Admin deleted community post', ['post_id' => $post->id, 'author_id' => $post->user_id, 'by' => $request->user()->id, 'reason' => $data['reason']]);
        if ($post->user_id !== $request->user()->id) {
            AppNotification::sendMany([$post->user_id], 'post_hidden', 'One of your posts was removed', $data['reason'], []);
        }

        return $this->ok(['deleted' => true]);
    }

    /** Community settings: whether new posts wait for approval, and how many are waiting. */
    public function settings(Request $request)
    {
        $this->authorizeIn('feed.moderate');

        $ready = Post::canHoldForApproval();

        return $this->ok([
            'approval_required' => Post::approvalRequired(),
            'pending' => $ready ? Post::whereNotNull('pending_at')->whereNotNull('hidden_at')->count() : 0,
            'reported' => Post::query()->when(! $this->national($request), fn ($q) => $q->whereIn('user_id', $this->access->scopeQuery(MemberProfile::query(), $request->user(), 'feed.moderate')->select('user_id')))->reportsToReview()->count(),
            // False until `php artisan migrate --force` has added posts.pending_at on the server.
            'ready' => $ready,
        ]);
    }

    public function saveSettings(Request $request)
    {
        $this->authorizeIn('feed.moderate');
        $data = $request->validate(['approval_required' => ['required', 'boolean']]);
        if ($data['approval_required'] && ! Post::canHoldForApproval()) {
            throw new ApiException('SETUP_NEEDED', 'The server needs its database update first. On the server run: cd api && php artisan migrate --force && php artisan optimize', 503);
        }
        \App\Models\Setting::putMany(['community.approval_required' => $data['approval_required'] ? '1' : '0'], $request->user()->id);

        return $this->settings($request);
    }

    /** National and super admins look after posts from everyone, including people with no district yet. */
    /** A boost shows to every member in the country, so only national admins can start or stop one. */
    private function nationalOnly(Request $request): void
    {
        if (! $this->national($request)) {
            throw new ApiException('NATIONAL_ONLY', 'Only national admins can boost posts, as a boost shows to every member.', 403);
        }
    }

    private function national(Request $request): bool
    {
        return $this->access->grants($request->user(), 'feed.moderate')
            ->contains(fn ($r) => $r->orgUnit && ($r->orgUnit->type === 'national' || $r->orgUnit->parent_id === null));
    }
}
