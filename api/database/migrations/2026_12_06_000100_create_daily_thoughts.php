<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/** Thought for today, set by an admin for a date. Days without one show the app's own thought. */
return new class extends Migration
{
    public function up(): void
    {
        Schema::create('daily_thoughts', function (Blueprint $t) {
            $t->id();
            $t->date('on_date')->unique();
            $t->string('text', 500);
            $t->string('by', 120)->nullable();
            $t->foreignId('created_by')->nullable()->constrained('users')->nullOnDelete();
            $t->timestamps();
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('daily_thoughts');
    }
};
