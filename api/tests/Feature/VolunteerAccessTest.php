<?php

namespace Tests\Feature;

use App\Models\AppNotification;
use App\Models\Event;
use App\Models\EventRegistration;
use App\Models\EventTeam;
use App\Models\EventTeamMember;
use App\Models\EventTravel;
use App\Models\MemberProfile;
use App\Models\OrgUnit;
use App\Models\RoleAssignment;
use App\Models\User;
use Database\Seeders\DatabaseSeeder;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Laravel\Sanctum\Sanctum;
use Tests\TestCase;

class VolunteerAccessTest extends TestCase
{
    use RefreshDatabase;

    private Event $event;

    private User $admin;

    protected function setUp(): void
    {
        parent::setUp();
        $this->seed(DatabaseSeeder::class);
        $this->admin = $this->person('Admin', '+919700000001');
        RoleAssignment::create(['user_id' => $this->admin->id, 'role' => 'super_admin', 'org_unit_id' => OrgUnit::where('name', 'Bharat')->value('id')]);
        $this->event = Event::create(['title' => 'Rashtriya Adhiveshan', 'category' => 'conference', 'venue' => 'Hyderabad',
            'starts_at' => now()->addDays(20), 'ends_at' => now()->addDays(23), 'org_unit_id' => OrgUnit::where('name', 'Telangana')->value('id'), 'organiser_id' => $this->admin->id]);
        $this->event->forceFill(['status' => 'published'])->save();
    }

    private function person(string $name, string $mobile): User
    {
        $u = User::create(['mobile' => $mobile, 'name' => $name, 'email' => strtolower($name).'@example.com']);
        $p = new MemberProfile(['full_name' => $name, 'org_unit_id' => OrgUnit::where('name', 'Hyderabad')->value('id')]);
        $p->user_id = $u->id;
        $p->member_id = 'ABVP-T-'.str_pad((string) $u->id, 6, '0', STR_PAD_LEFT);
        $p->membership_status = 'approved';
        $p->save();

        return $u;
    }

    private function delegate(string $name, string $mobile, ?string $mode = null): User
    {
        $u = $this->person($name, $mobile);
        EventRegistration::create(['event_id' => $this->event->id, 'user_id' => $u->id, 'kind' => 'delegate', 'status' => 'registered', 'details' => ['prant' => 'Karnataka', 'gender' => 'female']]);
        if ($mode) {
            EventTravel::create(['event_id' => $this->event->id, 'user_id' => $u->id, 'mode' => $mode, 'reference' => '12723 Telangana Exp', 'arrival_point' => 'Secunderabad Station', 'arriving_at' => now()->addDays(19)]);
        }

        return $u;
    }

    public function test_a_department_with_access_sees_arrivals_others_do_not(): void
    {
        $ghat = EventTeam::create(['event_id' => $this->event->id, 'kind' => 'ghat', 'name' => 'Karyalaya']);
        $transport = EventTeam::create(['event_id' => $this->event->id, 'parent_id' => $ghat->id, 'kind' => 'department', 'name' => 'Transport']);
        $food = EventTeam::create(['event_id' => $this->event->id, 'parent_id' => $ghat->id, 'kind' => 'department', 'name' => 'Food']);
        $vol = $this->person('Ravi', '+919700000002');
        EventTeamMember::create(['team_id' => $transport->id, 'user_id' => $vol->id, 'name' => 'Ravi', 'role' => 'member']);
        $cook = $this->person('Sita', '+919700000003');
        EventTeamMember::create(['team_id' => $food->id, 'user_id' => $cook->id, 'name' => 'Sita', 'role' => 'member']);
        $this->delegate('Anu', '+919700000004', 'train');
        $this->delegate('Bala', '+919700000005');

        // Before the admin opens it: no access.
        Sanctum::actingAs($vol);
        $this->getJson("/api/v1/conference-teams/{$transport->id}/delegates")->assertStatus(403)->assertJsonPath('error.code', 'NO_ACCESS');

        Sanctum::actingAs($this->admin);
        $this->patchJson("/api/v1/admin/conference-teams/{$transport->id}", ['access' => ['arrivals']])->assertOk();

        Sanctum::actingAs($vol);
        $this->getJson('/api/v1/me/seva?event_id='.$this->event->id)->assertJsonPath('data.places.0.tools', ['arrivals']);
        $r = $this->getJson("/api/v1/conference-teams/{$transport->id}/delegates")->assertOk()
            ->assertJsonPath('meta.view', 'arrivals')->assertJsonCount(1, 'data')
            ->assertJsonPath('data.0.name', 'Anu')->assertJsonPath('data.0.travel.mode', 'train')->assertJsonPath('data.0.travel.arrival_point', 'Secunderabad Station');
        $this->getJson("/api/v1/conference-teams/{$transport->id}/delegates?view=delegates")->assertStatus(403);

        // Food volunteers still cannot.
        Sanctum::actingAs($cook);
        $this->getJson("/api/v1/conference-teams/{$transport->id}/delegates")->assertStatus(403);
        $this->getJson("/api/v1/conference-teams/{$food->id}/delegates")->assertStatus(403);
    }

