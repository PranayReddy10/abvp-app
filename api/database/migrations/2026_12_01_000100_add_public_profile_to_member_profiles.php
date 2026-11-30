<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/** Members choose whether people who are not signed in can see their profile and posts. */
return new class extends Migration
{
    public function up(): void
    {
        if (! Schema::hasColumn('member_profiles', 'public_profile')) {
            Schema::table('member_profiles', fn (Blueprint $t) => $t->boolean('public_profile')->default(true));
        }
    }

    public function down(): void
    {
        if (Schema::hasColumn('member_profiles', 'public_profile')) {
            Schema::table('member_profiles', fn (Blueprint $t) => $t->dropColumn('public_profile'));
        }
    }
};
