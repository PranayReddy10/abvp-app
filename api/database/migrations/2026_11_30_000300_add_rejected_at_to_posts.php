<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/** Posts an admin did not approve, so the author sees "Not approved" with the reason. */
return new class extends Migration
{
    public function up(): void
    {
        if (! Schema::hasColumn('posts', 'rejected_at')) {
            Schema::table('posts', fn (Blueprint $t) => $t->timestamp('rejected_at')->nullable()->after('hidden_reason'));
        }
    }

    public function down(): void
    {
        if (Schema::hasColumn('posts', 'rejected_at')) {
            Schema::table('posts', fn (Blueprint $t) => $t->dropColumn('rejected_at'));
        }
    }
};
