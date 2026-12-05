<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Support\Facades\DB;

/**
 * The website's delegate form never asked about pickup, so everyone who registered there was saved
 * as "no pickup needed". Pickup is for everyone except people coming in their own vehicle.
 */
return new class extends Migration
{
    public function up(): void
    {
        DB::table('event_travel')->where('needs_pickup', false)->where('pickup_status', 'none')
            ->where(fn ($q) => $q->where('mode', '!=', 'own')->orWhereNull('mode'))
            ->update(['needs_pickup' => true]);
    }

    public function down(): void {}
};
