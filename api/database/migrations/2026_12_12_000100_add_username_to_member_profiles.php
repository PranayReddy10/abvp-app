<?php

use App\Support\Username;
use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        Schema::table('member_profiles', function (Blueprint $t) {
            $t->string('username', 30)->nullable()->unique()->after('member_id');
            $t->timestamp('username_changed_at')->nullable()->after('username');
        });
        // Everyone gets a username from their name; they can change it in Edit profile.
        DB::table('member_profiles')->whereNull('username')->orderBy('id')->select('id', 'full_name')->chunkById(200, function ($rows) {
            foreach ($rows as $r) {
                DB::table('member_profiles')->where('id', $r->id)->update(['username' => Username::suggest($r->full_name, $r->id)]);
            }
        });
    }

    public function down(): void
    {
        Schema::table('member_profiles', function (Blueprint $t) {
            $t->dropUnique(['username']);
            $t->dropColumn(['username', 'username_changed_at']);
        });
    }
};
