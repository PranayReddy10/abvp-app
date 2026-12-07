<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;
use Illuminate\Database\Eloquent\Relations\HasMany;

class GuideItem extends Model
{
    protected $fillable = ['event_id', 'stay_id', 'kind', 'variant', 'title', 'subtitle', 'region', 'regions', 'description', 'location', 'landmark', 'color', 'timings', 'starts_at', 'ends_at', 'speakers', 'tags', 'steps', 'map_url', 'lat', 'lng', 'distance_km', 'travel_time', 'photos', 'videos', 'sort', 'map_x', 'map_y'];

    protected function casts(): array
    {
        return ['starts_at' => 'datetime', 'ends_at' => 'datetime', 'speakers' => 'array', 'tags' => 'array', 'steps' => 'array', 'photos' => 'array', 'videos' => 'array', 'regions' => 'array', 'lat' => 'float', 'lng' => 'float', 'distance_km' => 'float', 'map_x' => 'float', 'map_y' => 'float'];
    }

    public function event(): BelongsTo
    {
        return $this->belongsTo(Event::class);
    }

    /** For Accommodation: the hostel under Logistics → Stay that this page is for. */
    public function stay(): BelongsTo
    {
        return $this->belongsTo(EventStay::class, 'stay_id');
    }

    public function contacts(): HasMany
    {
        return $this->hasMany(GuideContact::class)->orderByDesc('is_lead')->orderBy('sort');
    }
}
