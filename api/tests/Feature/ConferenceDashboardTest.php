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

    public function test_a_hostel_added_under_stay_is_the_accommodation_page_and_delegates_see_their_room(): void
    {
        $event = $this->event();
        $admin = $this->person('+919876500109', 'State admin');
        RoleAssignment::create(['user_id' => $admin->id, 'role' => 'super_admin', 'org_unit_id' => OrgUnit::where('type', 'national')->value('id')]);
        $rahul = $this->person('+919876500101', 'Rahul Sharma');
        $this->register($event, $rahul, 'Telangana', 'male', false);

        Sanctum::actingAs($admin);
        $stayId = $this->postJson("/api/v1/admin/events/{$event->id}/stays", ['name' => 'Boys Hostel', 'address' => 'OU Campus', 'for_gender' => 'any', 'room_prefix' => 'Room', 'room_count' => 2, 'beds_per_room' => 4])
            ->assertCreated()->json('data.id');

        // Its guide page is there already, linked; it cannot be deleted from the guide.
        $guide = collect($this->getJson("/api/v1/admin/events/{$event->id}/guide")->json('data.items'))->firstWhere('stay_id', $stayId);
        $this->assertSame('Boys Hostel', $guide['title']);
        $this->assertSame(8, $guide['stay']['beds']);
        $this->deleteJson("/api/v1/admin/guide-items/{$guide['id']}")->assertStatus(422);
        $this->patchJson("/api/v1/admin/guide-items/{$guide['id']}", ['title' => 'Boys Hostel', 'region' => 'Telangana',
            'contacts' => [['name' => 'Ramesh', 'role' => 'Stay Pramukh', 'phone' => '9000000099', 'is_lead' => true]]])->assertOk();

        $room = \App\Models\EventRoom::where('stay_id', $stayId)->orderBy('id')->first();
        $this->postJson("/api/v1/admin/events/{$event->id}/rooms/{$room->id}/allocate", ['member_id' => $rahul->profile->member_id])->assertCreated();

        // Rahul sees his room and the Pramukh to call, on the guide and on Accommodation.
        Sanctum::actingAs($rahul);
        $hub = $this->getJson("/api/v1/events/{$event->id}/guide")->assertOk()->json('data');
        $this->assertSame('Room 1', $hub['my_room']['room']);
        $this->assertSame('Ramesh', $hub['my_room']['item']['contacts'][0]['name']);
        $this->assertSame($guide['id'], $hub['my_stays'][0]['id']);
        $this->assertCount(1, $hub['my_stays']);
        $this->getJson("/api/v1/events/{$event->id}/guide/stay")->assertJsonPath('meta.my_room.stay', 'Boys Hostel');

        // Removing the hostel removes its page too.
        Sanctum::actingAs($admin);
        $this->deleteJson("/api/v1/admin/events/{$event->id}/stays/{$stayId}")->assertOk();
        $this->assertNull(GuideItem::find($guide['id']));
    }

    public function test_a_hostel_is_for_several_prants_chosen_under_stay(): void
    {
        $event = $this->event();
        $admin = $this->person('+919876500109', 'State admin');
        RoleAssignment::create(['user_id' => $admin->id, 'role' => 'super_admin', 'org_unit_id' => OrgUnit::where('type', 'national')->value('id')]);
        $rahul = $this->person('+919876500101', 'Rahul Sharma');
        $this->register($event, $rahul, 'Karnataka', 'male', false);
        \App\Models\EventTravel::where('event_id', $event->id)->update(['needs_stay' => true]);

        Sanctum::actingAs($admin);
        // A general hostel first, then one kept for two prants.
        $this->postJson("/api/v1/admin/events/{$event->id}/stays", ['name' => 'Hall A', 'for_gender' => 'any', 'room_prefix' => 'Room', 'room_count' => 1, 'beds_per_room' => 4])->assertCreated();
        $stayId = $this->postJson("/api/v1/admin/events/{$event->id}/stays", ['name' => 'South Hostel', 'for_gender' => 'any', 'room_prefix' => 'Room', 'room_count' => 1, 'beds_per_room' => 4,
            'prants' => ['Telangana', ' Telangana ', 'Andhra Pradesh', '']])->assertCreated()->json('data.id');
        $place = collect($this->getJson("/api/v1/admin/events/{$event->id}/logistics")->assertOk()->json('data.stay.places'))->firstWhere('id', $stayId);
        $this->assertSame(['Telangana', 'Andhra Pradesh'], $place['prants']);

        // Changing the prants later reaches the guide page.
        $this->patchJson("/api/v1/admin/events/{$event->id}/stays/{$stayId}", ['prants' => ['Telangana', 'Karnataka']])->assertOk();
        $guide = collect($this->getJson("/api/v1/admin/events/{$event->id}/guide")->json('data.items'))->firstWhere('stay_id', $stayId);
        $this->assertSame(['Telangana', 'Karnataka'], $guide['stay']['prants']);
        $this->assertSame(['Telangana', 'Karnataka'], $guide['regions']);
        // Renaming the place (with its address and who stays) also renames its guide page.
        $this->patchJson("/api/v1/admin/events/{$event->id}/stays/{$stayId}", ['name' => 'South Hostel Block A', 'address' => 'Near Gate 2', 'for_gender' => 'female', 'prants' => ['Telangana', 'Karnataka']])->assertOk();
        $this->assertSame('South Hostel Block A', GuideItem::find($guide['id'])->title);
        $this->assertSame('Near Gate 2', GuideItem::find($guide['id'])->location);
        $place = collect($this->getJson("/api/v1/admin/events/{$event->id}/logistics")->json('data.stay.places'))->firstWhere('id', $stayId);
        $this->assertSame(['South Hostel Block A', 'female'], [$place['name'], $place['for_gender']]);
        $this->patchJson("/api/v1/admin/events/{$event->id}/stays/{$stayId}", ['for_gender' => 'any'])->assertOk();
        // The guide editor cannot change a linked hostel's prants, and does not ask for one.
        $this->patchJson("/api/v1/admin/guide-items/{$guide['id']}", ['title' => 'South Hostel', 'region' => 'Kerala'])->assertOk();
        $this->assertSame('Telangana', GuideItem::find($guide['id'])->region);

        // Delegates find it under each prant.
        $section = $this->getJson("/api/v1/events/{$event->id}/guide/stay")->assertOk();
        $this->assertEqualsCanonicalizing(['Telangana', 'Karnataka'], collect($section->json('data'))->where('id', $guide['id'])->pluck('region')->all());
        $this->assertEqualsCanonicalizing(['Karnataka', 'Telangana'], collect($section->json('meta.regions'))->pluck('region')->all());

        // Automatic allocation puts Rahul (Karnataka) in the hostel kept for Karnataka, not the first free one.
        $this->postJson("/api/v1/admin/events/{$event->id}/stays/auto-allocate")->assertOk()->assertJsonPath('data.allocated', 1);
        $this->assertSame($stayId, \App\Models\RoomAllocation::where('user_id', $rahul->id)->first()->room->stay_id);

        Sanctum::actingAs($rahul);
        $this->assertSame([$guide['id']], collect($this->getJson("/api/v1/events/{$event->id}/guide")->json('data.my_stays'))->pluck('id')->all());
    }

    public function test_meals_and_vehicles_use_the_guide_places_and_a_karyakarta_in_charge(): void
    {
        $event = $this->event();
        $admin = $this->person('+919876500109', 'State admin');
        RoleAssignment::create(['user_id' => $admin->id, 'role' => 'super_admin', 'org_unit_id' => OrgUnit::where('type', 'national')->value('id')]);
        $suresh = $this->person('+919876500105', 'Suresh Rao');
        Sanctum::actingAs($admin);

        $hall = GuideItem::create(['event_id' => $event->id, 'kind' => 'food', 'title' => 'Annapurna Hall']);
        $station = GuideItem::create(['event_id' => $event->id, 'kind' => 'arrival', 'title' => 'Secunderabad Station']);
        $o = $this->getJson("/api/v1/admin/events/{$event->id}/logistics")->assertOk()->json('data');
        $this->assertSame('Annapurna Hall', $o['food_places'][0]['title']);
        $this->assertSame('Secunderabad Station', $o['pickup_points'][0]['title']);

        // A meal at a guide place shows on that Food page; a new place typed in is added to the guide.
        $start = now()->addDays(10)->setTime(7, 0);
        $breakfastId = $this->postJson("/api/v1/admin/events/{$event->id}/meal-sessions", ['name' => 'Day 1 Breakfast', 'place_id' => $hall->id,
            'menu' => "Idli\n- Sambar\n\n  Coconut chutney ",
            'starts_at' => $start->toIso8601String(), 'ends_at' => $start->copy()->addHours(2)->toIso8601String()])->assertCreated()->json('data.id');
        $newId = $this->postJson("/api/v1/admin/events/{$event->id}/meal-sessions", ['name' => 'Day 1 Lunch', 'location' => 'Dining Hall B',
            'starts_at' => $start->copy()->setTime(12, 30)->toIso8601String(), 'ends_at' => $start->copy()->setTime(14, 30)->toIso8601String()])->assertCreated()->json('data.place_id');
        $this->assertSame('food', GuideItem::find($newId)->kind);
        $food = collect($this->getJson("/api/v1/events/{$event->id}/guide/food")->assertOk()->json('data'))->keyBy('title');
        $this->assertSame('Day 1 Breakfast', $food['Annapurna Hall']['meals'][0]['name']);
        $this->assertSame('Day 1 Lunch', $food['Dining Hall B']['meals'][0]['name']);
        // The menu: one dish per line, cleaned, on the place page and in the day-by-day menu.
        $this->assertSame(['Idli', 'Sambar', 'Coconut chutney'], $food['Annapurna Hall']['meals'][0]['menu']);
        $menu = $this->getJson("/api/v1/events/{$event->id}/guide/food")->json('meta.menu');
        $this->assertSame(['Day 1 Breakfast', 'Day 1 Lunch'], array_column($menu, 'name'));
        $this->assertSame('Annapurna Hall', $menu[0]['place']);
        // Admin changes the menu later.
        $this->patchJson("/api/v1/admin/events/{$event->id}/meal-sessions/{$breakfastId}", ['menu' => "Poha\nTea"])->assertOk();
        $this->assertSame(['Poha', 'Tea'], $this->getJson("/api/v1/events/{$event->id}/guide/food")->json('meta.menu.0.menu'));
        $this->postJson("/api/v1/admin/events/{$event->id}/meal-sessions", ['name' => 'X', 'place_id' => $station->id,
            'starts_at' => $start->toIso8601String(), 'ends_at' => $start->copy()->addHour()->toIso8601String()])->assertStatus(422);

        // A vehicle leaves from a Transport point and is looked after by a karyakarta found by member ID.
        $this->postJson("/api/v1/admin/events/{$event->id}/vehicles", ['name' => 'Bus 1', 'capacity' => 40, 'vehicle_number' => 'ts 09 ab 1234',
            'pickup_id' => $station->id, 'incharge_member_id' => $suresh->profile->member_id])->assertCreated();
        // Or by a name and phone typed in.
        $this->postJson("/api/v1/admin/events/{$event->id}/vehicles", ['name' => 'Van 2', 'capacity' => 8,
            'incharge_name' => 'Kiran', 'incharge_phone' => '9000000011'])->assertCreated();
        $this->postJson("/api/v1/admin/events/{$event->id}/vehicles", ['name' => 'Van 3', 'capacity' => 8, 'incharge_member_id' => 'ABVP-NOPE-1'])->assertStatus(422);

        $v = collect($this->getJson("/api/v1/admin/events/{$event->id}/logistics")->json('data.vehicles'))->keyBy('name');
        $this->assertSame('TS 09 AB 1234', $v['Bus 1']['vehicle_number']);
        $this->assertSame('Secunderabad Station', $v['Bus 1']['pickup_point']);
        $this->assertSame($station->id, $v['Bus 1']['pickup_id']);
        $this->assertSame('Suresh Rao', $v['Bus 1']['incharge_name']);
        $this->assertSame($suresh->mobile, $v['Bus 1']['incharge_phone']);
        $this->assertSame($suresh->profile->member_id, $v['Bus 1']['incharge_member_id']);
        $this->assertSame('Kiran', $v['Van 2']['incharge_name']);
    }

    public function test_everyone_is_picked_up_unless_they_come_in_their_own_vehicle(): void
    {
        $event = $this->event();
        $form = fn (User $u, string $mode) => [
            'first_name' => explode(' ', $u->name)[0], 'surname' => 'X', 'mobile' => substr($u->mobile, -10), 'gender' => 'male', 'prant' => 'Telangana',
            'responsibility' => 'Karyakarta', 'mode' => $mode, 'arrival_point' => 'RGI Airport',
            'arriving_at' => now()->addDays(9)->toIso8601String(), 'departing_at' => now()->addDays(12)->toIso8601String(),
        ];
        $flyer = $this->person('+919876500101', 'Rahul Sharma');
        $driver = $this->person('+919876500102', 'Kiran Rao');
        // The website form does not send needs_pickup.
        Sanctum::actingAs($flyer);
        $this->putJson("/api/v1/events/{$event->id}/delegate", $form($flyer, 'flight'))->assertCreated();
        Sanctum::actingAs($driver);
        $this->putJson("/api/v1/events/{$event->id}/delegate", $form($driver, 'own') + ['needs_pickup' => true])->assertCreated();

        $this->assertTrue((bool) \App\Models\EventTravel::where('user_id', $flyer->id)->value('needs_pickup'));
        $this->assertFalse((bool) \App\Models\EventTravel::where('user_id', $driver->id)->value('needs_pickup'));

        // Organisers can still put anyone in a vehicle.
        $admin = $this->person('+919876500109', 'State admin');
        RoleAssignment::create(['user_id' => $admin->id, 'role' => 'super_admin', 'org_unit_id' => OrgUnit::where('type', 'national')->value('id')]);
        Sanctum::actingAs($admin);
        $van = EventVehicle::create(['event_id' => $event->id, 'name' => 'Van 1', 'capacity' => 8]);
        $tid = \App\Models\EventTravel::where('user_id', $driver->id)->value('id');
        $this->postJson("/api/v1/admin/events/{$event->id}/arrivals/assign", ['vehicle_id' => $van->id, 'travel_ids' => [$tid]])->assertOk();
        $this->assertTrue((bool) \App\Models\EventTravel::find($tid)->needs_pickup);

        // The delegate sees their pickup at the top of Transport.
        Sanctum::actingAs($flyer);
        $this->getJson("/api/v1/events/{$event->id}/guide/arrival")->assertJsonPath('meta.my_pickup.status', 'waiting')
            ->assertJsonPath('meta.my_pickup.arrival_point', 'RGI Airport');
        $van->update(['vehicle_number' => 'TS09AB1234', 'pickup_point' => 'Gate 2', 'driver_name' => 'Suresh', 'driver_phone' => '9000000011']);
        Sanctum::actingAs($admin);
        $this->postJson("/api/v1/admin/events/{$event->id}/arrivals/assign", ['vehicle_id' => $van->id, 'travel_ids' => [\App\Models\EventTravel::where('user_id', $flyer->id)->value('id')]])->assertOk();
        Sanctum::actingAs($flyer);
        $this->getJson("/api/v1/events/{$event->id}/guide/arrival")->assertOk()
            ->assertJsonPath('meta.my_pickup.status', 'assigned')
            ->assertJsonPath('meta.my_pickup.vehicle.number', 'TS09AB1234')
            ->assertJsonPath('meta.my_pickup.vehicle.pickup_point', 'Gate 2')
            ->assertJsonPath('meta.my_pickup.vehicle.incharge_name', 'Suresh');
    }

    public function test_the_karyakarta_in_charge_sees_the_passengers_and_marks_them_picked_up(): void
    {
        $event = $this->event();
        $admin = $this->person('+919876500109', 'State admin');
        RoleAssignment::create(['user_id' => $admin->id, 'role' => 'super_admin', 'org_unit_id' => OrgUnit::where('type', 'national')->value('id')]);
        $rahul = $this->person('+919876500101', 'Rahul Sharma');
        $this->register($event, $rahul, 'Telangana', 'male', true);
        $suresh = $this->person('+919876500105', 'Suresh Rao');   // in charge by member ID
        $kiran = $this->person('+919876500106', 'Kiran Kumar');   // in charge by a typed phone
        $other = $this->person('+919876500107', 'Someone Else');

        Sanctum::actingAs($admin);
        $bus = $this->postJson("/api/v1/admin/events/{$event->id}/vehicles", ['name' => 'Bus 1', 'capacity' => 40, 'vehicle_number' => 'TS09AB1234',
            'pickup_point' => 'RGI Airport', 'incharge_member_id' => $suresh->profile->member_id])->assertCreated()->json('data.id');
        $this->postJson("/api/v1/admin/events/{$event->id}/vehicles", ['name' => 'Van 2', 'capacity' => 8,
            'incharge_name' => 'Kiran', 'incharge_phone' => '98765 00106'])->assertCreated();
        $tid = \App\Models\EventTravel::where('user_id', $rahul->id)->value('id');
        $this->postJson("/api/v1/admin/events/{$event->id}/arrivals/assign", ['vehicle_id' => $bus, 'travel_ids' => [$tid]])->assertOk();

        Sanctum::actingAs($suresh);
        $mine = $this->getJson('/api/v1/me/vehicles')->assertOk()->json('data');
        $this->assertCount(1, $mine);
        $this->assertSame('TS09AB1234', $mine[0]['number']);
        $this->assertSame('Rahul Sharma', $mine[0]['passengers'][0]['name']);
        $this->assertSame($rahul->mobile, $mine[0]['passengers'][0]['mobile']);
        $this->postJson("/api/v1/me/vehicles/{$bus}/passengers/{$tid}", ['picked_up' => true])->assertOk();
        $this->assertSame('picked_up', \App\Models\EventTravel::find($tid)->pickup_status);
        $this->postJson("/api/v1/me/vehicles/{$bus}/passengers/{$tid}", ['picked_up' => false])->assertOk();
        $this->assertSame('assigned', \App\Models\EventTravel::find($tid)->pickup_status);

        Sanctum::actingAs($kiran);
        $this->assertSame(['Van 2'], collect($this->getJson('/api/v1/me/vehicles')->json('data'))->pluck('name')->all());
        $this->postJson("/api/v1/me/vehicles/{$bus}/passengers/{$tid}", ['picked_up' => true])->assertForbidden();

        Sanctum::actingAs($other);
        $this->assertSame([], $this->getJson('/api/v1/me/vehicles')->json('data'));
    }

    public function test_tasks_go_to_conference_team_members_and_report_to_the_pramukh(): void
    {
        $event = $this->event();
        $admin = $this->person('+919876500109', 'State admin');
        RoleAssignment::create(['user_id' => $admin->id, 'role' => 'super_admin', 'org_unit_id' => OrgUnit::where('type', 'national')->value('id')]);
        $pramukh = $this->person('+919876500111', 'Parking Pramukh');
        $vol = $this->person('+919876500112', 'Parking Volunteer');
        $ghat = \App\Models\EventTeam::create(['event_id' => $event->id, 'kind' => 'ghat', 'name' => 'Adhiveshan Parisar']);
        $parking = \App\Models\EventTeam::create(['event_id' => $event->id, 'kind' => 'department', 'parent_id' => $ghat->id, 'name' => 'Parking']);
        \App\Models\EventTeamMember::create(['team_id' => $parking->id, 'user_id' => $pramukh->id, 'name' => 'Parking Pramukh', 'role' => 'pramukh']);
        $m = \App\Models\EventTeamMember::create(['team_id' => $parking->id, 'user_id' => $vol->id, 'name' => 'Parking Volunteer', 'role' => 'volunteer']);
        $off = \App\Models\EventTeamMember::create(['team_id' => $parking->id, 'name' => 'Not in app', 'mobile' => '+919876500113', 'role' => 'volunteer']);

        Sanctum::actingAs($admin);
        $tree = $this->getJson("/api/v1/admin/events/{$event->id}/teams")->assertOk()->json('data');
        $this->assertSame('Adhiveshan Parisar', $tree[0]['name']);
        $this->assertSame('Parking', $tree[0]['departments'][0]['name']);
        $this->assertSame('Parking Pramukh', $tree[0]['departments'][0]['heads'][0]['name']);

        $task = ['title' => 'Gate 2 parking', 'team_id' => $parking->id, 'starts_at' => now()->addDays(10)->toIso8601String(), 'ends_at' => now()->addDays(10)->addHours(4)->toIso8601String()];
        $this->postJson("/api/v1/admin/events/{$event->id}/duties", $task + ['team_member_ids' => [$off->id]])->assertStatus(422);
        $this->postJson("/api/v1/admin/events/{$event->id}/duties", $task + ['team_member_ids' => [$m->id]])->assertCreated();
        $duty = \App\Models\EventDuty::first();
        $this->assertSame($vol->id, $duty->assignee_id);
        $this->assertSame($pramukh->id, $duty->reporting_user_id);
        $this->assertSame(1, $this->getJson("/api/v1/admin/events/{$event->id}/teams")->json('data.0.duties'));
    }
}
