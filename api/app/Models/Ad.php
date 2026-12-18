<?php

namespace App\Models;

use App\Support\MediaUrl;
use Illuminate\Database\Eloquent\Builder;
use Illuminate\Database\Eloquent\Model;

/** A sponsored post shown between Community posts and reels. */
class Ad extends Model
{
    public const PLACEMENTS = ['feed', 'reels', 'both'];

    public const CTAS = ['Learn more', 'Register', 'Visit', 'Watch', 'Download', 'Call now', 'Donate', 'Apply now'];

    /** Extra button labels for admin ads that open a page in the app. */
    public const APP_CTAS = ['Advertise now', 'Promote now', 'Post now', 'Upload a reel', 'Watch reels', 'Watch live', 'Open', 'See events', 'Update profile'];

    /** True when the ad's button opens Promote (ads.abvpconnect.org) in the app. */
    public function opensPromote(): bool
    {
        $u = parse_url((string) $this->link_url);

        return in_array(strtolower($u['host'] ?? ''), ['abvpconnect.org', 'www.abvpconnect.org'], true)
            && str_starts_with(rtrim($u['path'] ?? '', '/'), '/promote');
    }

    protected $fillable = [
        'advertiser', 'body', 'media_type', 'media_path', 'link_url', 'cta_label',
        'placement', 'is_active', 'starts_at', 'ends_at', 'max_views', 'completed_at', 'created_by',
    ];

    protected $casts = [
        'is_active' => 'boolean',
        'starts_at' => 'datetime',
        'ends_at' => 'datetime',
        'completed_at' => 'datetime',
        'max_views' => 'integer',
        'impressions' => 'integer',
        'clicks' => 'integer',
        'audience_states' => 'array',
        'day_date' => 'date',
        'reviewed_at' => 'datetime',
        'paid_at' => 'datetime',
        'refunded_at' => 'datetime',
    ];

    public function owner(): \Illuminate\Database\Eloquent\Relations\BelongsTo
    {
        return $this->belongsTo(User::class, 'owner_id');
    }

    public function post(): \Illuminate\Database\Eloquent\Relations\BelongsTo
    {
        return $this->belongsTo(Post::class);
    }

    public function subject(): \Illuminate\Database\Eloquent\Relations\BelongsTo
    {
        return $this->belongsTo(User::class, 'subject_user_id');
    }

    /** Active, not completed, inside its dates and under its view limit right now. */
    public function scopeLive(Builder $q): Builder
    {
        return $q->where('is_active', true)
            ->whereNull('completed_at')
            // House ads, or paid promotions an admin approved.
            ->where(fn ($q) => $q->whereNull('review_status')->orWhere('review_status', 'approved'))
            ->where(fn ($q) => $q->whereNull('starts_at')->orWhere('starts_at', '<=', now()))
            ->where(fn ($q) => $q->whereNull('ends_at')->orWhere('ends_at', '>', now()))
            ->where(fn ($q) => $q->whereNull('max_views')->orWhereColumn('impressions', '<', 'max_views'));
    }

    public function isLive(): bool
    {
        return $this->status() === 'showing';
    }

    /** unpaid · in_review · rejected · completed · views_reached · ended · paused · scheduled · showing */
    public function status(): string
    {
        return match (true) {
            in_array($this->review_status, ['unpaid', 'in_review', 'rejected'], true) => $this->review_status,
            $this->completed_at !== null => 'completed',
            $this->max_views !== null && $this->impressions >= $this->max_views => 'views_reached',
            $this->ends_at !== null && $this->ends_at->lte(now()) => 'ended',
            ! $this->is_active => 'paused',
            $this->starts_at !== null && $this->starts_at->gt(now()) => 'scheduled',
            default => 'showing',
        };
    }

    public function mediaUrl(): ?string
    {
        if (! $this->media_path || $this->media_type === 'none') {
            return null;
        }

        return MediaUrl::make('media.ad', ['ad' => $this->id, 'v' => substr(sha1($this->media_path), 0, 8)], $this->media_path, 360);
    }

    /** What the app and website receive. Paid promotions are shown in the same shape as a sponsored post. */
    public function present(): array
    {
        if ($this->owner_id !== null) {
            return $this->presentPromotion();
        }

        return [
            'id' => $this->id,
            'advertiser' => $this->advertiser,
            'body' => $this->body,
            'media_type' => $this->media_type,
            'media_url' => $this->mediaUrl(),
            'link_url' => $this->link_url,
            'cta_label' => $this->cta_label,
            'placement' => $this->placement,
        ];
    }

    private function presentPromotion(): array
    {
        $web = rtrim((string) config('abvp.web_url', 'https://abvpconnect.org'), '/');
        $base = [
            'id' => $this->id,
            'kind' => $this->kind,
            'advertiser' => $this->advertiser,
            'body' => $this->body,
            'media_type' => $this->mediaUrl() ? $this->media_type : 'none',
            'media_url' => $this->mediaUrl(),
            'link_url' => $this->link_url,
            'cta_label' => $this->cta_label,
            'placement' => $this->placement,
        ];
        $person = fn (?User $u) => $u?->profile;
        $photo = fn ($p) => $p?->photo_path ? \App\Support\MediaUrl::make('media.photo', ['profile' => $p->id], $p->photo_path, 30) : null;
        $profileUrl = fn ($p) => $p?->username ? $web.'/@'.$p->username : ($p?->member_id ? $web.'/people/'.$p->member_id : $web);

        if ($this->kind === 'post' && $this->post) {
            $post = $this->post;
            $author = $person($post->author);
            $thumb = $post->thumbUrls()[0] ?? null;

            return [...$base,
                'advertiser' => $author?->full_name ?: 'ABVP Connect member',
                'body' => \Illuminate\Support\Str::limit((string) $post->body, 400),
                'media_type' => $thumb ? 'image' : 'none',
                'media_url' => $thumb,
                'link_url' => $web.'/community/post/'.$post->id,
                'cta_label' => $post->videos ? 'Watch' : 'View post',
                'post_id' => $post->id,
            ];
        }
        if ($this->kind === 'profile' && $this->subject) {
            $p = $person($this->subject);

            return [...$base,
                'advertiser' => $p?->full_name ?: 'ABVP Connect member',
                'body' => $this->body ?: ($p?->bio ?: 'Follow me on ABVP Connect.'),
                'media_type' => $photo($p) ? 'image' : 'none',
                'media_url' => $photo($p),
                'link_url' => $profileUrl($p),
                'cta_label' => 'View profile',
                'username' => $p?->username,
            ];
        }
        if ($this->kind === 'birthday') {
            $p = $person($this->subject);
            $media = $this->mediaUrl() ?? $photo($p);

            return [...$base,
                'advertiser' => '🎂 Birthday wishes',
                'media_type' => $media ? 'image' : 'none',
                'media_url' => $media,
                'link_url' => $p ? $profileUrl($p) : $this->link_url,
                'cta_label' => $p ? 'Send wishes' : $this->cta_label,
            ];
        }

        return $base;
    }
}
