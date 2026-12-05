<?php

namespace Tests\Feature;

use App\Models\Event;
use App\Models\EventRoom;
use App\Models\EventStay;
use App\Models\EventTravel;
use App\Models\EventVehicle;
use App\Models\GuideItem;
use App\Models\MemberProfile;
use App\Models\OrgUnit;
use App\Models\RoleAssignment;
use App\Models\User;
use Database\Seeders\DatabaseSeeder;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Facades\Storage;
use Laravel\Sanctum\Sanctum;
use Tests\TestCase;

class ConferenceDashboardTest extends TestCase
{
    use RefreshDatabase;

    protected function setUp(): void
    {
        parent::setUp();
        $this->seed(DatabaseSeeder::class);
    }

    private function person(string $mobile, string $name): User
    {
        $u = User::create(['mobile' => $mobile, 'name' => $name]);
        $p = new MemberProfile(['full_name' => $name, 'org_unit_id' => OrgUnit::where('name', 'Hyderabad')->value('id')]);
        $p->user_id = $u->id;
        $p->member_id = 'ABVP-T-'.substr($mobile, -6);
        $p->membership_status = 'approved';
        $p->save();

        return $u;
    }

    private function event(): Event
    {
        $organiser = User::create(['mobile' => '+919999900001']);
        $event = Event::create([
            'title' => 'Rashtriya Adhiveshan', 'category' => 'conference', 'venue' => 'Bhagyanagar',
            'starts_at' => now()->addDays(10), 'ends_at' => now()->addDays(13), 'capacity' => 100,
            'org_unit_id' => OrgUnit::where('name', 'Telangana')->value('id'), 'organiser_id' => $organiser->id,
            'guide_enabled' => true, 'delegate_registration_open' => true,
        ]);
        $event->forceFill(['status' => 'published', 'published_at' => now()])->save();

        return $event;
    }

    private function register(Event $event, User $u, string $prant, string $gender, bool $pickup): void
    {
        Sanctum::actingAs($u);
        $this->putJson("/api/v1/events/{$event->id}/delegate", [
            'first_name' => explode(' ', $u->name)[0], 'surname' => 'X', 'mobile' => substr($u->mobile, -10), 'gender' => $gender, 'prant' => $prant,
            'responsibility' => 'Karyakarta', 'mode' => 'train', 'reference' => '12723', 'needs_pickup' => $pickup,
            'arriving_at' => now()->addDays(9)->setTime(6, 30)->toIso8601String(), 'arrival_point' => 'Secunderabad Station',
            'departing_at' => now()->addDays(13)->setTime(20, 0)->toIso8601String(),
        ])->assertCreated();
    }

