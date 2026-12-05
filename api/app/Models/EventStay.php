<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;
use Illuminate\Database\Eloquent\Relations\HasMany;
use Illuminate\Database\Eloquent\Relations\HasOne;

class EventStay extends Model
{
    protected $table = 'event_stays';

    protected $fillable = ['event_id', 'name', 'address', 'map_url', 'for_gender', 'prants'];

    protected function casts(): array
    {
        return ['prants' => 'array'];
    }

    public function user(): BelongsTo
    {
        return $this->belongsTo(User::class);
    }

    public function event(): BelongsTo
    {
        return $this->belongsTo(Event::class);
    }

    /** The hostel's page in the conference guide (Accommodation). */
    public function guideItem(): HasOne
    {
        return $this->hasOne(GuideItem::class, 'stay_id');
    }

    /**
     * Added once under Logistics → Stay, the hostel also gets its Accommodation page in the guide.
     * The prants are chosen here too. Organisers then add the Pramukh, photos and map there. Renaming keeps both in step.
     */
    protected static function booted(): void
    {
        static::created(function (EventStay $s) {
            GuideItem::create([
                'event_id' => $s->event_id, 'stay_id' => $s->id, 'kind' => 'stay', 'title' => $s->name,
                'location' => $s->address, 'map_url' => $s->map_url,
                'region' => $s->prants[0] ?? null, 'regions' => $s->prants ?: null,
                'sort' => (int) GuideItem::where('event_id', $s->event_id)->where('kind', 'stay')->max('sort') + 1,
            ]);
        });
        static::updated(function (EventStay $s) {
            if ($s->wasChanged('prants')) {
                $s->guideItem?->update(['region' => $s->prants[0] ?? null, 'regions' => $s->prants ?: null]);
            }
            $s->guideItem?->update(array_filter([
                'title' => $s->wasChanged('name') ? $s->name : null,
                'location' => $s->wasChanged('address') ? $s->address : null,
                'map_url' => $s->wasChanged('map_url') ? $s->map_url : null,
            ], fn ($v) => $v !== null));
        });
        static::deleting(function (EventStay $s) {
            // The guide page goes with the hostel (database cascade); remove its photos too.
            $disk = \Illuminate\Support\Facades\Storage::disk(config('abvp.media_disk'));
            foreach ($s->guideItem?->photos ?? [] as $path) {
                $disk->delete($path);
            }
        });
    }

    public function rooms(): HasMany
    {
        return $this->hasMany(EventRoom::class, 'stay_id')->orderBy('id');
    }
}
