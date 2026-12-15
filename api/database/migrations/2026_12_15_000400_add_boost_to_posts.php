<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        // An admin can boost a post: it shows at the top of everyone's "For you" feed until
        // boosted_until, marked "Boosted".
        Schema::table('posts', function (Blueprint $t) {
            $t->timestamp('boosted_at')->nullable();
            $t->timestamp('boosted_until')->nullable()->index();
            $t->foreignId('boosted_by')->nullable()->constrained('users')->nullOnDelete();
            $t->unsignedInteger('boost_views')->default(0);
        });
    }

    public function down(): void
    {
        Schema::table('posts', function (Blueprint $t) {
            $t->dropConstrainedForeignId('boosted_by');
            $t->dropColumn(['boosted_at', 'boosted_until', 'boost_views']);
        });
    }
};