    public function test_coordinators_see_the_conference_dashboard_and_download_excel(): void
    {
        $event = $this->event();
        $a = $this->person('+919876500101', 'Rahul Sharma');
        $b = $this->person('+919876500102', 'Priya Reddy');
        $c = $this->person('+919876500103', 'Amit Patil');
        $this->register($event, $a, 'Telangana', 'male', true);
        $this->register($event, $b, 'Telangana', 'female', true);
        $this->register($event, $c, 'Devgiri', 'male', false);

        $stay = EventStay::create(['event_id' => $event->id, 'name' => 'Boys Hostel', 'for_gender' => 'male']);
        EventRoom::create(['stay_id' => $stay->id, 'name' => 'Room 1', 'capacity' => 4]);
        $van = EventVehicle::create(['event_id' => $event->id, 'name' => 'Van 1', 'capacity' => 8, 'pickup_point' => 'Gate 2']);
        EventTravel::where('user_id', $a->id)->update(['vehicle_id' => $van->id]);

        // An ordinary member cannot see it.
        Sanctum::actingAs($a);
        $this->getJson("/api/v1/admin/events/{$event->id}/dashboard")->assertForbidden();

        $admin = $this->person('+919876500109', 'State admin');
        RoleAssignment::create(['user_id' => $admin->id, 'role' => 'super_admin', 'org_unit_id' => OrgUnit::where('type', 'national')->value('id')]);
        Sanctum::actingAs($admin);

        $d = $this->getJson("/api/v1/admin/events/{$event->id}/dashboard")->assertOk()->json('data');
        $this->assertSame(3, $d['summary']['confirmed']);
        $this->assertSame(2, $d['summary']['states']);
        $this->assertSame(4, $d['summary']['beds_free']);
        $this->assertSame(7, $d['summary']['seats_left']);
        $this->assertSame(2, $d['summary']['pickups_waiting']);
        $this->assertSame(1, $d['summary']['pickups_unassigned']);
        $this->assertSame('Telangana', $d['by_state'][0]['state']);
        $this->assertSame(2, $d['by_state'][0]['confirmed']);
        $this->assertSame(1, $d['by_state'][0]['female']);
        $this->assertSame(3, collect($d['arrivals'])->sum('expected'));

        // One part, or the whole workbook.
        $res = $this->get("/api/v1/admin/events/{$event->id}/dashboard/export?part=pickups")->assertOk();
        $this->assertStringContainsString('spreadsheetml', $res->headers->get('Content-Type'));
        $file = tempnam(sys_get_temp_dir(), 'x');
        file_put_contents($file, $res->getContent());
        $zip = new \ZipArchive;
        $this->assertTrue($zip->open($file) === true);
        $sheet = $zip->getFromName('xl/worksheets/sheet1.xml');
        $this->assertStringContainsString('Rahul', $sheet);
        $this->assertStringNotContainsString('Amit', $sheet);
        $zip->close();

        $all = $this->get("/api/v1/admin/events/{$event->id}/dashboard/export")->assertOk();
        file_put_contents($file, $all->getContent());
        $zip->open($file);
        $this->assertStringContainsString('All delegates', $zip->getFromName('xl/workbook.xml'));
        $this->assertNotFalse($zip->getFromName('xl/worksheets/sheet7.xml'));
        $zip->close();
        @unlink($file);
    }

    public function test_organisers_put_places_on_the_campus_map(): void
    {
        Storage::fake(config('abvp.media_disk'));
        $event = $this->event();
        $admin = $this->person('+919876500109', 'State admin');
        RoleAssignment::create(['user_id' => $admin->id, 'role' => 'super_admin', 'org_unit_id' => OrgUnit::where('type', 'national')->value('id')]);
        Sanctum::actingAs($admin);
        $hall = GuideItem::create(['event_id' => $event->id, 'kind' => 'session', 'title' => 'Main hall', 'sort' => 1]);

        $this->putJson("/api/v1/admin/guide-items/{$hall->id}/pin", ['x' => 40, 'y' => 60])->assertStatus(422);

        $map = $this->post("/api/v1/admin/events/{$event->id}/guide/campus-map", ['map' => UploadedFile::fake()->image('campus.png', 1600, 1000)])
            ->assertOk()->json('data.campus_map');
        $this->assertSame(1600, $map['width']);

        $this->putJson("/api/v1/admin/guide-items/{$hall->id}/pin", ['x' => 140, 'y' => 60])->assertStatus(422);
        $this->putJson("/api/v1/admin/guide-items/{$hall->id}/pin", ['x' => 40.5, 'y' => 60])->assertOk();

        // Everyone opening the guide sees the map with the pin.
        auth()->forgetGuards();
        $hub = $this->getJson("/api/v1/events/{$event->id}/guide")->assertOk()->json('data.campus_map');
        $this->assertSame('Main hall', $hub['pins'][0]['title']);
        $this->assertEquals(40.5, $hub['pins'][0]['x']);
        $this->assertSame('Sessions', $hub['pins'][0]['section']);

        Sanctum::actingAs($admin);
        $this->deleteJson("/api/v1/admin/events/{$event->id}/guide/campus-map")->assertOk();
        $this->assertNull($hall->fresh()->map_x);
    }
}
