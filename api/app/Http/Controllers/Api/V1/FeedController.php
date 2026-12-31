<?php

namespace App\Http\Controllers\Api\V1;

use App\Http\Controllers\Controller;
use App\Models\AppNotification;
use App\Models\MemberProfile;
use App\Models\Post;
use App\Models\PostComment;
use App\Models\User;
use App\Services\AccessControl;
use App\Support\ApiException;
use Illuminate\Database\UniqueConstraintViolationException;
use Illuminate\Http\Request;
use Illuminate\Support\Collection;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\URL;
use Illuminate\Support\Str;

/** Community feed for everyone who signs in (members and conference guests): posts, photos, likes, comments, reposts, follows. */
class FeedController extends Controller
{
    public const REPORT_REASONS = ['abuse' => 'Abusive or hateful', 'false_info' => 'False information', 'spam' => 'Spam', 'private_info' => "Shares someone's private details", 'other' => 'Something else'];

    public function feed(Request $request)
    {
        $data = $request->validate([
            'tab' => ['nullable', 'in:for_you,following,prant,vibhag'],
            'tag' => ['nullable', 'string', 'max:40'],
            'before' => ['nullable', 'integer'],
            // Reels: only posts with an uploaded video file (not YouTube or plain links).
            'videos' => ['nullable', 'boolean'],
        ]);
        $viewer = $this->member($request);

        $q = Post::visibleTo($viewer)->newestFirst($data['before'] ?? null);
        if ($request->boolean('videos')) {
            $q->where('videos', 'like', '%"path"%');
        }
        if (($data['tab'] ?? 'for_you') === 'following') {
            $q->whereIn('user_id', DB::table('follows')->where('follower_id', $viewer->id)->select('followee_id'));
        }
        if (in_array($data['tab'] ?? null, ['prant', 'vibhag'], true)) {
            // Posts by members anywhere in my prant (state) or vibhag, however deep their unit.
            $level = $data['tab'] === 'prant' ? 'state' : 'vibhag';
            $unit = $viewer->profile?->orgUnit;
            $prant = $unit?->type === $level ? $unit : $unit?->ancestorOfType($level);
            if ($prant) {
                $q->whereIn('user_id', DB::table('member_profiles')
                    ->join('org_units', 'org_units.id', '=', 'member_profiles.org_unit_id')
                    ->where('org_units.path', 'like', $prant->path.'%')
                    ->select('member_profiles.user_id'));
            } else {
                $q->whereRaw('1 = 0');
            }
        }
        if (! empty($data['tag'])) {
            $q->whereIn('id', DB::table('post_tags')->where('tag', mb_strtolower(ltrim($data['tag'], '#')))->select('post_id'));
        }

        $posts = $q->limit(20)->get();
        $next = $posts->count() === 20 ? $posts->last()->cursor() : null;

        // Boosted by an admin: at the top of the first page of "For you" (up to 3), marked "Boosted".
        if (Post::hasBoost() && ($data['tab'] ?? 'for_you') === 'for_you' && empty($data['tag']) && empty($data['before']) && ! $request->boolean('videos')) {
            $boosted = Post::visibleTo($viewer)->where('boosted_until', '>', now())
                ->orderByDesc('boosted_at')->limit(3)->get();
            if ($boosted->isNotEmpty()) {
                Post::whereIn('id', $boosted->pluck('id'))->increment('boost_views');
                $posts = $boosted->concat($posts->reject(fn ($p) => $boosted->contains('id', $p->id)))->values();
                $posts = new \Illuminate\Database\Eloquent\Collection($posts->all());
            }
        }

        return $this->ok($this->present($posts, $viewer), meta: ['next_before' => $next]);
    }

    public function memberPosts(Request $request, string $memberId)
    {
        $viewer = $this->member($request);
        $userId = MemberProfile::findByHandle($memberId)?->user_id ?? abort(404);
        $posts = Post::visibleTo($viewer)->where('user_id', $userId)->newestFirst($request->integer('before') ?: null)->limit(20)->get();

        return $this->ok($this->present($posts, $viewer), meta: ['next_before' => $posts->count() === 20 ? $posts->last()->cursor() : null]);
    }

