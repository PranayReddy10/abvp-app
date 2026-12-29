<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Builder;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;
use Illuminate\Database\Eloquent\Relations\HasMany;

class Post extends Model
{
    /** Five reports hide a post until an admin reviews it. */
    public const AUTO_HIDE_REPORTS = 5;

    protected $fillable = ['user_id', 'body', 'audience', 'org_unit_id', 'vibhag_id', 'repost_of_id', 'photos', 'photo_thumbs', 'videos'];

    protected static function booted(): void
    {
        static::created(function (Post $post) {
            if (self::hasPublishedAt()) {
                $post->markPublished();
            }
        });
        // A deleted post takes its photos and video files with it.
        static::deleted(function (Post $post) {
            $files = [...($post->photos ?? []), ...collect($post->videos ?? [])->pluck('path')->filter()->all(), ...collect($post->videos ?? [])->pluck('cover')->filter()->all()];
            foreach ($files as $path) {
                rescue(fn () => \App\Services\MediaStorage::read($path)?->delete($path), null, false);
            }
            \App\Support\Thumbnail::delete($post->photo_thumbs ?? [], $post->photos ?? []);
        });
    }

    /** YouTube video ID from a link, if it is one. */
    /** Videos as the website, app and admin show them: a playable file, a YouTube video or a plain link. */
    public function videoList(): array
    {
        return collect($this->videos ?? [])->map(function ($v, $i) {
            $yt = self::youtubeId($v['url'] ?? null);

            return [
                'kind' => ! empty($v['path']) ? 'file' : ($yt ? 'youtube' : 'link'),
                'url' => ! empty($v['path']) ? \App\Support\MediaUrl::make('media.postVideo', ['post' => $this->id, 'index' => $i], ($this->videos[$i]['path'] ?? null), 180) : $v['url'],
                'youtube_id' => $yt,
                'thumb_url' => $yt ? "https://img.youtube.com/vi/$yt/hqdefault.jpg"
                    : (! empty($v['cover']) ? \App\Support\MediaUrl::make('media.postVideoCover', ['post' => $this->id, 'index' => $i], $v['cover'], 180) : null),
            ];
        })->values()->all();
    }

    public static function youtubeId(?string $url): ?string
    {
        return $url && preg_match('~(?:youtu\.be/|youtube\.com/(?:watch\?v=|shorts/|embed/|live/))([A-Za-z0-9_-]{11})~', $url, $m) ? $m[1] : null;
    }

    protected function casts(): array
    {
        return ['photos' => 'array', 'photo_thumbs' => 'array', 'videos' => 'array', 'hidden_at' => 'datetime', 'reviewed_at' => 'datetime', 'pending_at' => 'datetime', 'rejected_at' => 'datetime', 'published_at' => 'datetime', 'boosted_at' => 'datetime', 'boosted_until' => 'datetime', 'edited_at' => 'datetime'];
    }

    public function author(): BelongsTo
    {
        return $this->belongsTo(User::class, 'user_id');
    }

    public function original(): BelongsTo
    {
        return $this->belongsTo(Post::class, 'repost_of_id');
    }

    public function vibhag(): BelongsTo
    {
        return $this->belongsTo(Vibhag::class);
    }

    public function orgUnit(): BelongsTo
    {
        return $this->belongsTo(OrgUnit::class);
    }

    public function comments(): HasMany
    {
        return $this->hasMany(PostComment::class)->orderBy('id');
    }

    /** Posts this member may see: visible, and addressed to them. */
    /** Community → "Posts need approval": new posts wait for an admin unless the author moderates. */
    public static function approvalRequired(): bool
    {
        return rescue(fn () => \App\Models\Setting::value('community.approval_required', '0') === '1', false, false);
    }

    private static ?bool $hasPending = null;

    /** Whether the posts.pending_at column exists (the 2026_11_28 migration has run). */
    /** Whether the database has the "not approved" column yet (until the server migrates). */
    public static function canReject(): bool
    {
        return self::$hasRejected ??= \Illuminate\Support\Facades\Schema::hasColumn('posts', 'rejected_at');
    }

    private static ?bool $hasRejected = null;

    /**
     * Where a post stands: live, waiting for approval, not approved by an admin, hidden by an admin,
     * or hidden after reports until someone reviews it.
     */
    public function status(): string
    {
        return match (true) {
            $this->hidden_at === null => 'live',
            $this->pending_at !== null => 'pending',
            $this->rejected_at !== null => 'rejected',
            $this->hidden_by !== null => 'hidden',
            default => 'review',
        };
    }

    /** Whether posts.published_at / feed_seq exist (the 2026_12_10 migration has run). */
    public static function hasPublishedAt(): bool
    {
        return self::$hasPublished ??= \Illuminate\Support\Facades\Schema::hasColumn('posts', 'feed_seq');
    }

