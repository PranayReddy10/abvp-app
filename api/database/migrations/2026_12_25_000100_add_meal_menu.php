<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        Schema::table('meal_sessions', function (Blueprint $t) {
            // What is served: one dish per entry ("Idli", "Sambar"…), shown in the guide's Food menu.
            $t->json('menu')->nullable();
        });
    }

    public function down(): void
    {
        Schema::table('meal_sessions', fn (Blueprint $t) => $t->dropColumn('menu'));
    }
};