    public function store(Request $request)
    {
        // People to tag: a list, or one comma-separated text field from a form upload.
        if (is_string($request->input('people'))) {
            $request->merge(['people' => array_values(array_filter(array_map('trim', explode(',', $request->input('people')))))]);
        }
        $data = $request->validate([
            'people' => ['nullable', 'array', 'max:'.\App\Support\PostPeople::MAX],
            'people.*' => ['string', 'max:60'],
            // Blue-tick members can write longer posts.
            'body' => ['nullable', 'required_without_all:photos,repost_of_id,video,video_url', 'string', 'max:'.($request->user()?->profile?->isVerified() ? 5000 : 2000)],
            'audience' => ['required', 'in:members,area,vibhag'],
            'vibhag_id' => ['nullable', 'required_if:audience,vibhag', 'integer', 'exists:vibhags,id'],
            'repost_of_id' => ['nullable', 'integer', 'exists:posts,id'],
            'photos' => ['nullable', 'array', 'max:10'],
            'photos.*' => ['image', 'mimes:jpeg,png,webp', 'max:5120'],
            // One video: a clip from the phone (up to 65 MB) or a YouTube / web link.
            'video' => ['nullable', 'file', 'mimetypes:video/mp4,video/quicktime,video/webm,video/3gpp,video/x-matroska', 'max:66560'],
            'video_url' => ['nullable', 'url:https', 'max:300'],
        ], [
            'video.max' => 'Videos can be up to 65 MB. For longer videos, put them on YouTube and paste the link.',
            'video.mimetypes' => 'Use an MP4, MOV or WebM video.',
            'photos.max' => 'Up to 10 photos in one post.',
            'people.max' => 'Tag up to '.\App\Support\PostPeople::MAX.' people in one post.',
            'photos.*.max' => 'Each photo can be up to 5 MB.',
        ]);
        if ($request->hasFile('video') && $request->filled('video_url')) {
            throw new ApiException('ONE_VIDEO', 'Add either a video file or a link, not both.', 422);
        }
        $viewer = $this->member($request);

        if ($data['audience'] === 'area' && ! $viewer->profile?->orgUnit) {
            throw new ApiException('AREA_REQUIRED', 'Choose your district in your profile to post to your area.', 422);
        }
        if ($data['audience'] === 'vibhag' && ! $viewer->vibhags()->where('vibhags.id', $data['vibhag_id'])->exists()) {
            throw new ApiException('NOT_IN_VIBHAG', 'You can post to a Vibhag only after joining it.', 403);
        }
        $original = null;
        if (! empty($data['repost_of_id'])) {
            $original = Post::visibleTo($viewer)->findOrFail($data['repost_of_id']);
            $original = $original->original ?? $original; // repost the source, not a repost
            if (Post::where('user_id', $viewer->id)->where('repost_of_id', $original->id)->whereNull('body')->exists() && empty($data['body'])) {
                throw new ApiException('ALREADY_REPOSTED', 'You have already reposted this.', 409);
            }
        }

        $disk = config('abvp.media_disk');
        $photos = collect($request->file('photos', []))->map(fn ($f) => $f->storeAs('posts/'.now()->format('Y/m'), Str::uuid().'.'.$f->extension(), ['disk' => $disk, 'visibility' => 'private']))->all();
        $videos = [];
        if ($v = $request->file('video')) {
            $path = $v->storeAs('posts/videos/'.now()->format('Y/m'), Str::uuid().'.'.($v->extension() ?: 'mp4'), ['disk' => $disk, 'visibility' => 'private']);
            // A cover picture from the upload itself (no download), when ffmpeg is installed.
            $cover = \App\Support\VideoCover::fromFile($v->getRealPath(), $path);
            $videos[] = array_filter(['path' => $path, 'cover' => $cover]);
        } elseif (! empty($data['video_url'])) {
            $videos[] = ['url' => $data['video_url']];
        }

        // Blue-tick (verified) members are trusted: their posts go live without waiting for approval.
        $needsApproval = Post::approvalRequired() && Post::canHoldForApproval()
            && ! $viewer->profile?->isVerified()
            && ! app(\App\Services\AccessControl::class)->can($viewer, 'feed.moderate');

        // Feed-size copies, so the feed loads fast (older posts get theirs on first view).
        $thumbs = collect($photos)->map(fn ($p) => \App\Support\Thumbnail::make($p))->all();

        $post = DB::transaction(function () use ($data, $viewer, $photos, $thumbs, $videos, $original, $needsApproval) {
            $post = Post::create([
                'user_id' => $viewer->id,
                'body' => $data['body'] ?? null,
                'audience' => $data['audience'],
                'org_unit_id' => $data['audience'] === 'area' ? ($viewer->profile->orgUnit?->ancestorOfType('district') ?? $viewer->profile->orgUnit)?->id : null,
                'vibhag_id' => $data['audience'] === 'vibhag' ? $data['vibhag_id'] : null,
                'repost_of_id' => $original?->id,
                'photos' => $photos ?: null,
                'photo_thumbs' => array_filter($thumbs) ? $thumbs : null,
                'videos' => $videos ?: null,
            ]);
            if ($needsApproval) {
                $post->forceFill(['hidden_at' => now(), 'pending_at' => now(), 'hidden_reason' => 'Waiting for approval'])->save();
            }
            foreach (Post::extractTags($post->body) as $tag) {
                DB::table('post_tags')->insert(['post_id' => $post->id, 'tag' => $tag, 'created_at' => now()]);
            }
            if ($original) {
                $original->increment('reposts_count');
            }

            return $post;
        });

        if (! empty($data['people']) && ! $original) {
            \App\Support\PostPeople::tag($post, $viewer, $data['people']);
            \App\Support\PostPeople::notifyPending($post);
        }

        if ($original && $original->user_id !== $viewer->id) {
            AppNotification::sendMany([$original->user_id], 'post_repost', $this->nameOf($viewer).' reposted your post', Str::limit((string) $original->body, 80), ['post_id' => $original->id, 'actor_id' => $viewer->id]);
        }

        if ($post->audience === 'members' && ! $post->hidden_at) {
            \App\Services\SearchIndex::submitLater([ShareController::SITE.'/community/post/'.$post->id, $viewer->profile?->member_id ? ShareController::SITE.$viewer->profile->profilePath() : null]);
        }

        return $this->ok($this->present(new \Illuminate\Database\Eloquent\Collection([$post->fresh()]), $viewer)[0], 201);
    }

