<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        Schema::table('events', function (Blueprint $t) {
            // Admin switch: open the guide first when the app starts near the event (delegates only).
            $t->boolean('guide_open_first')->default(true)->after('return_form_open');
        });
    }

    public function down(): void
    {
        Schema::table('events', fn (Blueprint $t) => $t->dropColumn('guide_open_first'));
    }
};
