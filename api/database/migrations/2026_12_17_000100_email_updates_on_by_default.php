<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * "Email me updates" is on for everyone who signs up from now on, until they switch it off.
 * Existing members keep whatever they have today.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('users', fn (Blueprint $t) => $t->boolean('email_updates')->default(true)->change());
    }

    public function down(): void
    {
        Schema::table('users', fn (Blueprint $t) => $t->boolean('email_updates')->default(false)->change());
    }
};