    public function show(Request $request, int $id)
    {
        $viewer = $this->member($request);
        $post = Post::visibleTo($viewer)->findOrFail($id);
        $comments = PostComment::where('post_id', $post->id)->whereNotIn('user_id', Post::blockedIdsFor($viewer))
            ->with('author.profile')->orderBy('id')->limit(200)->get();

        return $this->ok($this->present(new \Illuminate\Database\Eloquent\Collection([$post]), $viewer)[0] + [
            'replies' => $comments->map(fn ($c) => [
                'id' => $c->id,
                'body' => $c->body,
                'author' => $this->person($c->author),
                'is_mine' => $c->user_id === $viewer->id,
                'at' => $c->created_at->toIso8601String(),
            ]),
        ]);
    }

    public function destroy(Request $request, Post $post, AccessControl $access)
    {
        $viewer = $request->user();
        if ($post->user_id !== $viewer->id) {
            throw new ApiException('FORBIDDEN', 'You can delete only your own posts. Report it if something is wrong.', 403);
        }
        if ($post->repost_of_id) {
            Post::whereKey($post->repost_of_id)->where('reposts_count', '>', 0)->decrement('reposts_count');
        }
        $post->delete();

        return $this->ok(['deleted' => true]);
    }

    /**
     * The author changes the text of their post (like Instagram and X). Photos, videos and the
     * audience stay as they are. Hashtags follow the new text and the post shows "Edited".
     */
    public function update(Request $request, Post $post)
    {
        $viewer = $request->user();
        if ($post->user_id !== $viewer->id) {
            throw new ApiException('FORBIDDEN', 'You can edit only your own posts.', 403);
        }
        $hasMedia = ! empty($post->photos) || ! empty($post->videos) || $post->repost_of_id;
        $data = $request->validate([
            'body' => [$hasMedia ? 'nullable' : 'required', 'string', 'max:'.($viewer->profile?->isVerified() ? 5000 : 2000)],
        ], ['body.required' => 'Write something – a post without photos or a video needs text.']);
        $body = trim((string) ($data['body'] ?? ''));
        $body = $body === '' ? null : $body;
        if ($body === $post->body) {
            return $this->ok($this->present(new \Illuminate\Database\Eloquent\Collection([$post]), $viewer)[0]);
        }
        DB::transaction(function () use ($post, $body) {
            $post->forceFill(['body' => $body, 'edited_at' => now()])->save();
            DB::table('post_tags')->where('post_id', $post->id)->delete();
            foreach (Post::extractTags($body) as $tag) {
                DB::table('post_tags')->insert(['post_id' => $post->id, 'tag' => $tag, 'created_at' => now()]);
            }
        });

        return $this->ok($this->present(new \Illuminate\Database\Eloquent\Collection([$post->fresh()]), $viewer)[0]);
    }

