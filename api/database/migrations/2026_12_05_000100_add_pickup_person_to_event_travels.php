<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/** Who from the transport team picks a delegate up, and how (bike, car, at which gate…). */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('event_travel', function (Blueprint $table) {
            $table->foreignId('pickup_by_user_id')->nullable()->after('vehicle_id')->constrained('users')->nullOnDelete();
            $table->string('pickup_note', 200)->nullable()->after('pickup_by_user_id');
        });
    }

    public function down(): void
    {
        Schema::table('event_travel', function (Blueprint $table) {
            $table->dropConstrainedForeignId('pickup_by_user_id');
            $table->dropColumn('pickup_note');
        });
    }
};
