<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        Schema::create('ads', function (Blueprint $t) {
            $t->id();
            $t->string('advertiser', 120);           // shown as the "author" of the sponsored post
            $t->text('body')->nullable();            // the post text
            $t->string('media_type', 10)->default('none'); // none | image | video
            $t->string('media_path')->nullable();
            $t->string('link_url', 500)->nullable();
            $t->string('cta_label', 40)->nullable(); // button text: Learn more, Register…
            $t->string('placement', 10)->default('both'); // feed | reels | both
            $t->boolean('is_active')->default(true);
            $t->timestamp('starts_at')->nullable();
            $t->timestamp('ends_at')->nullable();
            $t->unsignedBigInteger('impressions')->default(0);
            $t->unsignedBigInteger('clicks')->default(0);
            $t->foreignId('created_by')->nullable()->constrained('users')->nullOnDelete();
            $t->timestamps();
            $t->index(['is_active', 'placement']);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('ads');
    }
};
