<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/** Phones that receive push notifications (Firebase Cloud Messaging tokens). */
return new class extends Migration
{
    public function up(): void
    {
        if (! Schema::hasTable('device_tokens')) {
            Schema::create('device_tokens', function (Blueprint $t) {
                $t->id();
                $t->foreignId('user_id')->constrained()->cascadeOnDelete();
                $t->string('token', 512)->unique();
                $t->string('platform', 12)->default('android'); // android | ios | web
                $t->timestamp('last_used_at')->nullable();
                $t->timestamps();
                $t->index('user_id');
            });
        }
    }

    public function down(): void
    {
        Schema::dropIfExists('device_tokens');
    }
};
