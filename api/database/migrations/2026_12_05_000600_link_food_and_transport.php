<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * Logistics ↔ guide: a meal is served at one of the guide's Food places, and a vehicle leaves from
 * one of its Transport points. A vehicle is looked after by a karyakarta (by member ID, or a name
 * and phone typed in); the old driver columns now hold that person's name and phone.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('meal_sessions', function (Blueprint $t) {
            $t->foreignId('guide_item_id')->nullable()->after('location')->constrained('guide_items')->nullOnDelete();
        });
        Schema::table('event_vehicles', function (Blueprint $t) {
            $t->string('vehicle_number', 20)->nullable()->after('name');
            $t->foreignId('pickup_item_id')->nullable()->after('pickup_point')->constrained('guide_items')->nullOnDelete();
            $t->foreignId('incharge_user_id')->nullable()->after('driver_phone')->constrained('users')->nullOnDelete();
        });
    }

    public function down(): void
    {
        Schema::table('event_vehicles', function (Blueprint $t) {
            $t->dropConstrainedForeignId('incharge_user_id');
            $t->dropConstrainedForeignId('pickup_item_id');
            $t->dropColumn('vehicle_number');
        });
        Schema::table('meal_sessions', fn (Blueprint $t) => $t->dropConstrainedForeignId('guide_item_id'));
    }
};
