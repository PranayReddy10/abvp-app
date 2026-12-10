<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    /** Reel views: each person counts once per post. */
    public function up(): void
    {
        Schema::table('posts', function (Blueprint $t) {
            $t->unsignedInteger('views_count')->default(0);
        });
        Schema::create('post_views', function (Blueprint $t) {
            $t->foreignId('post_id')->constrained()->cascadeOnDelete();
            $t->foreignId('user_id')->constrained()->cascadeOnDelete();
            $t->timestamp('created_at')->nullable();
            $t->primary(['post_id', 'user_id']);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('post_views');
        Schema::table('posts', function (Blueprint $t) {
            $t->dropColumn('views_count');
        });
    }
};
