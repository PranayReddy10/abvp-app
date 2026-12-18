<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        // One row per ad, person and day: how often they saw it and tapped it.
        // Used for the "no more than N times a day" limit and for insights in admin.
        Schema::create('ad_views', function (Blueprint $t) {
            $t->id();
            $t->foreignId('ad_id')->constrained('ads')->cascadeOnDelete();
            $t->foreignId('user_id')->constrained('users')->cascadeOnDelete();
            $t->date('day');
            $t->string('state', 80)->nullable();
            $t->string('platform', 12)->nullable();
            $t->unsignedInteger('views')->default(0);
            $t->unsignedInteger('clicks')->default(0);
            $t->unique(['ad_id', 'user_id', 'day']);
            $t->index(['day', 'ad_id']);
            $t->index(['user_id', 'day']);
        });

        // Google AdMob (and networks it mediates) shown in the app, per day.
        Schema::create('ad_network_days', function (Blueprint $t) {
            $t->id();
            $t->date('day');
            $t->string('placement', 10);
            $t->string('platform', 12);
            $t->unsignedInteger('impressions')->default(0);
            $t->unsignedInteger('clicks')->default(0);
            $t->unique(['day', 'placement', 'platform']);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('ad_network_days');
        Schema::dropIfExists('ad_views');
    }
};
