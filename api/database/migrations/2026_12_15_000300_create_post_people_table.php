<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        // People tagged in a post. A tag shows on the post and in the person's
        // "Tagged" tab only after they approve it.
        Schema::create('post_people', function (Blueprint $t) {
            $t->id();
            $t->foreignId('post_id')->constrained('posts')->cascadeOnDelete();
            $t->foreignId('user_id')->constrained('users')->cascadeOnDelete();
            $t->string('status', 10)->default('pending'); // pending | approved
            $t->boolean('notified')->default(false);
            $t->timestamps();
            $t->unique(['post_id', 'user_id']);
            $t->index(['user_id', 'status']);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('post_people');
    }
};
