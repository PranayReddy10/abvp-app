<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/** An optional picture on an ABVP Connect update (a poster, a screenshot of the new version). */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('chat_announcements', function (Blueprint $t) {
            $t->string('image_path', 300)->nullable()->after('link_label');
        });
    }

    public function down(): void
    {
        Schema::table('chat_announcements', fn (Blueprint $t) => $t->dropColumn('image_path'));
    }
};