    public function test_people_added_by_phone_are_told_when_they_sign_up(): void
    {
        $ghat = EventTeam::create(['event_id' => $this->event->id, 'kind' => 'ghat', 'name' => 'Karyalaya']);
        EventTeamMember::create(['team_id' => $ghat->id, 'name' => 'Kiran', 'role' => 'member', 'mobile' => '9700000099']);
        $this->postJson('/api/v1/auth/send-otp', ['mobile' => '9700000099'])->assertOk();
        $this->postJson('/api/v1/auth/register', ['mobile' => '9700000099', 'code' => '123456', 'name' => 'Kiran'])->assertOk();
        $u = User::where('mobile', '+919700000099')->first();
        $this->assertSame(1, AppNotification::where('user_id', $u->id)->where('type', 'team_added')->count());
    }

    public function test_admin_removes_a_delegate_exports_lists_and_looks_people_up(): void
    {
        $anu = $this->delegate('Anu', '+919700000004', 'train');
        $reg = EventRegistration::where('user_id', $anu->id)->first();
        $this->person('Plain', '+919700000006');
        Sanctum::actingAs($this->admin);

        // Export: delegates as CSV with travel, everyone as rows for PDF.
        $csv = $this->get('/api/v1/admin/accounts/export?status=delegate&format=csv')->assertOk()->streamedContent();
        $this->assertStringContainsString('Train / bus / flight', $csv);
        $this->assertStringContainsString('12723 Telangana Exp', $csv);
        $this->assertStringNotContainsString('Plain', $csv);
        $all = $this->getJson('/api/v1/admin/accounts/export?format=json')->assertOk();
        $this->assertGreaterThanOrEqual(3, $all->json('data.total'));

        // Lookup for guide contacts.
        $this->getJson('/api/v1/admin/people/lookup?q=9700000004')->assertOk()->assertJsonPath('data.name', 'Anu');
        $this->getJson('/api/v1/admin/people/lookup?q=ABVP-T-'.str_pad((string) $anu->id, 6, '0', STR_PAD_LEFT))->assertOk()->assertJsonPath('data.mobile', '+919700000004');
        $this->getJson('/api/v1/admin/people/lookup?q=0000000')->assertNotFound();

        // Remove from the delegate list: told why, gone from the delegate export.
        $this->postJson("/api/v1/admin/events/{$this->event->id}/registrations/{$reg->id}/remove", ['reason' => 'Duplicate entry'])->assertOk()->assertJsonPath('data.status', 'cancelled');
        $this->assertSame(1, AppNotification::where('user_id', $anu->id)->where('title', 'like', 'Removed from%')->count());
        $this->postJson("/api/v1/admin/events/{$this->event->id}/registrations/{$reg->id}/remove")->assertStatus(422);
        $this->assertStringNotContainsString('Anu', $this->get('/api/v1/admin/accounts/export?status=delegate')->streamedContent());
    }
}
