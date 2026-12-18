<?php

namespace Tests\Feature;

use App\Models\Ad;
use App\Models\MemberProfile;
use App\Models\OrgUnit;
use App\Models\Post;
use App\Models\RoleAssignment;
use App\Models\User;
use Database\Seeders\DatabaseSeeder;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Storage;
use Laravel\Sanctum\Sanctum;
use Tests\TestCase;

class PromotionsTest extends TestCase
{
    use RefreshDatabase;

    private int $seq = 0;

    protected function setUp(): void
    {
        parent::setUp();
        $this->seed(DatabaseSeeder::class);
        Storage::fake(config('abvp.media_disk'));
        Http::fake([
            'sandbox.cashfree.com/pg/orders/*/refunds' => Http::response(['refund_status' => 'PENDING'], 200),
            'sandbox.cashfree.com/pg/orders/*' => Http::response(['order_status' => 'PAID'], 200),
            'sandbox.cashfree.com/pg/orders' => Http::response(['payment_session_id' => 'session_abc', 'order_status' => 'ACTIVE'], 200),
        ]);
    }

    private function admin(): User
    {
        $u = User::create(['mobile' => '+919811200001', 'name' => 'Admin']);
        RoleAssignment::create(['user_id' => $u->id, 'role' => 'super_admin', 'org_unit_id' => OrgUnit::query()->value('id')]);

        return $u;
    }

    private function member(string $state = 'Telangana'): User
    {
        $this->seq++;
        $u = User::create(['mobile' => '+9197733'.str_pad((string) $this->seq, 5, '0', STR_PAD_LEFT), 'name' => 'Member '.$this->seq, 'status' => 'active', 'prant' => $state]);
        $p = new MemberProfile(['full_name' => 'Member '.$this->seq]);
        $p->user_id = $u->id;
        $p->member_id = 'ABVP-T-'.$this->seq;
        $p->username = 'member'.$this->seq;
        $p->membership_status = 'approved';
        $p->save();

        return $u;
    }

    private function turnOn(): void
    {
        Sanctum::actingAs($this->admin());
        $kinds = [];
        foreach (array_keys(\App\Services\Promotions::KINDS) as $k) {
            $kinds[$k] = ['enabled' => true, 'cpm' => 50, 'min_per_day' => 50];
        }
        $kinds['tag'] = ['enabled' => true, 'cpm' => 0, 'min_per_day' => 20];
        $this->putJson('/api/v1/admin/promotions/settings', [
            'enabled' => true, 'ios_button' => false, 'cf_mode' => 'sandbox',
            'cf_app_id' => 'TEST_APP', 'cf_secret' => 'test_secret', 'kinds' => $kinds,
        ])->assertOk()->assertJsonPath('data.cashfree.has_secret', true);
        $this->putJson('/api/v1/admin/ads/settings', ['enabled' => true, 'feed_every' => 4, 'reels_every' => 3,
            'admob' => ['enabled' => false, 'android_feed' => null, 'android_reels' => null, 'ios_feed' => null, 'ios_reels' => null]])->assertOk();
        $this->app['auth']->forgetGuards();
    }

    private function webhook(string $orderId): \Illuminate\Testing\TestResponse
    {
        $body = json_encode(['type' => 'PAYMENT_SUCCESS_WEBHOOK', 'data' => [
            'order' => ['order_id' => $orderId], 'payment' => ['payment_status' => 'SUCCESS', 'cf_payment_id' => 'pay_1'],
        ]]);
        $ts = (string) time();
        $sig = base64_encode(hash_hmac('sha256', $ts.$body, 'test_secret', true));

        return $this->call('POST', '/api/v1/webhooks/cashfree', [], [], [], [
            'CONTENT_TYPE' => 'application/json', 'HTTP_X_WEBHOOK_TIMESTAMP' => $ts, 'HTTP_X_WEBHOOK_SIGNATURE' => $sig,
        ], $body);
    }

    public function test_quote_shows_what_a_budget_buys(): void
    {
        $this->turnOn();
        Sanctum::actingAs($this->member());
        $this->postJson('/api/v1/promotions/quote', ['kind' => 'profile', 'per_day' => 100, 'days' => 7])->assertOk()
            ->assertJsonPath('data.amount_rupees', 700)
            ->assertJsonPath('data.views_per_day', 2000)
            ->assertJsonPath('data.views_total', 14000);
        $this->postJson('/api/v1/promotions/quote', ['kind' => 'profile', 'per_day' => 10, 'days' => 7])->assertStatus(422)
            ->assertJsonPath('error.code', 'BUDGET_TOO_LOW');
    }

