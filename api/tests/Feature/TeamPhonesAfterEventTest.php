<?php

namespace Tests\Feature;

use App\Models\Event;
use App\Models\EventTeam;
use App\Models\EventTeamMember;
use App\Models\MemberProfile;
use App\Models\OrgUnit;
use App\Models\RoleAssignment;
use App\Models\User;
use Database\Seeders\DatabaseSeeder;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Laravel\Sanctum\Sanctum;
use Tests\TestCase;

class TeamPhonesAfterEventTest extends TestCase
{
    use RefreshDatabase;

    private function person(string $name, string $mobile): User
    {
        $u = User::create(['mobile' => $mobile, 'name' => $name]);
        $u->forceFill(['status' => 'active'])->save();
        $u->profile()->create(['full_name' => $name, 'membership_status' => MemberProfile::STATUS_APPROVED, 'member_id' => 'ABVP-TS-'.substr($mobile, -6),
            'org_unit_id' => OrgUnit::where('name', 'Telangana')->value('id')]);

        $u->profile->forceFill(['member_id' => 'ABVP-TS-'.substr($mobile, -6)])->save();

        return $u->fresh();
    }

    public function test_conference_team_numbers_hide_one_day_after_the_event(): void
    {
        $this->seed(DatabaseSeeder::class);
        $admin = $this->person('Admin', '+919700000101');
        RoleAssignment::create(['user_id' => $admin->id, 'role' => 'super_admin', 'org_unit_id' => OrgUnit::where('type', 'national')->value('id')]);
        $event = Event::create(['title' => 'Adhiveshan', 'category' => 'conference', 'venue' => 'Hyderabad',
            'starts_at' => now()->subDays(2), 'ends_at' => now()->addDay(), 'org_unit_id' => OrgUnit::where('name', 'Telangana')->value('id'), 'organiser_id' => $admin->id]);
        $event->forceFill(['status' => 'published'])->save();
        $ghat = EventTeam::create(['event_id' => $event->id, 'kind' => 'ghat', 'name' => 'Karyalaya']);
        $vol = $this->person('Anu', '+919700000102');
        EventTeamMember::create(['team_id' => $ghat->id, 'user_id' => $vol->id, 'name' => 'Anu', 'role' => 'ghat_pramukh', 'mobile' => '+919700000102']);
        $member = $this->person('Ravi', '+919700000103');
        $handle = $vol->profile->member_id;

        // During the event: every signed-in member sees the team number.
        Sanctum::actingAs($member);
        $this->getJson("/api/v1/members/$handle")->assertOk()->assertJsonPath('data.mobile', '+919700000102');
        $this->getJson("/api/v1/events/{$event->id}/teams")->assertOk()->assertJsonPath('data.ghats.0.heads.0.mobile', '+919700000102');

        // Two days after it ended: hidden from members, still there for admins.
        $event->forceFill(['ends_at' => now()->subDays(2)])->save();
        $this->getJson("/api/v1/members/$handle")->assertOk()->assertJsonPath('data.mobile', null);
        $this->getJson("/api/v1/events/{$event->id}/teams")->assertOk()->assertJsonPath('data.ghats.0.heads.0.mobile', null);

        Sanctum::actingAs($admin);
        $this->getJson("/api/v1/members/$handle")->assertOk()->assertJsonPath('data.mobile', '+919700000102');
        $this->getJson("/api/v1/events/{$event->id}/teams")->assertOk()->assertJsonPath('data.ghats.0.heads.0.mobile', '+919700000102');
    }
}
