<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        if (! Schema::hasColumn('member_profiles', 'journey')) {
            Schema::table('member_profiles', function (Blueprint $t) {
                $t->json('journey')->nullable();
            });
        }
    }

    public function down(): void
    {
        if (Schema::hasColumn('member_profiles', 'journey')) {
            Schema::table('member_profiles', fn (Blueprint $t) => $t->dropColumn('journey'));
        }
    }
};
