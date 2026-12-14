<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        Schema::table('ads', function (Blueprint $t) {
            $t->unsignedBigInteger('max_views')->nullable()->after('ends_at'); // stops once reached
            $t->timestamp('completed_at')->nullable()->after('max_views');    // admin pressed "Mark completed"
        });
    }

    public function down(): void
    {
        Schema::table('ads', function (Blueprint $t) {
            $t->dropColumn(['max_views', 'completed_at']);
        });
    }
};
