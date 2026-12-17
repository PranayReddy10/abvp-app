<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/** Emails an admin sends to chosen members or typed addresses (Email → Send an email). */
return new class extends Migration
{
    public function up(): void
    {
        Schema::create('direct_emails', function (Blueprint $t) {
            $t->id();
            $t->string('to_email', 190);
            $t->foreignId('user_id')->nullable()->constrained()->nullOnDelete();
            $t->string('subject', 150);
            $t->text('body');
            $t->string('button_label', 40)->nullable();
            $t->string('button_url', 500)->nullable();
            $t->string('status', 12); // sent, failed
            $t->string('error', 200)->nullable();
            $t->foreignId('sent_by')->nullable()->constrained('users')->nullOnDelete();
            $t->timestamps();
            $t->index(['sent_by', 'id']);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('direct_emails');
    }
};
