<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/** Exhibition items: a timeline milestone, a martyr, or a showcase stall. */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('guide_items', function (Blueprint $t) {
            $t->string('variant', 16)->nullable()->after('kind');
        });
    }

    public function down(): void
    {
        Schema::table('guide_items', function (Blueprint $t) {
            $t->dropColumn('variant');
        });
    }
};