    /** Undo a repost: removes your plain repost of this post (the original, or a repost of it). */
    /** Members to tag in a post: matching name or username, people I follow first. */
    public function suggestPeople(Request $request)
    {
        $data = $request->validate(['q' => ['required', 'string', 'min:1', 'max:40']]);
        $viewer = $this->member($request);
        $q = ltrim(trim($data['q']), '@');
        $blocked = Post::blockedIdsFor($viewer);
        $rows = MemberProfile::where('membership_status', MemberProfile::STATUS_APPROVED)
            ->where('user_id', '!=', $viewer->id)
            ->whereNotIn('user_id', $blocked)
            ->whereNotNull('username')
            ->where(fn ($w) => $w->where('username', 'like', $q.'%')->orWhere('full_name', 'like', '%'.$q.'%'))
            ->orderByRaw('user_id in (select followee_id from follows where follower_id = ?) desc', [$viewer->id])
            ->orderByRaw('verified_at is null')
            ->orderBy('full_name')
            ->with('orgUnit')
            ->limit(10)->get();

        return $this->ok($rows->map(fn (MemberProfile $p) => [
            'member_id' => $p->member_id,
            'username' => $p->username,
            'name' => $p->full_name,
            'verified' => $p->isVerified(),
            'place' => $p->orgUnit?->name,
            'photo_url' => $p->photo_path ? \App\Support\MediaUrl::make('media.photo', ['profile' => $p->id], $p->photo_path, 60) : null,
        ])->values());
    }

    /** Posts this member is tagged in (approved tags only), newest first. */
    public function tagged(Request $request, string $memberId)
    {
        $viewer = $this->member($request);
        $userId = MemberProfile::findByHandle($memberId)?->user_id ?? abort(404);
        $posts = Post::visibleTo($viewer)
            ->whereIn('id', DB::table('post_people')->where('user_id', $userId)->where('status', 'approved')->select('post_id'))
            ->newestFirst($request->integer('before') ?: null)->limit(20)->get();

        return $this->ok($this->present($posts, $viewer), meta: ['next_before' => $posts->count() === 20 ? $posts->last()->cursor() : null]);
    }

    /** Posts I was tagged in and have not approved yet. */
    public function tagRequests(Request $request)
    {
        $viewer = $this->member($request);
        $posts = Post::visibleTo($viewer)
            ->whereIn('id', DB::table('post_people')->where('user_id', $viewer->id)->where('status', 'pending')->select('post_id'))
            ->newestFirst(null)->limit(50)->get();

        return $this->ok($this->present($posts, $viewer));
    }

    /** Approve a tag: the post shows me as tagged, and appears in my Tagged tab. */
    public function approveTag(Request $request, int $id)
    {
        $viewer = $this->member($request);
        $n = DB::table('post_people')->where('post_id', $id)->where('user_id', $viewer->id)->update(['status' => 'approved', 'updated_at' => now()]);
        if (! $n) {
            throw new ApiException('NOT_TAGGED', 'You are not tagged in this post.', 404);
        }

        return $this->ok(['my_tag' => 'approved']);
    }

    /** Decline a tag request, or remove myself from a post I approved earlier. */
    public function removeTag(Request $request, int $id)
    {
        $viewer = $this->member($request);
        $n = DB::table('post_people')->where('post_id', $id)->where('user_id', $viewer->id)->delete();
        if (! $n) {
            throw new ApiException('NOT_TAGGED', 'You are not tagged in this post.', 404);
        }

        return $this->ok(['my_tag' => null]);
    }

    public function undoRepost(Request $request, int $id)
    {
        $viewer = $request->user();
        $post = Post::find($id);
        $originalId = $post?->repost_of_id && ! $post->body ? $post->repost_of_id : $id;
        $mine = Post::where('user_id', $viewer->id)->where('repost_of_id', $originalId)->whereNull('body')->get();
        if ($mine->isEmpty()) {
            throw new ApiException('NOT_REPOSTED', 'You have not reposted this.', 404);
        }
        DB::transaction(function () use ($mine, $originalId) {
            foreach ($mine as $r) {
                Post::whereKey($originalId)->where('reposts_count', '>', 0)->decrement('reposts_count');
                $r->delete();
            }
        });

        return $this->ok([
            'post_id' => $originalId,
            'removed_ids' => $mine->pluck('id')->values(),
            'reposts' => (int) Post::whereKey($originalId)->value('reposts_count'),
        ]);
    }

