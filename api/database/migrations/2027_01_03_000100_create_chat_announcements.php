<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * The official "ABVP Connect" chat: one-way messages from the admin panel to every member
 * (like WhatsApp's update channel). Members can read and open links but cannot reply.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::create('chat_announcements', function (Blueprint $t) {
            $t->id();
            $t->text('body');
            $t->string('link_url', 500)->nullable();
            $t->string('link_label', 40)->nullable();
            $t->foreignId('sent_by')->nullable()->constrained('users')->nullOnDelete();
            $t->boolean('notified')->default(false);
            $t->unsignedInteger('pushed')->default(0);
            $t->timestamps();
        });

        // How far each member has read the official chat.
        Schema::table('users', function (Blueprint $t) {
            $t->unsignedBigInteger('official_read_id')->default(0);
        });
    }

    public function down(): void
    {
        Schema::table('users', fn (Blueprint $t) => $t->dropColumn('official_read_id'));
        Schema::dropIfExists('chat_announcements');
    }
};
