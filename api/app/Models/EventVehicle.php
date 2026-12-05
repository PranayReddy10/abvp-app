<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;
use Illuminate\Database\Eloquent\Relations\HasMany;

class EventVehicle extends Model
{
    protected $table = 'event_vehicles';

    protected $fillable = ['event_id', 'name', 'vehicle_number', 'capacity', 'pickup_point', 'pickup_item_id', 'departs_at', 'driver_name', 'driver_phone', 'incharge_user_id'];

    /** The guide's Transport point the vehicle leaves from. */
    public function pickupItem(): BelongsTo
    {
        return $this->belongsTo(GuideItem::class, 'pickup_item_id');
    }

    /** The karyakarta looking after the vehicle (name and phone are kept in driver_name / driver_phone). */
    public function incharge(): BelongsTo
    {
        return $this->belongsTo(User::class, 'incharge_user_id');
    }

    /** @return array{vehicle_number: ?string, incharge_name: ?string, incharge_phone: ?string, incharge_member_id: ?string} */
    public function inchargeFields(): array
    {
        return ['vehicle_number' => $this->vehicle_number, 'incharge_name' => $this->driver_name, 'incharge_phone' => $this->driver_phone,
            'incharge_member_id' => $this->incharge?->profile?->member_id];
    }

    protected function casts(): array
    {
        return ['departs_at' => 'datetime'];
    }

    public function user(): BelongsTo
    {
        return $this->belongsTo(User::class);
    }

    public function event(): BelongsTo
    {
        return $this->belongsTo(Event::class);
    }

    public function passengers(): HasMany
    {
        return $this->hasMany(EventTravel::class, 'vehicle_id');
    }
}
