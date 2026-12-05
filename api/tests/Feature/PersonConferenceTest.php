<?php

namespace Tests\Feature;

use App\Models\AppNotification;
use App\Models\Event;
use App\Models\EventRegistration;
use App\Models\EventRoom;
use App\Models\EventStay;
use App\Models\EventTeam;
use App\Models\EventTeamMember;
use App\Models\EventTravel;
use App\Models\EventVehicle;
use App\Models\MemberProfile;
use App\Models\OrgUnit;
use App\Models\RoleAssignment;
use App\Models\RoomAllocation;
use App\Models\User;
use Database\Seeders\DatabaseSeeder;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Laravel\Sanctum\Sanctum;
use Tests\TestCase;

class PersonConferenceTest extends TestCase
{
    use RefreshDatabase;

    protected function setUp(): void
    {
        parent::setUp();
        $this->seed(DatabaseSeeder::class);
    }

    private function person(string $mobile, string $name, string $unit = 'Hyderabad', ?string $memberId = null): User
    {
        $u = User::create(['mobile' => $mobile, 'name' => $name]);
        $p = new MemberProfile(['full_name' => $name, 'org_unit_id' => OrgUnit::where('name', $unit)->value('id')]);
        $p->user_id = $u->id;
        $p->member_id = $memberId ?? 'ABVP-T-'.substr($mobile, -6);
        $p->membership_status = 'approved';
        $p->save();

        return $u;
    }

