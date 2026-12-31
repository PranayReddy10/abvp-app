<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/** Saved posts: a private bookmark list for each member. */
return new class extends Migration
{
    public function up(): void
    {
        Schema::create('post_saves', function (Blueprint $t) {
            $t->foreignId('post_id')->constrained('posts')->cascadeOnDelete();
            $t->foreignId('user_id')->constrained('users')->cascadeOnDelete();
            $t->timestamp('created_at')->nullable();
            $t->primary(['post_id', 'user_id']);
            $t->index(['user_id', 'created_at']);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('post_saves');
    }
};
