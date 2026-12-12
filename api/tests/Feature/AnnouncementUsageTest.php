<?php

namespace Tests\Feature;

use App\Models\MemberProfile;
use App\Models\OrgUnit;
use App\Models\Post;
use App\Models\RoleAssignment;
use App\Models\User;
use Database\Seeders\DatabaseSeeder;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\DB;
use Laravel\Sanctum\Sanctum;
use Tests\TestCase;

class AnnouncementUsageTest extends TestCase
{
    use RefreshDatabase;

    protected function setUp(): void
    {
        parent::setUp();
        $this->seed(DatabaseSeeder::class);
    }

    private function person(string $mobile, string $unit = 'Bharat', ?string $role = null): User
    {
        $u = User::create(['mobile' => $mobile, 'name' => "P $mobile"]);
        $p = new MemberProfile(['full_name' => "P $mobile", 'org_unit_id' => OrgUnit::where('name', $unit)->value('id')]);
        $p->user_id = $u->id;
        $p->member_id = 'ABVP-T-'.substr($mobile, -6);
        $p->membership_status = 'approved';
        $p->save();
        if ($role) {
            RoleAssignment::create(['user_id' => $u->id, 'role' => $role, 'org_unit_id' => OrgUnit::where('name', $unit)->value('id')]);
        }

        return $u;
    }

    public function test_banner_page_opens_before_anything_was_saved(): void
    {
        Sanctum::actingAs($this->person('+919700000001', 'Bharat', 'super_admin'));
        $this->getJson('/api/v1/admin/announcement')->assertOk()
            ->assertJsonPath('data.on', false)
            ->assertJsonPath('data.level', 'info')
            ->assertJsonPath('data.text', '');
    }

    public function test_admin_pins_an_announcement_and_everyone_sees_it_until_it_ends(): void
    {
        $this->getJson('/api/v1/site')->assertJsonPath('data.announcement', null);
        $member = $this->person('+919700000002');
        Sanctum::actingAs($member);
        $this->putJson('/api/v1/admin/announcement', ['on' => true, 'text' => 'Bus 4'])->assertStatus(403);

        Sanctum::actingAs($this->person('+919700000001', 'Bharat', 'super_admin'));
        $this->putJson('/api/v1/admin/announcement', ['on' => true, 'text' => ''])->assertStatus(422);
        $this->putJson('/api/v1/admin/announcement', ['on' => true, 'text' => 'Bus 4', 'link' => 'javascript:alert(1)'])->assertStatus(422);
        $id = $this->putJson('/api/v1/admin/announcement', ['on' => true, 'text' => 'Bus 4 leaves at 6 pm from Gate 2', 'link' => '/guide', 'level' => 'urgent'])
            ->assertOk()->json('data.id');

        $this->getJson('/api/v1/site')->assertJsonPath('data.announcement.text', 'Bus 4 leaves at 6 pm from Gate 2')
            ->assertJsonPath('data.announcement.level', 'urgent')->assertJsonPath('data.announcement.id', $id);

        // An end time in the past: gone by itself.
        $this->putJson('/api/v1/admin/announcement', ['on' => true, 'text' => 'Old', 'until' => now('Asia/Kolkata')->subHour()->format('Y-m-d H:i')])->assertOk()->assertJsonPath('data.live', false);
        $this->getJson('/api/v1/site')->assertJsonPath('data.announcement', null);
    }

    public function test_usage_dashboard_counts_people_posts_and_districts_in_scope(): void
    {
        $hydMember = $this->person('+919700000011', 'Hyderabad');
        $wglMember = $this->person('+919700000012', 'Warangal');
        $today = now('Asia/Kolkata')->toDateString();
        DB::table('user_active_days')->insert([['user_id' => $hydMember->id, 'day' => $today], ['user_id' => $wglMember->id, 'day' => $today]]);
        Post::create(['user_id' => $hydMember->id, 'body' => 'Hello Hyderabad', 'audience' => 'members']);

        Sanctum::actingAs($this->person('+919700000001', 'Bharat', 'super_admin'));
        $r = $this->getJson('/api/v1/admin/analytics/usage?days=7')->assertOk();
        $this->assertGreaterThanOrEqual(2, $r->json('data.totals.active_today'));
        $this->assertSame(1, $r->json('data.totals.posts'));
        $this->assertCount(7, $r->json('data.series'));
        $this->assertContains('Hyderabad', collect($r->json('data.top_units'))->pluck('name')->all());
        $this->assertSame('Hello Hyderabad', $r->json('data.top_posts.0.body'));
        // Today and the last 3 days.
        $this->assertCount(1, $this->getJson('/api/v1/admin/analytics/usage?days=1')->assertOk()->json('data.series'));
        $this->assertCount(3, $this->getJson('/api/v1/admin/analytics/usage?days=3')->assertOk()->json('data.series'));
        $this->getJson('/api/v1/admin/analytics/usage?days=5')->assertStatus(422);

        // The dashboard lists new members, upcoming events and the banner.
        $d = $this->getJson('/api/v1/admin/dashboard')->assertOk();
        $this->assertIsArray($d->json('data.new_members'));
        $this->assertIsArray($d->json('data.upcoming_events'));
        $this->assertNull($d->json('data.announcement'));

        // A district admin sees only their district.
        Sanctum::actingAs($this->person('+919700000021', 'Warangal', 'district_admin'));
        $r = $this->getJson('/api/v1/admin/analytics/usage')->assertOk();
        $this->assertSame(0, $r->json('data.totals.posts'));
        $this->assertNotContains('Hyderabad', collect($r->json('data.top_units'))->pluck('name')->all());
    }

    public function test_app_link_files_for_iphone_and_android(): void
    {
        $this->getJson('/api/v1/app-association/apple')->assertOk()->assertJsonPath('applinks.details', []);
        Sanctum::actingAs($this->person('+919700000001', 'Bharat', 'super_admin'));
        $this->putJson('/api/v1/admin/app-links', ['ios_team_id' => 'abc'])->assertStatus(422);
        $fp = implode(':', array_fill(0, 32, 'AB'));
        $this->putJson('/api/v1/admin/app-links', ['ios_team_id' => 'ABCDE12345', 'android_sha256' => strtolower($fp)])->assertOk()->assertJsonPath('data.ios_team_id', 'ABCDE12345');

        $this->getJson('/api/v1/app-association/apple')->assertJsonPath('applinks.details.0.appIDs.0', 'ABCDE12345.com.abvp.connect');
        $this->getJson('/api/v1/app-association/android')->assertJsonPath('0.target.package_name', 'com.abvp.connect')
            ->assertJsonPath('0.target.sha256_cert_fingerprints.0', $fp);
    }
}
