<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

/** Email verification for profiles: verified by a code, or already by Google / Apple. */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('users', function (Blueprint $t) {
            $t->timestamp('email_verified_at')->nullable()->after('email');
        });
        // Emails that came from Google or Apple are already proven.
        DB::table('users')->whereNotNull('email')
            ->where(fn ($q) => $q->whereColumn('email', 'google_email')->orWhereColumn('email', 'apple_email'))
            ->update(['email_verified_at' => now()]);
    }

    public function down(): void
    {
        Schema::table('users', fn (Blueprint $t) => $t->dropColumn('email_verified_at'));
    }
};
