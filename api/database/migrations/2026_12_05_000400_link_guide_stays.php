<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

/**
 * A hostel is added once, under Logistics → Stay. Its Accommodation page in the guide is linked to
 * it (and made for it), so delegates see the same place they were given a bed in.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('guide_items', function (Blueprint $t) {
            $t->foreignId('stay_id')->nullable()->after('event_id')->constrained('event_stays')->cascadeOnDelete();
        });

        // Link the hostels already entered in both places (same name), and make a guide page for the rest.
        foreach (DB::table('event_stays')->orderBy('id')->get() as $s) {
            $match = DB::table('guide_items')->where('event_id', $s->event_id)->where('kind', 'stay')->whereNull('stay_id')
                ->whereRaw('lower(trim(title)) = ?', [mb_strtolower(trim($s->name))])->orderBy('id')->first();
            if ($match) {
                DB::table('guide_items')->where('id', $match->id)->update(['stay_id' => $s->id]);
                continue;
            }
            DB::table('guide_items')->insert([
                'event_id' => $s->event_id, 'stay_id' => $s->id, 'kind' => 'stay', 'title' => $s->name,
                'location' => $s->address, 'map_url' => $s->map_url,
                'sort' => (int) DB::table('guide_items')->where('event_id', $s->event_id)->where('kind', 'stay')->max('sort') + 1,
                'created_at' => now(), 'updated_at' => now(),
            ]);
        }
    }

    public function down(): void
    {
        Schema::table('guide_items', function (Blueprint $t) {
            $t->dropConstrainedForeignId('stay_id');
        });
    }
};
