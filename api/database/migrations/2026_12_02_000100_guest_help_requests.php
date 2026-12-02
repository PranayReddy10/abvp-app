<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * Help without signing in: a guest leaves name, phone (and email), and follows the ticket with a
 * private link. Their messages have no user account behind them.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('help_requests', function (Blueprint $t) {
            $t->foreignId('raised_by')->nullable()->change();
            if (! Schema::hasColumn('help_requests', 'guest_name')) {
                $t->string('guest_name', 100)->nullable();
                $t->string('guest_mobile', 20)->nullable();
                $t->string('guest_email', 190)->nullable();
                $t->string('guest_token', 64)->nullable()->unique();
            }
        });
        Schema::table('help_replies', function (Blueprint $t) {
            $t->foreignId('user_id')->nullable()->change();
        });
    }

    public function down(): void
    {
        Schema::table('help_requests', function (Blueprint $t) {
            if (Schema::hasColumn('help_requests', 'guest_name')) {
                $t->dropUnique(['guest_token']);
                $t->dropColumn(['guest_name', 'guest_mobile', 'guest_email', 'guest_token']);
            }
        });
    }
};