    public function like(Request $request, int $id)
    {
        $viewer = $this->member($request);
        $post = Post::visibleTo($viewer)->findOrFail($id);

        $liked = DB::transaction(function () use ($post, $viewer) {
            $deleted = DB::table('post_likes')->where('post_id', $post->id)->where('user_id', $viewer->id)->delete();
            if ($deleted) {
                Post::whereKey($post->id)->where('likes_count', '>', 0)->decrement('likes_count');

                return false;
            }
            try {
                DB::table('post_likes')->insert(['post_id' => $post->id, 'user_id' => $viewer->id, 'created_at' => now()]);
                Post::whereKey($post->id)->increment('likes_count');
            } catch (UniqueConstraintViolationException) {
                // A double tap: already liked.
            }

            return true;
        });

        return $this->ok(['liked' => $liked, 'likes_count' => Post::whereKey($post->id)->value('likes_count')]);
    }

    /** Save or unsave a post (a private bookmark; nobody else sees it). */
    public function save(Request $request, int $id)
    {
        $viewer = $this->member($request);
        $post = Post::visibleTo($viewer)->findOrFail($id);
        $deleted = DB::table('post_saves')->where('post_id', $post->id)->where('user_id', $viewer->id)->delete();
        if (! $deleted) {
            DB::table('post_saves')->insertOrIgnore(['post_id' => $post->id, 'user_id' => $viewer->id, 'created_at' => now()]);
        }

        return $this->ok(['saved' => ! $deleted]);
    }

    /** My saved posts, newest saved first. Posts that were removed or hidden drop out. */
    public function saved(Request $request)
    {
        $viewer = $this->member($request);
        $before = $request->integer('before') ?: null; // a save time in unix seconds
        $rows = DB::table('post_saves')->where('user_id', $viewer->id)
            ->when($before, fn ($q) => $q->where('created_at', '<', date('Y-m-d H:i:s', $before)))
            ->orderByDesc('created_at')->limit(20)->get(['post_id', 'created_at']);
        $posts = Post::visibleTo($viewer)->whereIn('id', $rows->pluck('post_id'))->get()->keyBy('id');
        $ordered = new \Illuminate\Database\Eloquent\Collection($rows->map(fn ($r) => $posts->get($r->post_id))->filter()->values()->all());
        $last = $rows->last();

        return $this->ok($this->present($ordered, $viewer), meta: [
            'next_before' => $rows->count() === 20 && $last ? strtotime($last->created_at) : null,
        ]);
    }

    public function comment(Request $request, int $id)
    {
        $data = $request->validate(['body' => ['required', 'string', 'min:1', 'max:500']]);
        $viewer = $this->member($request);
        $post = Post::visibleTo($viewer)->whereNull('hidden_at')->findOrFail($id);

        $c = DB::transaction(function () use ($post, $viewer, $data) {
            $c = PostComment::create(['post_id' => $post->id, 'user_id' => $viewer->id, 'body' => $data['body']]);
            $post->increment('comments_count');

            return $c;
        });
        if ($post->user_id !== $viewer->id) {
            AppNotification::sendMany([$post->user_id], 'post_comment', $this->nameOf($viewer).' replied to your post', Str::limit($data['body'], 80), ['post_id' => $post->id, 'actor_id' => $viewer->id]);
        }

        return $this->ok(['id' => $c->id, 'body' => $c->body, 'author' => $this->person($viewer), 'is_mine' => true, 'at' => $c->created_at->toIso8601String()], 201);
    }

    public function deleteComment(Request $request, PostComment $comment)
    {
        $viewer = $request->user();
        if ($comment->user_id !== $viewer->id && $comment->post->user_id !== $viewer->id) {
            throw new ApiException('FORBIDDEN', 'Only the person who wrote it, or the post author, can remove this reply.', 403);
        }
        DB::transaction(function () use ($comment) {
            Post::whereKey($comment->post_id)->where('comments_count', '>', 0)->decrement('comments_count');
            $comment->delete();
        });

        return $this->ok(['deleted' => true]);
    }

