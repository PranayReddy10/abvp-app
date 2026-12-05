<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/** Sign in with Apple (iPhone app): the Apple account linked to a member, like Google. */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('users', function (Blueprint $t) {
            $t->string('apple_id', 64)->nullable()->unique()->after('google_email');
            $t->string('apple_email', 190)->nullable()->after('apple_id');
        });
    }

    public function down(): void
    {
        Schema::table('users', fn (Blueprint $t) => $t->dropColumn(['apple_id', 'apple_email']));
    }
};
