<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        Schema::table('broadcasts', function (Blueprint $t) {
            // A picture shown in the notification, and the page it opens when tapped.
            $t->string('image_path')->nullable();
            $t->string('link', 500)->nullable();
        });
    }

    public function down(): void
    {
        Schema::table('broadcasts', fn (Blueprint $t) => $t->dropColumn(['image_path', 'link']));
    }
};
