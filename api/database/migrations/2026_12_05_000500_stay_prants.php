<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

/** A hostel can house delegates of several prants; they are chosen under Logistics → Stay. */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('event_stays', fn (Blueprint $t) => $t->json('prants')->nullable()->after('for_gender'));
        Schema::table('guide_items', fn (Blueprint $t) => $t->json('regions')->nullable()->after('region'));

        // Keep the prant already typed on linked Accommodation pages.
        foreach (DB::table('guide_items')->whereNotNull('stay_id')->whereNotNull('region')->get(['id', 'stay_id', 'region']) as $i) {
            $json = json_encode([$i->region]);
            DB::table('event_stays')->where('id', $i->stay_id)->update(['prants' => $json]);
            DB::table('guide_items')->where('id', $i->id)->update(['regions' => $json]);
        }
    }

    public function down(): void
    {
        Schema::table('guide_items', fn (Blueprint $t) => $t->dropColumn('regions'));
        Schema::table('event_stays', fn (Blueprint $t) => $t->dropColumn('prants'));
    }
};