    public function test_admins_take_delegates_off_the_list_give_a_bed_and_arrange_the_pickup(): void
    {
        $organiser = User::create(['mobile' => '+919999900001']);
        $event = Event::create([
            'title' => 'Rashtriya Adhiveshan', 'category' => 'conference', 'venue' => 'Bhagyanagar',
            'starts_at' => now()->addDays(10), 'ends_at' => now()->addDays(13), 'capacity' => 100,
            'org_unit_id' => OrgUnit::where('name', 'Telangana')->value('id'), 'organiser_id' => $organiser->id,
            'guide_enabled' => true, 'delegate_registration_open' => true,
        ]);
        $event->forceFill(['status' => 'published', 'published_at' => now()])->save();

        $delegate = $this->person('+919876500101', 'Rahul Sharma');
        Sanctum::actingAs($delegate);
        $this->putJson("/api/v1/events/{$event->id}/delegate", [
            'first_name' => 'Rahul', 'surname' => 'Sharma', 'mobile' => '9876500101', 'gender' => 'male', 'prant' => 'Telangana',
            'responsibility' => 'Karyakarta', 'mode' => 'train', 'reference' => '12723',
            'arriving_at' => now()->addDays(9)->setTime(6, 30)->toIso8601String(), 'arrival_point' => 'Secunderabad Station',
            'departing_at' => now()->addDays(13)->setTime(20, 0)->toIso8601String(),
        ])->assertCreated();

        $driver = $this->person('+919876500102', 'Vikram Driver', 'Hyderabad', 'ABVP-T-DRIVE1');
        $team = EventTeam::create(['event_id' => $event->id, 'kind' => 'department', 'name' => 'Transport', 'access' => ['arrivals']]);
        EventTeamMember::create(['team_id' => $team->id, 'user_id' => $driver->id, 'name' => 'Vikram Driver', 'mobile' => '+919876500102', 'role' => 'member']);
        $stay = EventStay::create(['event_id' => $event->id, 'name' => 'Boys Hostel', 'for_gender' => 'any']);
        $room = EventRoom::create(['stay_id' => $stay->id, 'name' => 'Room 1', 'capacity' => 2]);
        $van = EventVehicle::create(['event_id' => $event->id, 'name' => 'Van 1', 'capacity' => 8, 'pickup_point' => 'Gate 2']);

        // Someone from another district cannot touch it.
        $wgl = $this->person('+919876500103', 'Warangal admin', 'Kakatiya University');
        RoleAssignment::create(['user_id' => $wgl->id, 'role' => 'district_admin', 'org_unit_id' => OrgUnit::where('name', 'Warangal')->value('id')]);
        Sanctum::actingAs($wgl);
        $this->getJson("/api/v1/admin/accounts/{$delegate->id}/conference")->assertStatus(403);

        $admin = $this->person('+919876500104', 'Hyderabad admin');
        RoleAssignment::create(['user_id' => $admin->id, 'role' => 'district_admin', 'org_unit_id' => OrgUnit::where('name', 'Hyderabad')->value('id')]);
        Sanctum::actingAs($admin);
        $this->getJson("/api/v1/admin/accounts/{$delegate->id}/conference")->assertOk()
            ->assertJsonPath('data.registration.on_list', true)
            ->assertJsonPath('data.travel.arrival_point', 'Secunderabad Station')
            ->assertJsonPath('data.options.stays.0.rooms.0.free', 2)
            ->assertJsonPath('data.options.vehicles.0.seats_left', 8)
            ->assertJsonPath('data.options.drivers.0.name', 'Vikram Driver');

        // Bed.
        $this->putJson("/api/v1/admin/accounts/{$delegate->id}/conference/stay", ['room_id' => $room->id])->assertOk()
            ->assertJsonPath('data.stay.place', 'Boys Hostel')->assertJsonPath('data.stay.room', 'Room 1');

        // Pickup: van + the transport volunteer, by member ID; both are told.
        $this->putJson("/api/v1/admin/accounts/{$delegate->id}/conference/pickup", ['needs_pickup' => true, 'vehicle_id' => $van->id, 'pickup_by' => 'ABVP-T-DRIVE1', 'pickup_note' => 'Bike, at platform 1 exit'])
            ->assertOk()->assertJsonPath('data.travel.vehicle.name', 'Van 1')->assertJsonPath('data.travel.pickup_by.name', 'Vikram Driver')
            ->assertJsonPath('data.travel.pickup_status', 'assigned');
        $this->assertSame(1, AppNotification::where('user_id', $delegate->id)->where('title', 'Your pickup is arranged')->count());
        $this->assertSame(1, AppNotification::where('user_id', $driver->id)->where('title', 'Pick up: Rahul Sharma')->count());
        $this->putJson("/api/v1/admin/accounts/{$delegate->id}/conference/pickup", ['needs_pickup' => true, 'pickup_by' => 'NOBODY-1'])->assertStatus(422);

        // The volunteer's page lists who they pick up.
        $this->getJson("/api/v1/admin/accounts/{$driver->id}/conference")->assertJsonPath('data.pickup_duties.0.name', 'Rahul Sharma')
            ->assertJsonPath('data.teams.0.name', 'Transport');

        // Off the list: bed and pickup are freed, and they are told. Then back on.
        $this->postJson("/api/v1/admin/accounts/{$delegate->id}/conference/registration", ['action' => 'remove'])->assertStatus(422);
        $this->postJson("/api/v1/admin/accounts/{$delegate->id}/conference/registration", ['action' => 'remove', 'reason' => 'Duplicate entry'])
            ->assertOk()->assertJsonPath('data.registration.on_list', false)->assertJsonPath('data.stay', null)
            ->assertJsonPath('data.travel.pickup_by', null);
        $this->assertSame(0, RoomAllocation::where('user_id', $delegate->id)->count());
        $this->postJson("/api/v1/admin/accounts/{$delegate->id}/conference/registration", ['action' => 'restore'])
            ->assertOk()->assertJsonPath('data.registration.on_list', true);
        $this->assertSame('registered', EventRegistration::where('user_id', $delegate->id)->value('status'));

        // From the event's list too: remove, then put back.
        $regId = EventRegistration::where('user_id', $delegate->id)->value('id');
        Sanctum::actingAs($organiser);
        RoleAssignment::create(['user_id' => $organiser->id, 'role' => 'super_admin', 'org_unit_id' => OrgUnit::where('name', 'Bharat')->value('id')]);
        $this->postJson("/api/v1/admin/events/{$event->id}/registrations/$regId/restore")->assertStatus(422);
        $this->postJson("/api/v1/admin/events/{$event->id}/registrations/$regId/remove", ['reason' => 'Mistake'])->assertOk();
        $this->postJson("/api/v1/admin/events/{$event->id}/registrations/$regId/restore")->assertOk()->assertJsonPath('data.status', 'registered');
        $this->getJson("/api/v1/admin/events/{$event->id}/registrations")->assertJsonPath('data.0.user_id', $delegate->id);
        Sanctum::actingAs($admin);

        // No pickup needed clears it.
        $this->putJson("/api/v1/admin/accounts/{$delegate->id}/conference/pickup", ['needs_pickup' => false])->assertOk()
            ->assertJsonPath('data.travel.needs_pickup', false);
        $this->assertNull(EventTravel::where('user_id', $delegate->id)->value('vehicle_id'));
    }
}
