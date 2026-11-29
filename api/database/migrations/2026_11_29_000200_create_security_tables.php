<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/** Sign-in history (with IP), daily activity, blocked IPs and an IP → place cache. */
return new class extends Migration
{
    public function up(): void
    {
        if (! Schema::hasTable('login_events')) {
            Schema::create('login_events', function (Blueprint $t) {
                $t->id();
                $t->foreignId('user_id')->nullable()->index();
                $t->string('login', 40)->nullable(); // masked mobile or email that was tried
                $t->string('method', 20);            // password, sms_code, google, signup
                $t->boolean('success')->default(true);
                $t->string('reason', 40)->nullable(); // why it failed
                $t->string('ip', 45)->nullable()->index();
                $t->string('platform', 10)->nullable(); // app, website, admin
                $t->string('device', 60)->nullable();
                $t->string('user_agent', 255)->nullable();
                $t->timestamp('created_at')->useCurrent()->index();
            });
        }
        if (! Schema::hasTable('user_active_days')) {
            Schema::create('user_active_days', function (Blueprint $t) {
                $t->foreignId('user_id');
                $t->date('day')->index();
                $t->primary(['user_id', 'day']);
            });
        }
        if (! Schema::hasTable('blocked_ips')) {
            Schema::create('blocked_ips', function (Blueprint $t) {
                $t->id();
                $t->string('ip', 45)->unique();
                $t->string('reason', 200)->nullable();
                $t->timestamp('expires_at')->nullable();
                $t->foreignId('created_by')->nullable();
                $t->timestamps();
            });
        }
        if (! Schema::hasTable('ip_locations')) {
            Schema::create('ip_locations', function (Blueprint $t) {
                $t->string('ip', 45)->primary();
                $t->string('country', 60)->nullable();
                $t->string('region', 80)->nullable();
                $t->string('city', 80)->nullable();
                $t->string('isp', 120)->nullable();
                $t->timestamp('looked_up_at')->nullable();
            });
        }
        Schema::table('users', function (Blueprint $t) {
            if (! Schema::hasColumn('users', 'last_seen_at')) {
                $t->timestamp('last_seen_at')->nullable()->index();
            }
            if (! Schema::hasColumn('users', 'last_ip')) {
                $t->string('last_ip', 45)->nullable();
            }
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('login_events');
        Schema::dropIfExists('user_active_days');
        Schema::dropIfExists('blocked_ips');
        Schema::dropIfExists('ip_locations');
        Schema::table('users', function (Blueprint $t) {
            $t->dropColumn(['last_seen_at', 'last_ip']);
        });
    }
};
