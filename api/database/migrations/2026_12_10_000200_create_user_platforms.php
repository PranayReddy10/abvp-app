<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/** Where each person uses ABVP Connect (android, ios, website, admin, or app for older app versions) and when last. */
return new class extends Migration
{
    public function up(): void
    {
        Schema::create('user_platforms', function (Blueprint $t) {
            $t->foreignId('user_id')->constrained('users')->cascadeOnDelete();
            $t->string('platform', 10);
            $t->timestamp('first_seen_at')->nullable();
            $t->timestamp('last_seen_at')->nullable()->index();
            $t->primary(['user_id', 'platform']);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('user_platforms');
    }
};
