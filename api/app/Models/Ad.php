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
    ];

    /** Active, not completed, inside its dates and under its view limit right now. */
    public function scopeLive(Builder $q): Builder
    {
        return $q->where('is_active', true)
            ->whereNull('completed_at')
            ->where(fn ($q) => $q->whereNull('starts_at')->orWhere('starts_at', '<=', now()))
            ->where(fn ($q) => $q->whereNull('ends_at')->orWhere('ends_at', '>', now()))
            ->where(fn ($q) => $q->whereNull('max_views')->orWhereColumn('impressions', '<', 'max_views'));
    }

    public function isLive(): bool
    {
        return $this->status() === 'showing';
    }

    /** completed · views_reached · ended · paused · scheduled · showing */
    public function status(): string
    {
        return match (true) {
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

    /** What the app and website receive. */
    public function present(): array
    {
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
}
