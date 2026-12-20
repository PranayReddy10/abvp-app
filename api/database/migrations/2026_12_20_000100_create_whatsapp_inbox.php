<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * WhatsApp inbox: one chat per phone number that wrote to the ABVP Connect WhatsApp number, and
 * every message in it (theirs and the admins' replies). Photos, voice notes and files they send are
 * copied to private storage. Messages older than 90 days are deleted every night.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::create('whatsapp_chats', function (Blueprint $t) {
            $t->id();
            $t->string('mobile', 20)->unique();          // +91XXXXXXXXXX, or +<digits> for other countries
            $t->foreignId('user_id')->nullable()->constrained()->nullOnDelete(); // the member with this number
            $t->string('name', 120)->nullable();          // their WhatsApp profile name
            $t->string('last_preview', 200)->nullable();
            $t->timestamp('last_message_at')->nullable()->index();
            $t->timestamp('last_inbound_at')->nullable(); // free replies are allowed for 24 hours after this
            $t->unsignedInteger('unread')->default(0);
            $t->timestamps();
        });

        Schema::create('whatsapp_chat_messages', function (Blueprint $t) {
            $t->id();
            $t->foreignId('whatsapp_chat_id')->constrained()->cascadeOnDelete();
            $t->string('direction', 3);                   // in, out
            $t->string('type', 16);                       // text, image, video, audio, document, sticker, location, button, template, other
            $t->text('body')->nullable();                 // text, caption or the template as sent
            $t->string('media_id', 120)->nullable();      // Meta's ID, until the copy is saved
            $t->string('media_path', 300)->nullable();    // private copy in storage
            $t->string('media_mime', 100)->nullable();
            $t->string('media_name', 200)->nullable();
            $t->string('wamid', 191)->nullable()->index();
            $t->string('status', 12)->default('received'); // received, sent, delivered, read, failed
            $t->string('error', 250)->nullable();
            $t->foreignId('sent_by')->nullable()->constrained('users')->nullOnDelete();
            $t->timestamp('created_at')->nullable()->index();
            $t->timestamp('updated_at')->nullable();
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('whatsapp_chat_messages');
        Schema::dropIfExists('whatsapp_chats');
    }
};
