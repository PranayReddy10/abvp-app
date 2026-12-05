<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/** Campus map: a drawing or aerial picture of the conference place, with guide places pinned on it. */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('events', function (Blueprint $t) {
            $t->string('campus_map_path')->nullable();
            $t->unsignedInteger('campus_map_w')->nullable();
            $t->unsignedInteger('campus_map_h')->nullable();
        });
        Schema::table('guide_items', function (Blueprint $t) {
            // Where the place sits on the campus map, as a percentage from the left and top.
            $t->decimal('map_x', 5, 2)->nullable();
            $t->decimal('map_y', 5, 2)->nullable();
        });
    }

    public function down(): void
    {
        Schema::table('guide_items', fn (Blueprint $t) => $t->dropColumn(['map_x', 'map_y']));
        Schema::table('events', fn (Blueprint $t) => $t->dropColumn(['campus_map_path', 'campus_map_w', 'campus_map_h']));
    }
};
