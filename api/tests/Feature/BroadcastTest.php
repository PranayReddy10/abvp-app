<?php

namespace Tests\Feature;

use App\Models\AppNotification;
use App\Models\Broadcast;
use App\Models\DeviceToken;
use App\Models\MemberProfile;
use App\Models\OrgUnit;
use App\Models\RoleAssignment;
use App\Models\User;
use Database\Seeders\DatabaseSeeder;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Laravel\Sanctum\Sanctum;
use Tests\TestCase;

class BroadcastTest extends TestCase
{
    use RefreshDatabase;

    protected function setUp(): void
    {
        parent::setUp();
        $this->seed(DatabaseSeeder::class);
    }

    private function person(string $mobile, string $unit, bool $verified = false, string $status = 'active'): User
    {
        $u = User::create(['mobile' => $mobile, 'name' => "P $mobile", 'status' => $status]);
        $p = new MemberProfile(['full_name' => "P $mobile", 'org_unit_id' => OrgUnit::where('name', $unit)->value('id')]);
        $p->user_id = $u->id;
        $p->member_id = 'ABVP-T-'.substr($mobile, -6);
        $p->membership_status = 'approved';
        if ($verified) {
            $p->verified_at = now();
        }
        $p->save();

        return $u;
    }

    public function test_admins_send_notifications_to_groups_in_their_area_only(): void
    {
        $hyd1 = $this->person('+919800000001', 'Hyderabad', verified: true);
        $hyd2 = $this->person('+919800000002', 'Osmania University');
        $this->person('+919800000003', 'Hyderabad', status: 'suspended'); // blocked: never
        $wgl = $this->person('+919800000004', 'Kakatiya University');
        DeviceToken::create(['user_id' => $hyd1->id, 'token' => 'tok-1', 'platform' => 'android']);

        $admin = $this->person('+919800000010', 'Hyderabad');
        RoleAssignment::create(['user_id' => $admin->id, 'role' => 'district_admin', 'org_unit_id' => OrgUnit::where('name', 'Hyderabad')->value('id')]);
        Sanctum::actingAs($admin);

        $this->getJson('/api/v1/admin/broadcasts')->assertOk()->assertJsonPath('data.national', false)->assertJsonPath('data.areas.0.id', OrgUnit::where('name', 'Hyderabad')->value('id'));
        // Everyone in Hyderabad: the two members and the admin; not Warangal, not the blocked one.
        $this->postJson('/api/v1/admin/broadcasts/preview', ['group' => 'everyone'])->assertOk()->assertJsonPath('data.people', 3)->assertJsonPath('data.with_app', 1);
        $this->postJson('/api/v1/admin/broadcasts/preview', ['group' => 'verified'])->assertJsonPath('data.people', 1);
        $this->postJson('/api/v1/admin/broadcasts/preview', ['group' => 'everyone', 'org_unit_id' => OrgUnit::where('name', 'Warangal')->value('id')])->assertStatus(403);
        $this->postJson('/api/v1/admin/broadcasts/preview', ['group' => 'delegates'])->assertJsonPath('data.people', 0); // no conference

        $this->postJson('/api/v1/admin/broadcasts', ['group' => 'everyone', 'title' => 'Hi'])->assertStatus(422);
        $this->postJson('/api/v1/admin/broadcasts', ['group' => 'everyone', 'title' => 'Meeting today', 'body' => 'All karyakartas at the office, 5 pm.'])
            ->assertCreated()->assertJsonPath('data.recipients', 3);
        $this->assertSame(1, AppNotification::where('user_id', $hyd2->id)->where('type', 'broadcast')->where('title', 'Meeting today')->count());
        $this->assertSame(0, AppNotification::where('user_id', $wgl->id)->count());
        $this->getJson('/api/v1/admin/broadcasts')->assertJsonPath('data.history.0.title', 'Meeting today')->assertJsonPath('data.history.0.recipients', 3);

        // With a picture and a page to open: both reach the notification.
        \Illuminate\Support\Facades\Storage::fake(config('abvp.media_disk'));
        $this->post('/api/v1/admin/broadcasts', ['group' => 'everyone', 'title' => 'See the photos', 'body' => 'Day 1 highlights are up.',
            'link' => '/community/post/42', 'image' => \Illuminate\Http\UploadedFile::fake()->image('day1.jpg', 1600, 1200)], ['Accept' => 'application/json'])
            ->assertCreated();
        $n = AppNotification::where('user_id', $hyd2->id)->where('title', 'See the photos')->firstOrFail();
        $this->assertSame('https://abvpconnect.org/community/post/42', $n->data['link']);
        $this->assertStringContainsString('/media/broadcasts/', $n->data['image']);
        $this->get(parse_url($n->data['image'], PHP_URL_PATH).'?'.parse_url($n->data['image'], PHP_URL_QUERY))->assertOk();
        $this->postJson('/api/v1/admin/broadcasts', ['group' => 'everyone', 'title' => 'Bad link', 'body' => 'Bad link here', 'link' => 'javascript:alert(1)'])->assertStatus(422);

        // Members without the permission cannot send.
        Sanctum::actingAs($hyd2);
        $this->postJson('/api/v1/admin/broadcasts', ['group' => 'everyone', 'title' => 'Spam', 'body' => 'Spam spam'])->assertStatus(403);

        // A national admin reaches the whole country.
        $nat = $this->person('+919800000020', 'Hyderabad');
        RoleAssignment::create(['user_id' => $nat->id, 'role' => 'super_admin', 'org_unit_id' => OrgUnit::where('name', 'Bharat')->value('id')]);
        Sanctum::actingAs($nat);
        $this->getJson('/api/v1/admin/broadcasts')->assertJsonPath('data.national', true);
        $this->postJson('/api/v1/admin/broadcasts/preview', ['group' => 'everyone'])->assertJsonPath('data.people', User::where('status', 'active')->count());
        $this->assertSame(2, Broadcast::count());
    }
}