    private static ?bool $hasPublished = null;

    /** Boosting needs its columns (an update deployed without running the migration skips it). */
    public static function hasBoost(): bool
    {
        return self::$hasBoost ??= \Illuminate\Support\Facades\Schema::hasColumn('posts', 'boosted_until');
    }

    private static ?bool $hasBoost = null;

    /** Boosted by an admin right now. */
    public function isBoosted(): bool
    {
        return self::hasBoost() && $this->boosted_until !== null && $this->boosted_until->isFuture() && $this->hidden_at === null;
    }

    /** Goes live now: newest in the feed (used when a post is created and when an admin approves it). */
    public function markPublished(): void
    {
        $at = now();
        $this->forceFill(['published_at' => $at, 'feed_seq' => $at->getTimestampMs() * 1000 + $this->id % 1000])->saveQuietly();
    }

    /** When it went live: approval time for posts that waited, otherwise when it was written. */
    public function shownAt(): \Illuminate\Support\Carbon
    {
        return $this->published_at ?? $this->created_at;
    }

    /** Newest first by when posts went live; `before` is the cursor from the previous page. */
    public function scopeNewestFirst(Builder $q, ?int $before = null): Builder
    {
        if (! self::hasPublishedAt()) {
            return $q->when($before, fn ($w) => $w->where('id', '<', $before))->latest('id');
        }

        return $q->when($before, fn ($w) => $w->where('feed_seq', '<', $before))->orderByDesc('feed_seq')->orderByDesc('id');
    }

    /** The cursor for the page after this post. */
    public function cursor(): int
    {
        return self::hasPublishedAt() && $this->feed_seq ? (int) $this->feed_seq : $this->id;
    }

    public static function canHoldForApproval(): bool
    {
        return self::$hasPending ??= \Illuminate\Support\Facades\Schema::hasColumn('posts', 'pending_at');
    }

    public function scopeVisibleTo(Builder $q, User $viewer): Builder
    {
        $unit = $viewer->profile?->orgUnit;
        $ancestors = $unit ? array_values(array_filter(explode('/', $unit->path))) : [];
        $vibhags = $viewer->vibhags()->pluck('vibhags.id')->all();

        $blocked = self::blockedIdsFor($viewer);
        if ($blocked) {
            // Nothing from people the viewer has blocked (or who blocked the viewer), nor reposts of their posts.
            $q->whereNotIn('user_id', $blocked)
                ->where(fn ($w) => $w->whereNull('repost_of_id')
                    ->orWhereNotIn('repost_of_id', self::query()->withoutGlobalScopes()->whereIn('user_id', $blocked)->select('id')));
        }

        return $q->where(fn ($w) => $w->whereNull('hidden_at')->orWhere('user_id', $viewer->id))
            ->where(fn ($w) => $w->where('user_id', $viewer->id)
                ->orWhere('audience', 'members')
                ->orWhere(fn ($a) => $a->where('audience', 'area')->whereIn('org_unit_id', $ancestors))
                ->orWhere(fn ($a) => $a->where('audience', 'vibhag')->whereIn('vibhag_id', $vibhags)));
    }

    /** Everyone the user has blocked or been blocked by – their content is hidden both ways. */
    public static function blockedIdsFor(User $user): array
    {
        return \Illuminate\Support\Facades\DB::table('user_blocks')->where('blocker_id', $user->id)->pluck('blocked_id')
            ->merge(\Illuminate\Support\Facades\DB::table('user_blocks')->where('blocked_id', $user->id)->pluck('blocker_id'))
            ->unique()->values()->all();
    }

    /** Lower-case #tags in the text, letters/digits/underscore, Indic scripts included. */
    public static function extractTags(?string $body): array
    {
        preg_match_all('/#([\p{L}\p{M}\p{N}_]{2,40})/u', (string) $body, $m);

        return array_values(array_unique(array_map(fn ($t) => mb_strtolower($t), $m[1])));
    }

    /**
     * Reported posts an admin still has to look at: never reviewed, or reported again
     * after an admin last reviewed them.
     */
    public function scopeReportsToReview($q)
    {
        return $q->where('reports_count', '>', 0)->where(fn ($w) => $w->whereNull('reviewed_at')
            ->orWhereExists(fn ($e) => $e->from('post_reports')->whereColumn('post_reports.post_id', 'posts.id')->whereColumn('post_reports.created_at', '>', 'posts.reviewed_at')));
    }

    /** Feed-size photo links (smaller copies; made on first view for older posts). */
    public function thumbUrls(int $minutes = 60): array
    {
        $thumbs = $this->photo_thumbs ?? [];

        return collect($this->photos ?? [])->keys()->map(fn ($i) => \App\Support\MediaUrl::make('media.postThumb', ['post' => $this->id, 'index' => $i], $thumbs[$i] ?? null, $minutes))->values()->all();
    }
}
