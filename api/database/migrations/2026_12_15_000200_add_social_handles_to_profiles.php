<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/** Instagram and Facebook on a member's profile, shown as buttons. */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('member_profiles', function (Blueprint $t) {
            $t->string('instagram', 40)->nullable();
            $t->string('facebook', 100)->nullable();
        });
    }

    public function down(): void
    {
        Schema::table('member_profiles', fn (Blueprint $t) => $t->dropColumn(['instagram', 'facebook']));
    }
};