    public function report(Request $request, int $id)
    {
        $data = $request->validate(['reason' => ['required', 'in:'.implode(',', array_keys(self::REPORT_REASONS))], 'note' => ['nullable', 'string', 'max:300']]);
        $viewer = $this->member($request);
        $post = Post::visibleTo($viewer)->findOrFail($id);
        if ($post->user_id === $viewer->id) {
            throw new ApiException('OWN_POST', 'You cannot report your own post. Delete it instead.');
        }

        try {
            DB::table('post_reports')->insert(['post_id' => $post->id, 'user_id' => $viewer->id, 'reason' => $data['reason'], 'note' => $data['note'] ?? null, 'created_at' => now()]);
            $post->increment('reports_count');
        } catch (UniqueConstraintViolationException) {
            // One report per person per post. A second one (another comment, or after an admin
            // dismissed the first) updates it, so the admin sees it again under Reported.
            $old = DB::table('post_reports')->where('post_id', $post->id)->where('user_id', $viewer->id)->first();
            // Still waiting for review: keep both notes. Reviewed already: start afresh.
            $reviewed = $post->reviewed_at && $old?->created_at && $post->reviewed_at->gte($old->created_at);
            $note = collect([$reviewed ? null : $old?->note, $data['note'] ?? null])->filter()->unique()->implode(' | ');
            if ($old && ($note !== (string) $old->note || $data['reason'] !== $old->reason || $reviewed)) {
                DB::table('post_reports')->where('post_id', $post->id)->where('user_id', $viewer->id)
                    ->update(['reason' => $data['reason'], 'note' => mb_substr($note, -300) ?: null, 'created_at' => now()]);

                return $this->ok(['reported' => true]);
            }

            return $this->ok(['reported' => true, 'already' => true]);
        }

        // Enough people objecting hides it until an admin looks.
        // Blue-tick members' posts need twice as many reports before they are hidden.
        $limit = $post->author?->profile?->isVerified() ? Post::AUTO_HIDE_REPORTS * 2 : Post::AUTO_HIDE_REPORTS;
        if ($post->fresh()->reports_count >= $limit && ! $post->hidden_at && ! $post->reviewed_at) {
            $post->forceFill(['hidden_at' => now(), 'hidden_reason' => 'Hidden after several reports, waiting for review'])->save();
        }

        return $this->ok(['reported' => true]);
    }

    public function follow(Request $request, string $memberId)
    {
        $viewer = $this->member($request);
        $target = MemberProfile::findByHandle($memberId)?->user ?? abort(404);
        abort_unless($target->status === 'active', 404);
        if ($target->id === $viewer->id) {
            throw new ApiException('SELF_FOLLOW', 'You cannot follow yourself.');
        }
        if (self::blockedBetween($viewer->id, $target->id)) {
            throw new ApiException('BLOCKED', 'You cannot follow this person.', 403);
        }

        $deleted = DB::table('follows')->where('follower_id', $viewer->id)->where('followee_id', $target->id)->delete();
        if (! $deleted) {
            DB::table('follows')->insertOrIgnore(['follower_id' => $viewer->id, 'followee_id' => $target->id, 'created_at' => now()]);
            AppNotification::sendMany([$target->id], 'new_follower', $this->nameOf($viewer).' started following you', null, ['member_id' => $viewer->profile?->member_id, 'actor_id' => $viewer->id]);
        }

        return $this->ok(['following' => ! $deleted, 'followers' => DB::table('follows')->where('followee_id', $target->id)->count()]);
    }

    /**
     * Block a member: their posts and comments disappear for you (and yours for them),
     * neither of you can follow the other, and existing follows both ways are removed.
     */
    public function block(Request $request, string $memberId)
    {
        $viewer = $this->member($request);
        $target = MemberProfile::findByHandle($memberId)?->user ?? abort(404);
        if ($target->id === $viewer->id) {
            throw new ApiException('SELF_BLOCK', 'You cannot block yourself.');
        }
        DB::transaction(function () use ($viewer, $target) {
            DB::table('user_blocks')->insertOrIgnore(['blocker_id' => $viewer->id, 'blocked_id' => $target->id, 'created_at' => now()]);
            DB::table('follows')->where(fn ($q) => $q->where('follower_id', $viewer->id)->where('followee_id', $target->id))
                ->orWhere(fn ($q) => $q->where('follower_id', $target->id)->where('followee_id', $viewer->id))->delete();
        });

        return $this->ok(['blocked' => true]);
    }

    public function unblock(Request $request, string $memberId)
    {
        $viewer = $this->member($request);
        $target = MemberProfile::findByHandle($memberId)?->user ?? abort(404);
        DB::table('user_blocks')->where('blocker_id', $viewer->id)->where('blocked_id', $target->id)->delete();

        return $this->ok(['blocked' => false]);
    }