    public function test_pay_review_approve_and_show_only_to_the_chosen_states(): void
    {
        $this->turnOn();
        $buyer = $this->member();
        Sanctum::actingAs($buyer);
        $id = $this->postJson('/api/v1/promotions', [
            'kind' => 'business', 'per_day' => 50, 'days' => 2, 'advertiser' => 'Sai Coaching',
            'body' => 'Admissions open', 'link_url' => 'https://example.com', 'cta_label' => 'Apply now',
            'audience_states' => ['Telangana'],
        ])->assertCreated()->assertJsonPath('data.status', 'unpaid')->assertJsonPath('data.amount_rupees', 100)->json('data.id');

        $pay = $this->postJson("/api/v1/promotions/$id/pay")->assertOk()->assertJsonPath('data.payment_session_id', 'session_abc');
        $order = $pay->json('data.order_id');

        // Not shown before payment and review.
        $this->getJson('/api/v1/ads')->assertOk()->assertJsonCount(0, 'data.ads');

        // A forged webhook does nothing; a signed one records the payment.
        $this->call('POST', '/api/v1/webhooks/cashfree', [], [], [], ['CONTENT_TYPE' => 'application/json', 'HTTP_X_WEBHOOK_TIMESTAMP' => '1', 'HTTP_X_WEBHOOK_SIGNATURE' => 'bad'], '{}')->assertStatus(401);
        $this->webhook($order)->assertOk();
        $this->webhook($order)->assertOk(); // twice is fine
        $this->assertSame('in_review', Ad::find($id)->review_status);
        $this->getJson('/api/v1/ads')->assertJsonCount(0, 'data.ads');

        $this->app['auth']->forgetGuards();
        Sanctum::actingAs(User::where('name', 'Admin')->first());
        $this->getJson('/api/v1/admin/promotions')->assertOk()->assertJsonPath('data.counts.in_review', 1);
        $this->postJson("/api/v1/admin/promotions/$id/approve")->assertOk()->assertJsonPath('data.status', 'showing');

        $this->app['auth']->forgetGuards();
        Sanctum::actingAs($this->member('Telangana'));
        $this->getJson('/api/v1/ads')->assertJsonPath('data.ads.0.advertiser', 'Sai Coaching')->assertJsonPath('data.ads.0.kind', 'business');
        $this->app['auth']->forgetGuards();
        Sanctum::actingAs($this->member('Karnataka'));
        $this->getJson('/api/v1/ads')->assertJsonCount(0, 'data.ads');

        // Once today's share of views is used, it waits for tomorrow.
        $ad = Ad::find($id);
        $ad->forceFill(['day_impressions' => $ad->daily_cap, 'day_date' => now('Asia/Kolkata')->toDateString()])->save();
        $this->app['auth']->forgetGuards();
        Sanctum::actingAs($this->member('Telangana'));
        $this->getJson('/api/v1/ads')->assertJsonCount(0, 'data.ads');
    }

    public function test_rejecting_refunds_the_money(): void
    {
        $this->turnOn();
        Sanctum::actingAs($this->member());
        $id = $this->postJson('/api/v1/promotions', ['kind' => 'profile', 'per_day' => 50, 'days' => 1])->assertCreated()->json('data.id');
        $order = $this->postJson("/api/v1/promotions/$id/pay")->json('data.order_id');
        $this->postJson("/api/v1/promotions/$id/verify")->assertOk()->assertJsonPath('data.status', 'in_review');

        $this->app['auth']->forgetGuards();
        Sanctum::actingAs(User::where('name', 'Admin')->first());
        $this->postJson("/api/v1/admin/promotions/$id/reject", ['reason' => 'Profile photo is not suitable.'])->assertOk()
            ->assertJsonPath('data.status', 'rejected')->assertJsonPath('data.payment_status', 'refunded');
        Http::assertSent(fn ($r) => str_contains($r->url(), "/orders/$order/refunds") && $r['refund_amount'] == 50);
    }

    public function test_boosting_needs_your_own_post_and_a_tag_shows_on_the_profile(): void
    {
        $this->turnOn();
        $other = $this->member();
        $theirs = Post::create(['user_id' => $other->id, 'body' => 'Not mine', 'audience' => 'all']);
        $me = $this->member();
        Sanctum::actingAs($me);
        $this->postJson('/api/v1/promotions', ['kind' => 'post', 'post_id' => $theirs->id, 'per_day' => 50, 'days' => 1])
            ->assertStatus(422)->assertJsonPath('error.code', 'POST_NOT_YOURS');

        $id = $this->postJson('/api/v1/promotions', ['kind' => 'tag', 'tag_text' => '🎓 State topper', 'per_day' => 20, 'days' => 3])
            ->assertCreated()->assertJsonPath('data.amount_rupees', 60)->json('data.id');
        $this->postJson("/api/v1/promotions/$id/pay");
        $this->postJson("/api/v1/promotions/$id/verify");
        $this->app['auth']->forgetGuards();
        Sanctum::actingAs(User::where('name', 'Admin')->first());
        $this->postJson("/api/v1/admin/promotions/$id/approve")->assertOk();

        $this->app['auth']->forgetGuards();
        Sanctum::actingAs($other);
        $this->getJson('/api/v1/members/'.$me->profile->member_id)->assertOk()->assertJsonPath('data.promo_tag', '🎓 State topper');
        // A tag is not a feed ad.
        $this->getJson('/api/v1/ads')->assertJsonCount(0, 'data.ads');
    }

    public function test_someone_else_cannot_see_or_pay_my_promotion(): void
    {
        $this->turnOn();
        Sanctum::actingAs($this->member());
        $id = $this->postJson('/api/v1/promotions', ['kind' => 'profile', 'per_day' => 50, 'days' => 1])->json('data.id');
        $this->app['auth']->forgetGuards();
        Sanctum::actingAs($this->member());
        $this->getJson("/api/v1/promotions/$id")->assertNotFound();
        $this->postJson("/api/v1/promotions/$id/pay")->assertNotFound();
    }

    public function test_the_ads_portal_signs_in_with_a_one_time_code(): void
    {
        $me = $this->member();
        Sanctum::actingAs($me);
        $code = $this->postJson('/api/v1/auth/handoff')->assertOk()->json('data.code');
        $this->app['auth']->forgetGuards();

        $token = $this->postJson('/api/v1/auth/handoff/exchange', ['code' => $code])->assertOk()->json('data.token');
        $this->assertNotEmpty($token);
        // Works once only.
        $this->postJson('/api/v1/auth/handoff/exchange', ['code' => $code])->assertStatus(401);
    }
}
