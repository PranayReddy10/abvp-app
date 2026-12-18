<?php

namespace Tests\Feature;

use App\Models\Ad;
use App\Models\RoleAssignment;
use App\Models\User;
use Database\Seeders\DatabaseSeeder;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Facades\Storage;
use Laravel\Sanctum\Sanctum;
use Tests\TestCase;

class AdsTest extends TestCase
{
    use RefreshDatabase;

    protected function setUp(): void
    {
        parent::setUp();
        $this->seed(DatabaseSeeder::class);
        Storage::fake(config('abvp.media_disk'));
    }

    private function admin(): User
    {
        $u = User::create(['mobile' => '+919811100001', 'name' => 'Admin']);
        RoleAssignment::create(['user_id' => $u->id, 'role' => 'super_admin', 'org_unit_id' => \App\Models\OrgUnit::query()->value('id')]);

        return $u;
    }

    private function settings(array $over = []): array
    {
        return array_replace_recursive([
            'enabled' => true, 'feed_every' => 4, 'reels_every' => 3, 'per_person_daily' => 3, 'google_every' => 0,
            'admob' => ['enabled' => false, 'android_feed' => null, 'android_reels' => null, 'ios_feed' => null, 'ios_reels' => null],
        ], $over);
    }

    public function test_ads_are_off_by_default(): void
    {
        Sanctum::actingAs(User::create(['mobile' => '+919811100002', 'name' => 'Member']));
        $this->getJson('/api/v1/ads')->assertOk()
            ->assertJsonPath('data.enabled', false)
            ->assertJsonPath('data.ads', [])
            ->assertJsonPath('data.admob.enabled', false);
    }

    public function test_admin_creates_a_sponsored_post_and_members_see_it(): void
    {
        $admin = $this->admin();
        Sanctum::actingAs($admin);
        $this->putJson('/api/v1/admin/ads/settings', $this->settings())->assertOk()
            ->assertJsonPath('data.feed_every', 4);
        $res = $this->post('/api/v1/admin/ads', [
            'advertiser' => 'Yuva Sammelan',
            'body' => 'Register for the youth meet',
            'link_url' => 'https://abvpconnect.org/events',
            'placement' => 'feed',
            'is_active' => '1',
            'media' => UploadedFile::fake()->image('ad.jpg', 1080, 1080),
        ], ['Accept' => 'application/json'])->assertCreated()
            ->assertJsonPath('data.media_type', 'image')
            ->assertJsonPath('data.cta_label', 'Learn more')
            ->assertJsonPath('data.live', true);
        $id = $res->json('data.id');

        Sanctum::actingAs(User::create(['mobile' => '+919811100002', 'name' => 'Member']));
        $list = $this->getJson('/api/v1/ads')->assertOk()
            ->assertJsonPath('data.enabled', true)
            ->assertJsonPath('data.feed_every', 4)
            ->assertJsonPath('data.reels_every', 3)
            ->assertJsonPath('data.ads.0.advertiser', 'Yuva Sammelan');
        $this->get($list->json('data.ads.0.media_url'))->assertOk();

        $this->postJson("/api/v1/ads/$id/impression")->assertOk();
        $this->postJson("/api/v1/ads/$id/impression")->assertOk();
        $this->postJson("/api/v1/ads/$id/click")->assertOk();
        $this->assertSame(2, Ad::find($id)->impressions);
        $this->assertSame(1, Ad::find($id)->clicks);
    }

    public function test_paused_and_expired_ads_are_hidden(): void
    {
        Sanctum::actingAs($this->admin());
        $this->putJson('/api/v1/admin/ads/settings', $this->settings())->assertOk();
        Ad::create(['advertiser' => 'Off', 'body' => 'x', 'placement' => 'feed', 'is_active' => false]);
        Ad::create(['advertiser' => 'Old', 'body' => 'x', 'placement' => 'feed', 'is_active' => true, 'ends_at' => now()->subDay()]);
        Ad::create(['advertiser' => 'Later', 'body' => 'x', 'placement' => 'feed', 'is_active' => true, 'starts_at' => now()->addDay()]);
        Ad::create(['advertiser' => 'Now', 'body' => 'x', 'placement' => 'feed', 'is_active' => true]);
        $this->getJson('/api/v1/ads')->assertOk()->assertJsonCount(1, 'data.ads')
            ->assertJsonPath('data.ads.0.advertiser', 'Now');
    }

