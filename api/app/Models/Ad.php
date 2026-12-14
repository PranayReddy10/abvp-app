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
        'placement', 'is_active', 'starts_at', 'ends_at', 'created_by',
    ];

    protected $casts = [
        'is_active' => 'boolean',
        'starts_at' => 'datetime',
        'ends_at' => 'datetime',
        'impressions' => 'integer',
        'clicks' => 'integer',
    ];

    /** Active and inside its dates right now. */
    public function scopeLive(Builder $q): Builder
    {
        return $q->where('is_active', true)
            ->where(fn ($q) => $q->whereNull('starts_at')->orWhere('starts_at', '<=', now()))
            ->where(fn ($q) => $q->whereNull('ends_at')->orWhere('ends_at', '>', now()));
    }

    public function isLive(): bool
    {
        return $this->is_active
            && (! $this->starts_at || $this->starts_at->lte(now()))
            && (! $this->ends_at || $this->ends_at->gt(now()));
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
