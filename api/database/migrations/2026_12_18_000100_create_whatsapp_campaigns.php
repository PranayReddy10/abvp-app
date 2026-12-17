<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * WhatsApp messages: an approved Meta template sent from the admin panel to a group of members,
 * to members picked by name or to numbers pasted from a sheet. Sent in batches every minute;
 * Meta's delivery reports (webhook) move each message to delivered, read or failed.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::create('whatsapp_campaigns', function (Blueprint $t) {
            $t->id();
            $t->string('template', 512);
            $t->string('language', 12);
            $t->string('category', 20)->nullable();
            $t->text('preview');                       // the body with the first person's values, for the history
            $t->json('values');                        // what each {{n}} is filled with, e.g. "{first_name}"
            $t->string('header_url', 500)->nullable(); // image, video or PDF for a media header
            $t->string('audience', 12);                // group, list
            $t->string('group', 30)->nullable();
            $t->foreignId('org_unit_id')->nullable()->constrained('org_units')->nullOnDelete();
            $t->string('status', 20)->default('sending'); // sending, sent, cancelled
            $t->unsignedInteger('recipients')->default(0);
            $t->unsignedInteger('sent')->default(0);
            $t->unsignedInteger('delivered')->default(0);
            $t->unsignedInteger('read')->default(0);
            $t->unsignedInteger('failed')->default(0);
            $t->unsignedInteger('skipped')->default(0);
            $t->string('last_error', 250)->nullable(); // why sending is paused (token, payment, Meta limit)
            $t->foreignId('sent_by')->nullable()->constrained('users')->nullOnDelete();
            $t->timestamp('finished_at')->nullable();
            $t->timestamps();
        });

        Schema::create('whatsapp_messages', function (Blueprint $t) {
            $t->id();
            $t->foreignId('whatsapp_campaign_id')->constrained()->cascadeOnDelete();
            $t->foreignId('user_id')->nullable()->constrained()->nullOnDelete();
            $t->string('mobile', 16);                  // +91XXXXXXXXXX
            $t->json('fields')->nullable();            // the sheet row's columns for this number
            $t->string('status', 12)->default('pending'); // pending, sent, delivered, read, failed, skipped
            $t->string('wamid', 191)->nullable()->index();
            $t->string('error', 250)->nullable();
            $t->timestamp('sent_at')->nullable();
            $t->timestamp('updated_at')->nullable();
            $t->unique(['whatsapp_campaign_id', 'mobile']);
            $t->index(['whatsapp_campaign_id', 'status']);
        });

        // Numbers that replied STOP: never sent WhatsApp announcements again.
        Schema::create('whatsapp_opt_outs', function (Blueprint $t) {
            $t->id();
            $t->string('mobile', 16)->unique();
            $t->timestamp('created_at')->nullable();
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('whatsapp_opt_outs');
        Schema::dropIfExists('whatsapp_messages');
        Schema::dropIfExists('whatsapp_campaigns');
    }
};