    public function test_ads_stop_when_completed_or_view_limit_reached(): void
    {
        Sanctum::actingAs($this->admin());
        $this->putJson('/api/v1/admin/ads/settings', $this->settings())->assertOk();
        $limited = Ad::create(['advertiser' => 'Limited', 'body' => 'x', 'placement' => 'feed', 'is_active' => true, 'max_views' => 2]);
        $done = Ad::create(['advertiser' => 'Done', 'body' => 'x', 'placement' => 'feed', 'is_active' => true]);
        $this->getJson('/api/v1/ads')->assertJsonCount(2, 'data.ads');

        // "Mark completed" stops it; undoing shows it again.
        $this->postJson("/api/v1/admin/ads/{$done->id}/complete", ['completed' => true])
            ->assertOk()->assertJsonPath('data.status', 'completed')->assertJsonPath('data.live', false);
        $this->getJson('/api/v1/ads')->assertJsonCount(1, 'data.ads')->assertJsonPath('data.ads.0.advertiser', 'Limited');

        // Two views reach the limit of 2.
        $this->postJson("/api/v1/ads/{$limited->id}/impression")->assertOk();
        $this->postJson("/api/v1/ads/{$limited->id}/impression")->assertOk();
        $this->getJson('/api/v1/ads')->assertJsonCount(0, 'data.ads');
        $row = collect($this->getJson('/api/v1/admin/ads')->json('data.ads'))->firstWhere('id', $limited->id);
        $this->assertSame('views_reached', $row['status']);
        $this->assertSame(2, $row['max_views']);

        $this->postJson("/api/v1/admin/ads/{$done->id}/complete", ['completed' => false])->assertJsonPath('data.status', 'showing');
        $this->getJson('/api/v1/ads')->assertJsonCount(1, 'data.ads')->assertJsonPath('data.ads.0.advertiser', 'Done');
    }

    public function test_rules_for_ads_and_admob(): void
    {
        Sanctum::actingAs($this->admin());
        // Nothing to show.
        $this->post('/api/v1/admin/ads', ['advertiser' => 'A', 'placement' => 'feed', 'is_active' => '1'], ['Accept' => 'application/json'])
            ->assertStatus(422);
        // Reels-only needs a video.
        $this->post('/api/v1/admin/ads', ['advertiser' => 'A', 'body' => 'hi', 'placement' => 'reels', 'is_active' => '1'], ['Accept' => 'application/json'])
            ->assertStatus(422);
        // AdMob IDs must look right.
        $this->putJson('/api/v1/admin/ads/settings', $this->settings(['admob' => ['enabled' => true, 'android_feed' => 'nonsense']]))
            ->assertStatus(422);
        $this->putJson('/api/v1/admin/ads/settings', $this->settings(['admob' => ['enabled' => true, 'android_feed' => 'ca-app-pub-1234567890123456/1234567890']]))
            ->assertOk();
        $this->getJson('/api/v1/ads')->assertJsonPath('data.admob.enabled', true)
            ->assertJsonPath('data.admob.android_feed', 'ca-app-pub-1234567890123456/1234567890');
    }

    public function test_only_admins_manage_ads(): void
    {
        Sanctum::actingAs(User::create(['mobile' => '+919811100002', 'name' => 'Member']));
        $this->getJson('/api/v1/admin/ads')->assertForbidden();
        $this->putJson('/api/v1/admin/ads/settings', $this->settings())->assertForbidden();
    }

