<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/** Members ask for a missing or wrong dayitva; an admin approves or rejects it. */
return new class extends Migration
{
    public function up(): void
    {
        Schema::create('sangathan_requests', function (Blueprint $t) {
            $t->id();
            $t->foreignId('user_id')->constrained()->cascadeOnDelete(); // who asked
            $t->foreignId('subject_user_id')->nullable()->constrained('users')->cascadeOnDelete(); // for whom
            $t->string('kind', 12); // add | remove | correction
            $t->foreignId('org_unit_id')->nullable()->constrained('org_units')->nullOnDelete();
            $t->foreignId('post_id')->nullable()->constrained('sangathan_posts')->nullOnDelete();
            $t->foreignId('team_id')->nullable()->constrained('sangathan_teams')->nullOnDelete();
            $t->string('team_role', 10)->nullable();
            $t->foreignId('sangathan_member_id')->nullable()->constrained('sangathan_members')->nullOnDelete();
            $t->string('summary', 200)->nullable(); // what it was, kept even if the dayitva is later removed
            $t->string('note', 500)->nullable();
            $t->string('status', 10)->default('pending')->index(); // pending | approved | rejected
            $t->string('admin_note', 500)->nullable();
            $t->foreignId('reviewed_by')->nullable()->constrained('users')->nullOnDelete();
            $t->timestamp('reviewed_at')->nullable();
            $t->string('term', 12);
            $t->timestamps();
            $t->index(['user_id', 'status']);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('sangathan_requests');
    }
};
