<?php

namespace App\Http\Controllers\Api\V1;

use App\Http\Controllers\Controller;
use App\Models\MemberProfile;
use App\Models\Post;
use App\Support\ApiException;
use Illuminate\Database\Eloquent\Builder;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\URL;

/**
 * The community as people who are not signed in see it, like a public Instagram page:
 *  - a post meant for all members (live, from an active account) can be opened by its link;
 *  - a member who keeps "public profile" on has a profile page with name, photo, area, bio,
 *    current responsibilities, counts and their public posts.
 * Never here: replies, who liked, follow, phone numbers, email, date of birth, college, or any
 * district-only, Vibhag-only, hidden or waiting post.
 */
class PublicCommunityController extends Controller
{
    /** Posts anyone may see: all-members audience, live, author active. */
    public static function publicPosts(): Builder
    {
        return Post::query()->where('audience', 'members')->whereNull('hidden_at')
            ->whereHas('author', fn ($u) => $u->where('status', 'active'));
    }

    /** Profiles anyone may see: approved, active, and not switched off by the member. */
    public static function publicProfiles(): Builder
    {
        return MemberProfile::query()->whereNotNull('member_id')->whereNotNull('full_name')
            ->where('membership_status', MemberProfile::STATUS_APPROVED)
            ->when(\Illuminate\Support\Facades\Schema::hasColumn('member_profiles', 'public_profile'), fn ($q) => $q->where('public_profile', true))
            ->whereHas('user', fn ($u) => $u->where('status', 'active'));
    }

    public function post(int $id)
    {
        $p = self::publicPosts()->with('author.profile.orgUnit', 'original.author.profile')->find($id)
            ?? throw new ApiException('NOT_PUBLIC', 'Sign in to ABVP Connect to see this post.', 404);

        return $this->ok($this->present($p));
    }

    public function member(string $memberId)
    {
        $profile = $this->profile($memberId);
        $u = $profile->user;

        return $this->ok([
            'member_id' => $profile->member_id,
            'full_name' => $profile->full_name,
            'verified' => $profile->isVerified(),
            'photo_url' => $this->photo($profile),
            // District, not the exact unit or college.
            'place' => ($profile->orgUnit?->ancestorOfType('district') ?? $profile->orgUnit)?->name,
            'bio' => $profile->bio,
            'roles' => $u->responsibilities()->where('is_current', true)->with('orgUnit')->get()
                ->map(fn ($r) => trim($r->title.($r->orgUnit ? ', '.$r->orgUnit->name : '')))->values(),
            'social' => [
                'posts' => self::publicPosts()->where('user_id', $u->id)->where(fn ($q) => $q->whereNull('repost_of_id')->orWhereNotNull('body'))->count(),
                'followers' => DB::table('follows')->where('followee_id', $u->id)->count(),
                'following' => DB::table('follows')->where('follower_id', $u->id)->count(),
            ],
            'url' => ShareController::SITE.'/people/'.$profile->member_id,
        ]);
    }

    public function memberPosts(Request $request, string $memberId)
    {
        $profile = $this->profile($memberId);
        $posts = self::publicPosts()->where('user_id', $profile->user_id)
            ->where(fn ($q) => $q->whereNull('repost_of_id')->orWhereNotNull('body')) // own posts, not plain reposts
            ->when($request->integer('before'), fn ($q, $b) => $q->where('id', '<', $b))
            ->with('author.profile.orgUnit', 'original.author.profile')->latest('id')->limit(24)->get();

        return $this->ok($posts->map(fn (Post $p) => $this->present($p))->values(), meta: ['next_before' => $posts->count() === 24 ? $posts->last()->id : null]);
    }

    /** Public post and profile addresses for the website's sitemap. */
    public function sitemap()
    {
        $posts = self::publicPosts()->where(fn ($q) => $q->whereNull('repost_of_id')->orWhereNotNull('body'))
            ->latest('id')->limit(5000)->get(['id', 'updated_at', 'created_at']);
        $people = self::publicProfiles()->whereIn('user_id', self::publicPosts()->select('user_id'))
            ->latest('updated_at')->limit(5000)->get(['member_id', 'updated_at']);

        return $this->ok([
            'posts' => $posts->map(fn ($p) => ['id' => $p->id, 'updated_at' => ($p->updated_at ?? $p->created_at)->toIso8601String()]),
            'members' => $people->map(fn ($m) => ['member_id' => $m->member_id, 'updated_at' => $m->updated_at?->toIso8601String()]),
        ]);
    }

    private function profile(string $memberId): MemberProfile
    {
        return self::publicProfiles()->where('member_id', $memberId)->with('orgUnit', 'user')->first()
            ?? throw new ApiException('NOT_PUBLIC', 'This profile is only visible to people signed in to ABVP Connect.', 404);
    }

    private function photo(?MemberProfile $p): ?string
    {
        return $p && $p->photo_path ? URL::temporarySignedRoute('media.photo', now()->addHours(2), ['profile' => $p->id]) : null;
    }

    private function present(Post $p): array
    {
        $prof = $p->author?->profile;
        $open = $prof && self::publicProfiles()->whereKey($prof->id)->exists();
        $one = fn (Post $x) => [
            'id' => $x->id,
            'body' => $x->body,
            'photo_urls' => collect($x->photos ?? [])->keys()->map(fn ($i) => URL::temporarySignedRoute('media.post', now()->addHours(2), ['post' => $x->id, 'index' => $i]))->values(),
            'videos' => $x->videoList(),
        ];
        $row = $one($p) + [
            // A private profile still shows the name on its public post, but no photo and no link.
            'author' => [
                'name' => $prof?->full_name ?: $p->author?->name ?: 'Member',
                'member_id' => $open ? $prof->member_id : null,
                'verified' => (bool) $prof?->isVerified(),
                'photo_url' => $open ? $this->photo($prof) : null,
                'place' => $open ? ($prof->orgUnit?->ancestorOfType('district') ?? $prof->orgUnit)?->name : null,
            ],
            'likes' => $p->likes_count,
            'comments' => $p->comments_count,
            'reposts' => $p->reposts_count,
            'at' => $p->created_at->toIso8601String(),
            'share_url' => ShareController::SITE.'/community/post/'.$p->id,
        ];
        $orig = $p->original;
        $row['repost_of'] = $orig && ! $orig->hidden_at && $orig->audience === 'members'
            ? $one($orig) + ['author' => ['name' => $orig->author?->profile?->full_name ?: $orig->author?->name ?: 'Member']]
            : null;

        return $row;
    }
}
