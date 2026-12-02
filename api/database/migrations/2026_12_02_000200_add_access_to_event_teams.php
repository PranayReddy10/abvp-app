<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * What a ghat or department's volunteers may see without the admin panel, e.g. the Transport
 * department sees who arrives by train and when: ["arrivals"], ["delegates"], or both.
 */
return new class extends Migration
{
    public function up(): void
    {
        if (! Schema::hasColumn('event_teams', 'access')) {
            Schema::table('event_teams', fn (Blueprint $t) => $t->json('access')->nullable());
        }
    }

    public function down(): void
    {
        if (Schema::hasColumn('event_teams', 'access')) {
            Schema::table('event_teams', fn (Blueprint $t) => $t->dropColumn('access'));
        }
    }
};