    /** People I have blocked, newest first – so I can unblock them from Settings. */
    public function blocked(Request $request)
    {
        $viewer = $this->member($request);
        $rows = DB::table('user_blocks')->where('blocker_id', $viewer->id)->latest('created_at')->get();
        $users = User::with('profile.orgUnit')->whereIn('id', $rows->pluck('blocked_id'))->get()->keyBy('id');

        return $this->ok($rows->map(fn ($r) => isset($users[$r->blocked_id]) && $users[$r->blocked_id]->profile?->member_id
            ? $this->person($users[$r->blocked_id]) + ['blocked_at' => \Illuminate\Support\Carbon::parse($r->created_at)->toIso8601String()]
            : null)->filter()->values());
    }

    public static function blockedBetween(int $a, int $b): bool
    {
        return DB::table('user_blocks')->where(fn ($q) => $q->where('blocker_id', $a)->where('blocked_id', $b))
            ->orWhere(fn ($q) => $q->where('blocker_id', $b)->where('blocked_id', $a))->exists();
    }

    /**
     * Who follows a member, or whom they follow (newest first). Signed-in only: names, photos,
     * district and the tick – never phone numbers. Each row says if the viewer follows that person.
     */
    public function people(Request $request, string $memberId, string $list)
    {
        $viewer = $this->member($request);
        $target = MemberProfile::findByHandle($memberId)?->user ?? abort(404);
        abort_unless($target->status === 'active', 404);
        [$mine, $other] = $list === 'followers' ? ['followee_id', 'follower_id'] : ['follower_id', 'followee_id'];
        $rows = DB::table('follows')->where($mine, $target->id)
            ->when($request->integer('before'), fn ($q, $b) => $q->where('created_at', '<', \Illuminate\Support\Carbon::createFromTimestamp($b)))
            ->latest('created_at')->limit(50)->get();
        $users = User::with('profile.orgUnit')->whereIn('id', $rows->pluck($other))->where('status', 'active')->get()->keyBy('id');
        $iFollow = DB::table('follows')->where('follower_id', $viewer->id)->whereIn('followee_id', $users->keys())->pluck('followee_id')->flip();

        $out = $rows->map(function ($r) use ($users, $other, $iFollow, $viewer) {
            $u = $users[$r->{$other}] ?? null;
            if (! $u || ! $u->profile?->member_id) {
                return null;
            }
            $p = $u->profile;

            return [
                'member_id' => $p->member_id,
                'username' => $p->username,
                'name' => $p->full_name ?: $u->name,
                'verified' => $p->isVerified(),
                'place' => ($p->orgUnit?->ancestorOfType('district') ?? $p->orgUnit)?->name,
                'photo_url' => $p->photo_path ? \App\Support\MediaUrl::make('media.photo', ['profile' => $p->id], $p?->photo_path, 60) : null,
                'is_me' => $u->id === $viewer->id,
                'is_following' => $iFollow->has($u->id),
            ];
        })->filter()->values();

        return $this->ok($out, meta: ['next_before' => $rows->count() === 50 ? \Illuminate\Support\Carbon::parse($rows->last()->created_at)->timestamp : null]);
    }

    public function trending(Request $request)
    {
        $this->member($request);
        $tags = DB::table('post_tags')->join('posts', 'posts.id', '=', 'post_tags.post_id')
            ->whereNull('posts.hidden_at')->where('posts.audience', 'members')->where('post_tags.created_at', '>=', now()->subDays(7))
            ->selectRaw('tag, count(*) n')->groupBy('tag')->orderByDesc('n')->limit(10)->get();

        return $this->ok($tags->map(fn ($t) => ['tag' => $t->tag, 'posts' => (int) $t->n]));
    }

    public static function counts(User $user, ?User $viewer = null): array
    {
        return [
            'posts' => Post::where('user_id', $user->id)->whereNull('hidden_at')->count(),
            'followers' => DB::table('follows')->where('followee_id', $user->id)->count(),
            'following' => DB::table('follows')->where('follower_id', $user->id)->count(),
            'is_following' => $viewer ? DB::table('follows')->where('follower_id', $viewer->id)->where('followee_id', $user->id)->exists() : false,
            'is_blocked' => $viewer ? DB::table('user_blocks')->where('blocker_id', $viewer->id)->where('blocked_id', $user->id)->exists() : false,
        ];
    }

    /** The community is open to everyone who has signed in; posting needs a name others can see. */
    private function member(Request $request): User
    {
        $u = $request->user();
        if ($request->isMethod('post') && blank($u->profile?->full_name ?: $u->name)) {
            throw new ApiException('NAME_REQUIRED', 'Add your name to your profile before posting.', 422);
        }

        return $u;
    }

    private function nameOf(User $u): string
    {
        return (string) ($u->profile?->full_name ?: $u->name ?? 'Someone');
    }