    public function test_one_person_sees_an_ad_at_most_the_daily_limit_and_admin_sees_insights(): void
    {
        $admin = $this->admin();
        Sanctum::actingAs($admin);
        $this->putJson('/api/v1/admin/ads/settings', $this->settings(['per_person_daily' => 2, 'google_every' => 3]))->assertOk();
        $ad = Ad::create(['advertiser' => 'Book fair', 'body' => 'Come', 'placement' => 'feed', 'is_active' => true, 'media_type' => 'none', 'created_by' => $admin->id]);

        $member = User::create(['mobile' => '+919811100009', 'name' => 'Member', 'status' => 'active', 'prant' => 'Telangana']);
        Sanctum::actingAs($member);
        $this->getJson('/api/v1/ads')->assertOk()
            ->assertJsonPath('data.per_person_daily', 2)
            ->assertJsonPath('data.google_every', 3)
            ->assertJsonPath('data.ads.0.id', $ad->id)
            ->assertJsonPath('data.ads.0.left_today', 2);

        $this->postJson("/api/v1/ads/{$ad->id}/impression")->assertOk();
        $this->getJson('/api/v1/ads')->assertJsonPath('data.ads.0.left_today', 1);
        $this->postJson("/api/v1/ads/{$ad->id}/click")->assertOk();
        $this->postJson("/api/v1/ads/{$ad->id}/impression")->assertOk();
        // Seen twice today: not sent again until tomorrow; Google fills the slot instead.
        $this->getJson('/api/v1/ads')->assertJsonPath('data.ads', []);
        $this->withHeader('X-Platform', 'android')->postJson('/api/v1/ads/network', ['placement' => 'feed', 'event' => 'impression'])->assertOk();

        Sanctum::actingAs($admin);
        $this->getJson('/api/v1/admin/ads/insights?days=7')->assertOk()
            ->assertJsonPath('data.totals.views', 2)
            ->assertJsonPath('data.totals.people', 1)
            ->assertJsonPath('data.totals.clicks', 1)
            ->assertJsonPath('data.totals.google_views', 1)
            ->assertJsonPath('data.top.0.name', 'Book fair')
            ->assertJsonPath('data.states.0.name', 'Telangana')
            ->assertJsonCount(7, 'data.series');
        $this->getJson("/api/v1/admin/ads/{$ad->id}/insights?days=7")->assertOk()
            ->assertJsonPath('data.totals.views', 2)
            ->assertJsonPath('data.totals.per_person', 2)
            ->assertJsonPath('data.totals.ctr', 50);
    }

    public function test_an_ad_that_opens_promote_never_reaches_the_iphone_app_unless_allowed(): void
    {
        $admin = $this->admin();
        Sanctum::actingAs($admin);
        $this->putJson('/api/v1/admin/ads/settings', $this->settings())->assertOk();
        \App\Models\Setting::putMany(['promo.enabled' => '1', 'promo.ios_button' => '0']);
        $ad = Ad::create(['advertiser' => 'ABVP Connect', 'body' => 'Advertise your business', 'placement' => 'both', 'is_active' => true,
            'media_type' => 'none', 'link_url' => 'https://abvpconnect.org/promote?kind=business', 'cta_label' => 'Advertise now', 'created_by' => $admin->id]);
        $this->assertTrue($ad->opensPromote());

        Sanctum::actingAs(User::create(['mobile' => '+919811100010', 'name' => 'Member', 'status' => 'active']));
        $this->withHeader('X-Platform', 'android')->getJson('/api/v1/ads')->assertJsonPath('data.ads.0.id', $ad->id);
        $this->withHeader('X-Platform', 'ios')->getJson('/api/v1/ads')->assertJsonPath('data.ads', []);
        \App\Models\Setting::putMany(['promo.enabled' => '0']);
        $this->withHeader('X-Platform', 'android')->getJson('/api/v1/ads')->assertJsonPath('data.ads', []);
    }
}
