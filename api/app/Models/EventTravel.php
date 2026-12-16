<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;
use Illuminate\Database\Eloquent\Relations\HasMany;

class EventTravel extends Model
{
    protected $table = 'event_travel';

    protected $fillable = ['event_id', 'user_id', 'mode', 'reference', 'arriving_at', 'arrival_point', 'departing_at', 'needs_pickup', 'needs_stay', 'vehicle_id', 'pickup_by_user_id', 'pickup_note', 'pickup_status', 'picked_up_at', 'notes',
        'return_at', 'return_mode', 'return_reference', 'return_point', 'needs_drop', 'drop_status', 'dropped_at', 'return_notes', 'return_submitted_at'];

    protected function casts(): array
    {
        return ['arriving_at' => 'datetime', 'departing_at' => 'datetime', 'picked_up_at' => 'datetime', 'needs_pickup' => 'boolean', 'needs_stay' => 'boolean',
            'return_at' => 'datetime', 'dropped_at' => 'datetime', 'return_submitted_at' => 'datetime', 'needs_drop' => 'boolean'];
    }

    public function user(): BelongsTo
    {
        return $this->belongsTo(User::class);
    }

    public function event(): BelongsTo
    {
        return $this->belongsTo(Event::class);
    }

    public function pickupBy(): BelongsTo
    {
        return $this->belongsTo(User::class, 'pickup_by_user_id');
    }

    public function vehicle(): BelongsTo
    {
        return $this->belongsTo(EventVehicle::class, 'vehicle_id');
    }
}