    private function person(?User $u): array
    {
        $p = $u?->profile;

        return [
            'name' => $p?->full_name ?: $u?->name,
            'member_id' => $p?->member_id,
            'username' => $p?->username,
            'verified' => (bool) $p?->isVerified(),
            'place' => $p?->orgUnit?->name,
            'photo_url' => $p?->photo_path ? \App\Support\MediaUrl::make('media.photo', ['profile' => $p->id], $p?->photo_path, 60) : null,
        ];
    }

    /** @param Collection<int, Post> $posts */
    /** A reel was watched: each person counts once per post (the author doesn't count). */
    public function view(Request $request, int $id)
    {
        $viewer = $this->member($request);
        $post = Post::visibleTo($viewer)->findOrFail($id);
        if ($post->user_id !== $viewer->id) {
            $added = DB::table('post_views')->insertOrIgnore(['post_id' => $post->id, 'user_id' => $viewer->id, 'created_at' => now()]);
            if ($added) {
                Post::whereKey($post->id)->increment('views_count');
            }
        }

        return $this->ok(['views' => (int) Post::whereKey($post->id)->value('views_count')]);
    }

    private function present(Collection $posts, User $viewer): array
    {
        $posts->load('author.profile.orgUnit', 'vibhag', 'original.author.profile.orgUnit');
        $ids = $posts->pluck('id')->merge($posts->pluck('repost_of_id')->filter());
        $liked = DB::table('post_likes')->where('user_id', $viewer->id)->whereIn('post_id', $ids)->pluck('post_id')->flip();
        $reposted = Post::where('user_id', $viewer->id)->whereIn('repost_of_id', $ids)->pluck('repost_of_id')->flip();
        $saved = DB::table('post_saves')->where('user_id', $viewer->id)->whereIn('post_id', $ids)->pluck('post_id')->flip();
        $authors = $posts->pluck('user_id')->merge($posts->pluck('original.user_id')->filter())->unique();
        $iFollow = DB::table('follows')->where('follower_id', $viewer->id)->whereIn('followee_id', $authors)->pluck('followee_id')->flip();
        [$people, $myTags] = \App\Support\PostPeople::forPosts($ids->all(), $viewer);

        $one = function (Post $p) use ($viewer, $liked, $reposted, $saved, $iFollow, $people, $myTags) {
            return [
                'id' => $p->id,
                'author' => $this->person($p->author),
                'body' => $p->body,
                'audience' => $p->audience,
                'audience_label' => match ($p->audience) { 'area' => 'Only my district', 'vibhag' => $p->vibhag?->name ?? 'Vibhag', default => 'All members' },
                'photo_urls' => collect($p->photos ?? [])->keys()->map(fn ($i) => \App\Support\MediaUrl::make('media.post', ['post' => $p->id, 'index' => $i], ($p->photos[$i] ?? null), 60))->values(),
                'thumb_urls' => $p->thumbUrls(60),
                'videos' => $p->videoList(),
                // A link anyone can share; it opens the post on the website (after sign-in).
                'share_url' => 'https://abvpconnect.org/community/post/'.$p->id,
                'views' => (int) $p->views_count,
                'likes' => $p->likes_count,
                'comments' => $p->comments_count,
                'reposts' => $p->reposts_count,
                'liked' => $liked->has($p->id),
                'reposted' => $reposted->has($p->id),
                'saved' => $saved->has($p->id),
                'is_mine' => $p->user_id === $viewer->id,
                // For the Follow button on reels.
                'following_author' => $iFollow->has($p->user_id),
                // Tagged people who approved; and this viewer's own tag (pending | approved).
                'people' => $people[$p->id] ?? [],
                'my_tag' => $myTags[$p->id] ?? null,
                'boosted' => $p->isBoosted(),
                'hidden' => $p->hidden_at !== null,
                'pending' => $p->pending_at !== null && $p->hidden_at !== null,
                // live | pending | rejected | hidden | review – the reason only for the author.
                'status' => $p->status(),
                'status_reason' => $p->user_id === $viewer->id && $p->hidden_at !== null ? $p->hidden_reason : null,
                'at' => $p->shownAt()->toIso8601String(),
                // Set when the author changed the text after posting.
                'edited_at' => $p->edited_at?->toIso8601String(),
            ];
        };

        return $posts->map(function (Post $p) use ($one) {
            $row = $one($p);
            $row['repost_of'] = $p->original && ! $p->original->hidden_at ? $one($p->original) : null;

            return $row;
        })->values()->all();
    }
}
