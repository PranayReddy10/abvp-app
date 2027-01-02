<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/** Which app version each person last used on Android and iPhone (for Analysis → App versions). */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('user_platforms', function (Blueprint $t) {
            $t->unsignedInteger('app_build')->nullable()->after('platform');
            $t->string('app_version', 20)->nullable()->after('app_build');
        });
    }

    public function down(): void
    {
        Schema::table('user_platforms', fn (Blueprint $t) => $t->dropColumn(['app_build', 'app_version']));
    }
};
