<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/** Community posts can carry a video: an uploaded clip or a YouTube / web link. */
return new class extends Migration
{
    public function up(): void
    {
        if (! Schema::hasColumn('posts', 'videos')) {
            Schema::table('posts', fn (Blueprint $t) => $t->json('videos')->nullable()->after('photos'));
        }
    }

    public function down(): void
    {
        if (Schema::hasColumn('posts', 'videos')) {
            Schema::table('posts', fn (Blueprint $t) => $t->dropColumn('videos'));
        }
    }
};
