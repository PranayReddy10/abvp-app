<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        if (! Schema::hasColumn('posts', 'photo_thumbs')) {
            Schema::table('posts', function (Blueprint $t) {
                // Feed-size copies of `photos`, same order. Made at upload, or on first view for older posts.
                $t->json('photo_thumbs')->nullable()->after('photos');
            });
        }
    }

    public function down(): void
    {
        if (Schema::hasColumn('posts', 'photo_thumbs')) {
            Schema::table('posts', fn (Blueprint $t) => $t->dropColumn('photo_thumbs'));
        }
    }
};
