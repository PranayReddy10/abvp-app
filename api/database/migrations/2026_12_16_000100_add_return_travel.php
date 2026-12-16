<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        Schema::table('events', function (Blueprint $t) {
            $t->boolean('return_form_open')->default(false)->after('delegate_registration_open');
        });
        Schema::table('event_travel', function (Blueprint $t) {
            $t->dateTime('return_at')->nullable();
            $t->string('return_mode', 12)->nullable();
            $t->string('return_reference', 60)->nullable();
            $t->string('return_point', 120)->nullable();
            $t->boolean('needs_drop')->default(false);
            $t->string('drop_status', 12)->default('none'); // none | dropped
            $t->timestamp('dropped_at')->nullable();
            $t->string('return_notes', 300)->nullable();
            $t->timestamp('return_submitted_at')->nullable();
            $t->index(['event_id', 'return_at']);
        });
    }

    public function down(): void
    {
        Schema::table('event_travel', function (Blueprint $t) {
            $t->dropIndex(['event_id', 'return_at']);
            $t->dropColumn(['return_at', 'return_mode', 'return_reference', 'return_point', 'needs_drop', 'drop_status', 'dropped_at', 'return_notes', 'return_submitted_at']);
        });
        Schema::table('events', fn (Blueprint $t) => $t->dropColumn('return_form_open'));
    }
};
