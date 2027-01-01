<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * One-to-one text chat between members (like Instagram direct messages, no calls).
 * Message text is stored encrypted with the app key; only the two people in a chat can read it.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::create('chats', function (Blueprint $t) {
            $t->id();
            // The two people, lower user id first, so each pair has exactly one chat.
            $t->foreignId('user_a_id')->constrained('users')->cascadeOnDelete();
            $t->foreignId('user_b_id')->constrained('users')->cascadeOnDelete();
            $t->unsignedBigInteger('last_message_id')->nullable();
            $t->timestamp('last_message_at')->nullable()->index();
            $t->timestamps();
            $t->unique(['user_a_id', 'user_b_id']);
        });

        Schema::create('chat_members', function (Blueprint $t) {
            $t->foreignId('chat_id')->constrained()->cascadeOnDelete();
            $t->foreignId('user_id')->constrained()->cascadeOnDelete();
            // Null for the person who received a message request they haven't accepted yet.
            $t->timestamp('accepted_at')->nullable();
            $t->unsignedBigInteger('last_read_id')->default(0);
            // "Delete chat" for me: messages up to this id are hidden for me only.
            $t->unsignedBigInteger('cleared_before_id')->default(0);
            $t->timestamp('hidden_at')->nullable();
            $t->boolean('muted')->default(false);
            $t->primary(['chat_id', 'user_id']);
            $t->index('user_id');
        });

        Schema::create('chat_messages', function (Blueprint $t) {
            $t->id();
            $t->foreignId('chat_id')->constrained()->cascadeOnDelete();
            $t->foreignId('sender_id')->constrained('users')->cascadeOnDelete();
            $t->text('body')->nullable();              // encrypted
            $t->foreignId('post_id')->nullable()->constrained()->nullOnDelete();
            $t->foreignId('shared_user_id')->nullable()->constrained('users')->nullOnDelete();
            $t->unsignedBigInteger('reply_to_id')->nullable();
            $t->timestamp('deleted_at')->nullable();   // deleted for everyone
            $t->timestamp('created_at')->nullable();
            $t->index(['chat_id', 'id']);
        });

        Schema::create('chat_reports', function (Blueprint $t) {
            $t->id();
            $t->foreignId('message_id')->constrained('chat_messages')->cascadeOnDelete();
            $t->foreignId('chat_id')->constrained()->cascadeOnDelete();
            $t->foreignId('reporter_id')->constrained('users')->cascadeOnDelete();
            $t->string('reason', 20);
            $t->string('note', 300)->nullable();
            $t->timestamp('reviewed_at')->nullable();
            $t->foreignId('reviewed_by')->nullable()->constrained('users')->nullOnDelete();
            $t->timestamp('created_at')->nullable();
            $t->unique(['message_id', 'reporter_id']);
            $t->index('reviewed_at');
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('chat_reports');
        Schema::dropIfExists('chat_messages');
        Schema::dropIfExists('chat_members');
        Schema::dropIfExists('chats');
    }
};
