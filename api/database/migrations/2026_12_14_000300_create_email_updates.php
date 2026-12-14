<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        Schema::table('users', function (Blueprint $t) {
            // "Email me updates": off until the member switches it on.
            $t->boolean('email_updates')->default(false);
            $t->timestamp('email_updates_at')->nullable();
            $t->timestamp('welcome_emailed_at')->nullable();
        });
        // People who joined before this are not sent a welcome email.
        DB::table('users')->update(['welcome_emailed_at' => now()]);

        Schema::create('email_campaigns', function (Blueprint $t) {
            $t->id();
            $t->string('subject', 150);
            $t->text('body');
            $t->string('button_label', 40)->nullable();
            $t->string('button_url', 500)->nullable();
            $t->string('group', 30);
            $t->foreignId('org_unit_id')->nullable()->constrained('org_units')->nullOnDelete();
            $t->string('status', 20)->default('sending'); // sending, sent, cancelled
            $t->unsignedInteger('recipients')->default(0);
            $t->unsignedInteger('sent')->default(0);
            $t->unsignedInteger('failed')->default(0);
            $t->unsignedInteger('skipped')->default(0);
            $t->foreignId('sent_by')->nullable()->constrained('users')->nullOnDelete();
            $t->timestamp('finished_at')->nullable();
            $t->timestamps();
        });

        Schema::create('email_campaign_recipients', function (Blueprint $t) {
            $t->id();
            $t->foreignId('email_campaign_id')->constrained()->cascadeOnDelete();
            $t->foreignId('user_id')->constrained()->cascadeOnDelete();
            $t->string('status', 12)->default('pending'); // pending, sent, failed, skipped
            $t->string('error', 200)->nullable();
            $t->timestamp('sent_at')->nullable();
            $t->unique(['email_campaign_id', 'user_id']);
            $t->index(['email_campaign_id', 'status']);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('email_campaign_recipients');
        Schema::dropIfExists('email_campaigns');
        Schema::table('users', fn (Blueprint $t) => $t->dropColumn(['email_updates', 'email_updates_at', 'welcome_emailed_at']));
    }
};
