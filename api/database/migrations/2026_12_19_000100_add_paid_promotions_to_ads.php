<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * Paid promotions bought on ads.abvpconnect.org are ads too: they show in the same feed and
 * reels slots. House ads made in admin keep owner_id = null and review_status = null.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('ads', function (Blueprint $t) {
            $t->foreignId('owner_id')->nullable()->after('id')->constrained('users')->nullOnDelete();
            $t->string('kind', 20)->default('custom')->after('owner_id'); // custom|link|business|app|event|post|profile|tag|birthday
            $t->foreignId('post_id')->nullable()->after('kind')->constrained('posts')->nullOnDelete();
            $t->foreignId('subject_user_id')->nullable()->after('post_id')->constrained('users')->nullOnDelete();
            $t->string('tag_text', 40)->nullable();
            $t->json('audience_states')->nullable();          // null = everyone
            $t->unsignedInteger('daily_budget')->nullable();  // paise
            $t->unsignedSmallInteger('days')->nullable();
            $t->unsignedInteger('cpm')->nullable();           // paise per 1,000 views
            $t->unsignedInteger('amount')->nullable();        // paise paid
            $t->unsignedInteger('daily_cap')->nullable();     // views a day
            $t->unsignedInteger('day_impressions')->default(0);
            $t->date('day_date')->nullable();
            $t->string('review_status', 12)->nullable();      // unpaid|in_review|approved|rejected
            $t->string('review_note', 300)->nullable();
            $t->foreignId('reviewed_by')->nullable()->constrained('users')->nullOnDelete();
            $t->timestamp('reviewed_at')->nullable();
            $t->string('payment_status', 14)->nullable();     // unpaid|paid|refunded|refund_failed
            $t->string('cf_order_id', 60)->nullable()->unique();
            $t->string('cf_payment_id', 60)->nullable();
            $t->timestamp('paid_at')->nullable();
            $t->string('refund_id', 60)->nullable();
            $t->timestamp('refunded_at')->nullable();
            $t->index(['owner_id', 'review_status']);
            $t->index(['kind', 'subject_user_id']);
        });
    }

    public function down(): void
    {
        Schema::table('ads', function (Blueprint $t) {
            foreach (['owner_id', 'post_id', 'subject_user_id', 'reviewed_by'] as $fk) {
                $t->dropConstrainedForeignId($fk);
            }
            $t->dropIndex(['kind', 'subject_user_id']);
            $t->dropUnique(['cf_order_id']);
            $t->dropColumn(['kind', 'tag_text', 'audience_states', 'daily_budget', 'days', 'cpm', 'amount', 'daily_cap', 'day_impressions', 'day_date',
                'review_status', 'review_note', 'reviewed_at', 'payment_status', 'cf_order_id', 'cf_payment_id', 'paid_at', 'refund_id', 'refunded_at']);
        });
    }
};
