<?php

namespace App\Support;

use App\Models\AppNotification;
use App\Models\MemberProfile;
use App\Models\Post;
use App\Models\User;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;

/** Tagging people in posts: who is tagged, approvals and notifications. */
class PostPeople
{
    public const MAX = 20;

    /**
     * Tag these people (usernames or member numbers) in a new post. Skips the
     * author, unknown handles and anyone blocked either way.
     *
     * @param  array<int,string>  $handles
     */
    public static function tag(Post $post, User $author, array $handles): void
    {
        $ids = collect($handles)
            ->map(fn ($h) => MemberProfile::findByHandle(ltrim(trim((string) $h), '@'))?->user_id)
            ->filter()
            ->unique()
            ->reject(fn ($id) => $id === $author->id)
            ->reject(fn ($id) => \App\Http\Controllers\Api\V1\FeedController::blockedBetween($author->id, $id))
            ->take(self::MAX);
        foreach ($ids as $id) {
            DB::table('post_people')->insertOrIgnore([
                'post_id' => $post->id, 'user_id' => $id, 'status' => 'pending',
                'notified' => false, 'created_at' => now(), 'updated_at' => now(),
            ]);
        }
    }

    /** Ask the tagged people to approve, once the post is live. */
    public static function notifyPending(Post $post): void
    {
        if ($post->hidden_at !== null) {
            return;
        }
        $ids = DB::table('post_people')->where('post_id', $post->id)->where('notified', false)->pluck('user_id')->all();
        if (! $ids) {
            return;
        }
        DB::table('post_people')->where('post_id', $post->id)->whereIn('user_id', $ids)->update(['notified' => true]);
        $author = $post->author;
        $name = (string) ($author?->profile?->full_name ?: $author?->name ?? 'Someone');
        AppNotification::sendMany($ids, 'post_tag', $name.' tagged you in a post', 'Approve it to show it on your profile. '.Str::limit((string) $post->body, 60), ['post_id' => $post->id, 'actor_id' => $post->user_id]);
    }

    /**
     * Approved people on each post, and this viewer's own tag on each.
     *
     * @param  array<int,int>  $postIds
     * @return array{0: array<int, array<int, array<string,mixed>>>, 1: array<int,string>}
     */
    public static function forPosts(array $postIds, User $viewer): array
    {
        if (! $postIds) {
            return [[], []];
        }
        $rows = DB::table('post_people')->whereIn('post_id', $postIds)
            ->where(fn ($q) => $q->where('status', 'approved')->orWhere('user_id', $viewer->id))
            ->orderBy('id')->get();
        $profiles = MemberProfile::whereIn('user_id', $rows->pluck('user_id')->unique())->get()->keyBy('user_id');
        $people = [];
        $mine = [];
        foreach ($rows as $r) {
            if ($r->user_id === $viewer->id) {
                $mine[$r->post_id] = $r->status;
            }
            if ($r->status !== 'approved' || ! ($p = $profiles[$r->user_id] ?? null)) {
                continue;
            }
            $people[$r->post_id][] = ['member_id' => $p->member_id, 'username' => $p->username, 'name' => $p->full_name];
        }

        return [$people, $mine];
    }
}
