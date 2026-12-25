<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;
use Illuminate\Database\Eloquent\Relations\HasMany;

class MealSession extends Model
{
    protected $table = 'meal_sessions';

    protected $fillable = ['event_id', 'name', 'starts_at', 'ends_at', 'location', 'guide_item_id', 'menu'];

    protected function casts(): array
    {
        return ['starts_at' => 'datetime', 'ends_at' => 'datetime', 'menu' => 'array'];
    }

    /** Dishes typed one per line (or a list) → a clean list, or null when empty. */
    public static function cleanMenu(mixed $menu): ?array
    {
        $lines = is_array($menu) ? $menu : preg_split('/\r\n|\r|\n/', (string) $menu);
        $items = array_values(array_filter(array_map(fn ($l) => mb_substr(trim((string) $l, " \t-•*,"), 0, 80), $lines ?: []), fn ($l) => $l !== ''));

        return $items ? array_slice($items, 0, 30) : null;
    }

    /** As shown in the guide's Food menu. */
    public function forGuide(): array
    {
        return [
            'id' => $this->id, 'name' => $this->name,
            'starts_at' => $this->starts_at->toIso8601String(), 'ends_at' => $this->ends_at->toIso8601String(),
            'place' => $this->place?->title ?? $this->location, 'place_id' => $this->guide_item_id,
            'menu' => $this->menu ?? [],
        ];
    }

    public function user(): BelongsTo
    {
        return $this->belongsTo(User::class);
    }

    public function event(): BelongsTo
    {
        return $this->belongsTo(Event::class);
    }

    /** The guide's Food page for the place this meal is served at. */
    public function place(): BelongsTo
    {
        return $this->belongsTo(GuideItem::class, 'guide_item_id');
    }

    public function servings(): HasMany
    {
        return $this->hasMany(MealServing::class);
    }
}
