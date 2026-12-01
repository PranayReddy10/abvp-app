<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/** Sessions get a real start and end time and the people addressing them, for the day-wise schedule. */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('guide_items', function (Blueprint $t) {
            if (! Schema::hasColumn('guide_items', 'starts_at')) {
                $t->dateTime('starts_at')->nullable()->after('timings');
            }
            if (! Schema::hasColumn('guide_items', 'ends_at')) {
                $t->dateTime('ends_at')->nullable()->after('starts_at');
            }
            if (! Schema::hasColumn('guide_items', 'speakers')) {
                $t->json('speakers')->nullable()->after('ends_at'); // [{name, role}]
            }
        });
    }

    public function down(): void
    {
        Schema::table('guide_items', function (Blueprint $t) {
            foreach (['starts_at', 'ends_at', 'speakers'] as $c) {
                if (Schema::hasColumn('guide_items', $c)) {
                    $t->dropColumn($c);
                }
            }
        });
    }
};
