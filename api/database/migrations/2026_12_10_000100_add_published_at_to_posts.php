<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

/**
 * When a post went live. Posts that waited for approval go live when an admin approves
 * them, so they appear at the top of the feed then – not where they were written.
 * feed_seq is the same moment as a sortable number (milliseconds × 1000 + id), used for paging.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('posts', function (Blueprint $t) {
            $t->timestamp('published_at')->nullable()->after('created_at');
            $t->unsignedBigInteger('feed_seq')->nullable()->index()->after('published_at');
        });
        DB::table('posts')->select('id', 'created_at')->orderBy('id')->chunkById(500, function ($rows) {
            foreach ($rows as $r) {
                $at = $r->created_at ? \Illuminate\Support\Carbon::parse($r->created_at) : now();
                DB::table('posts')->where('id', $r->id)->update([
                    'published_at' => $at,
                    'feed_seq' => $at->getTimestampMs() * 1000 + $r->id % 1000,
                ]);
            }
        });
    }

    public function down(): void
    {
        Schema::table('posts', function (Blueprint $t) {
            $t->dropIndex(['feed_seq']);
            $t->dropColumn(['published_at', 'feed_seq']);
        });
    }
};
