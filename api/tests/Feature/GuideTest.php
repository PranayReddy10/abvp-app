<?php

namespace Tests\Feature;

use App\Models\Event;
use App\Models\EventRegistration;
use App\Models\MemberProfile;
use App\Models\GuideItem;
use App\Models\OrgUnit;
use App\Models\RoleAssignment;
use App\Models\User;
use Database\Seeders\DatabaseSeeder;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Facades\Storage;
use Laravel\Sanctum\Sanctum;
use Tests\TestCase;

class GuideTest extends TestCase
{
    use RefreshDatabase;

    private int $seq = 0;

    protected function setUp(): void
    {
        parent::setUp();
        $this->seed(DatabaseSeeder::class);
        Storage::fake('local');
    }

    private function member(string $name, string $unit = 'Osmania University'): User
    {
        $this->seq++;
        $u = User::create(['mobile' => '+9196000'.str_pad((string) $this->seq, 5, '0', STR_PAD_LEFT)]);
        $p = new MemberProfile(['full_name' => $name, 'org_unit_id' => OrgUnit::where('name', $unit)->value('id')]);
        $p->user_id = $u->id;
        $p->member_id = 'G'.$this->seq;
        $p->membership_status = 'approved';
        $p->save();

        return $u;
    }

    private function admin(): User
    {
        $u = $this->member('Organiser');
        RoleAssignment::create(['user_id' => $u->id, 'role' => 'state_admin', 'org_unit_id' => OrgUnit::where('name', 'Telangana')->value('id')]);

        return $u;
    }

    private function conference(User $organiser): Event
    {
        $e = Event::create([
            'title' => 'Rashtriya Adhiveshan', 'category' => 'conference', 'venue' => 'Adhiveshan Nagar, Hyderabad',
            'starts_at' => now()->addDay(), 'ends_at' => now()->addDays(4), 'org_unit_id' => OrgUnit::where('name', 'Telangana')->value('id'),
            'organiser_id' => $organiser->id, 'capacity' => 5000,
        ]);
        $e->forceFill(['status' => 'published', 'published_at' => now()])->save();

        return $e;
    }

    private function register(User $u, Event $e): void
    {
        EventRegistration::create(['event_id' => $e->id, 'user_id' => $u->id, 'kind' => 'member', 'status' => 'registered']);
    }

    public function test_organiser_builds_the_guide_and_delegates_see_it_with_leads(): void
    {
        $admin = $this->admin();
        $event = $this->conference($admin);
        $lead = $this->member('Akhil Kumar');
        $delegate = $this->member('Rahul Sharma');
        $this->register($delegate, $event);

        Sanctum::actingAs($admin);
        $this->putJson("/api/v1/admin/events/{$event->id}/guide/settings", ['guide_enabled' => true, 'venue_lat' => 17.385, 'venue_lng' => 78.4867, 'helpline_phone' => '1800 123 4567'])
            ->assertOk()->assertJsonPath('data.settings.guide_enabled', true);

        $airport = $this->postJson("/api/v1/admin/events/{$event->id}/guide/items", [
            'kind' => 'arrival', 'title' => 'RGI Airport', 'subtitle' => 'Arrivals, Gate 4', 'lat' => 17.2403, 'lng' => 78.4294,
            'travel_time' => '50 min by shuttle', 'steps' => ['Exit at Gate 4', 'Find the saffron ABVP desk', 'Board the shuttle to the venue', ''],
            'contacts' => [['member_id' => 'NOPE-404', 'role' => 'Desk lead', 'is_lead' => true], ['name' => 'Sai', 'phone' => '9000000002', 'role' => 'Volunteer']],
        ]);
        // An unknown Member ID is refused with a clear message.
        $airport->assertStatus(422);

        $airport = $this->postJson("/api/v1/admin/events/{$event->id}/guide/items", [
            'kind' => 'arrival', 'title' => 'RGI Airport', 'subtitle' => 'Arrivals, Gate 4', 'lat' => 17.2403, 'lng' => 78.4294,
            'travel_time' => '50 min by shuttle', 'steps' => ['Exit at Gate 4', 'Find the saffron ABVP desk', 'Board the shuttle to the venue', ''],
            'contacts' => [['member_id' => $lead->profile->member_id, 'role' => 'Desk lead', 'is_lead' => true], ['name' => 'Sai', 'phone' => '9000000002', 'role' => 'Volunteer']],
        ])->assertCreated()
            ->assertJsonPath('data.contacts.0.name', 'Akhil Kumar')
            ->assertJsonPath('data.contacts.0.is_lead', true)
            ->assertJsonPath('data.steps', ['Exit at Gate 4', 'Find the saffron ABVP desk', 'Board the shuttle to the venue']);
        $this->assertFalse($airport->json('data.distance_is_road'));
        $this->assertEqualsWithDelta(16.4, $airport->json('data.distance_km'), 1.0);
        $this->assertStringContainsString('travelmode=transit', $airport->json('data.directions_url'));

        $this->postJson("/api/v1/admin/events/{$event->id}/guide/items", ['kind' => 'stay', 'title' => 'SVIT Engineering College'])
            ->assertStatus(422)->assertJsonValidationErrors('region', 'error.fields');
        $this->postJson("/api/v1/admin/events/{$event->id}/guide/items", [
            'kind' => 'stay', 'title' => 'SVIT Engineering College', 'region' => 'Konkan (Mumbai)', 'location' => 'Boys hostel, Block B',
            'contacts' => [['name' => 'Saicharan', 'phone' => '9000000003', 'is_lead' => true]],
        ])->assertCreated();
        $this->postJson("/api/v1/admin/events/{$event->id}/guide/items", [
            'kind' => 'stay', 'title' => 'Keshav Hostel', 'region' => 'Telangana', 'tags' => ['Girls'],
        ])->assertCreated();
        $this->postJson("/api/v1/admin/events/{$event->id}/guide/items", [
            'kind' => 'food', 'title' => 'Telangana Ruchulu', 'location' => 'Hall B, Stall 7', 'landmark' => 'Green flag with a lotus', 'color' => '#2E8B57', 'tags' => ['Veg'],
        ])->assertCreated()->assertJsonPath('data.color', '#2E8B57');

        // Delegate: hub, my prant's stay, sections with phones.
        Sanctum::actingAs($delegate);
        // Registered but no form sent yet: the guide does not open by itself.
        $this->getJson('/api/v1/me/guide-events')->assertOk()->assertJsonPath('data.0.open_first', false);
        EventRegistration::where('user_id', $delegate->id)->update(['details' => json_encode(['prant' => 'Telangana'])]);
        $this->getJson('/api/v1/me/guide-events')->assertOk()->assertJsonPath('data.0.event.id', $event->id)->assertJsonPath('data.0.open_first', true);
        // Admin can switch "open the guide first" off.
        $event->forceFill(['guide_open_first' => false])->save();
        $this->getJson('/api/v1/me/guide-events')->assertOk()->assertJsonPath('data.0.open_first', false);
        $event->forceFill(['guide_open_first' => true])->save();
        $hub = $this->getJson("/api/v1/events/{$event->id}/guide")->assertOk()
            ->assertJsonPath('my_region', null)
            ->assertJsonPath('data.event.helpline', '1800 123 4567')
            ->assertJsonPath('data.my_region', 'Telangana')
            ->assertJsonPath('data.my_stays.0.title', 'Keshav Hostel');
        $sections = collect($hub->json('data.sections'))->keyBy('kind');
        $this->assertSame(2, $sections['stay']['count']);
        $this->assertSame(1, $sections['arrival']['count']);
        $this->assertSame('निवास', $sections['stay']['hindi']);

        $stays = $this->getJson("/api/v1/events/{$event->id}/guide/stay")->assertOk();
        $this->assertSame(['Konkan (Mumbai)', 'Telangana'], collect($stays->json('meta.regions'))->pluck('region')->all());
        $this->getJson("/api/v1/events/{$event->id}/guide/arrival")->assertOk()
            ->assertJsonPath('data.0.contacts.0.phone', $lead->mobile)
            ->assertJsonPath('data.0.contacts.1.phone', '9000000002');
        $this->getJson("/api/v1/events/{$event->id}/guide/nonsense")->assertNotFound();
    }

    public function test_home_card_says_which_day_and_the_session_now_and_next(): void
    {
        $this->travelTo(\Illuminate\Support\Carbon::parse('2026-12-26 11:00', 'Asia/Kolkata'));
        $e = $this->conference($this->admin());
        // Starts at 10 AM on 25 Dec, ends 6 PM on 27 Dec (India time): three days, today is day 2.
        $e->forceFill([
            'guide_enabled' => true,
            'starts_at' => \Illuminate\Support\Carbon::parse('2026-12-25 10:00', 'Asia/Kolkata')->utc(),
            'ends_at' => \Illuminate\Support\Carbon::parse('2026-12-27 18:00', 'Asia/Kolkata')->utc(),
        ])->save();
        $at = fn ($t) => \Illuminate\Support\Carbon::parse($t, 'Asia/Kolkata')->utc();
        GuideItem::create(['event_id' => $e->id, 'kind' => 'session', 'title' => 'Opening', 'starts_at' => $at('2026-12-25 10:00'), 'ends_at' => $at('2026-12-25 12:00')]);
        GuideItem::create(['event_id' => $e->id, 'kind' => 'session', 'title' => 'Plenary', 'location' => 'Main hall', 'starts_at' => $at('2026-12-26 10:30'), 'ends_at' => $at('2026-12-26 12:30')]);
        GuideItem::create(['event_id' => $e->id, 'kind' => 'session', 'title' => 'Workshop', 'starts_at' => $at('2026-12-26 14:00')]);

        $this->getJson("/api/v1/events/{$e->id}/now")->assertOk()
            ->assertJsonPath('data.phase', 'live')->assertJsonPath('data.day', 2)->assertJsonPath('data.days', 3)
            ->assertJsonPath('data.now.0.title', 'Plenary')->assertJsonPath('data.now.0.location', 'Main hall')
            ->assertJsonPath('data.next.title', 'Workshop');

        // From midnight of the first day it is live, even before the opening time.
        $this->travelTo($at('2026-12-25 07:00'));
        $this->getJson("/api/v1/events/{$e->id}/now")->assertJsonPath('data.phase', 'live')->assertJsonPath('data.day', 1)
            ->assertJsonPath('data.now', [])->assertJsonPath('data.next.title', 'Opening');
        $this->travelTo($at('2026-12-24 23:00'));
        $this->getJson("/api/v1/events/{$e->id}/now")->assertJsonPath('data.phase', 'before');

        // After it ends: over, and still listed for a day for the thank-you.
        $this->travelTo($at('2026-12-27 20:00'));
        $this->getJson("/api/v1/events/{$e->id}/now")->assertJsonPath('data.phase', 'over')->assertJsonPath('data.next', null);
        $this->getJson('/api/v1/guide/events')->assertJsonPath('data.0.event.id', $e->id);
        $this->travelTo($at('2026-12-28 20:00'));
        $this->getJson('/api/v1/guide/events')->assertJsonCount(0, 'data');
    }

    public function test_anyone_can_open_the_guide_once_it_is_switched_on(): void
    {
        $admin = $this->admin();
        $event = $this->conference($admin);
        $outsider = $this->member('Not registered');

        // Off: hidden from everyone.
        $this->getJson("/api/v1/events/{$event->id}/guide")->assertNotFound();
        $this->getJson('/api/v1/guide/events')->assertOk()->assertJsonCount(0, 'data');

        $event->forceFill(['guide_enabled' => true])->save();

        // A guest with no account and no registration.
        $this->getJson('/api/v1/guide/events')->assertOk()->assertJsonPath('data.0.event.id', $event->id);
        $this->getJson("/api/v1/events/{$event->id}/guide")->assertOk()
            ->assertJsonPath('data.signed_in', false)
            ->assertJsonPath('data.my_region', null)
            ->assertJsonPath('data.open_tickets', 0);
        $this->getJson("/api/v1/events/{$event->id}/guide/food")->assertOk();

        // Signed in but not registered: sees it, gets "my prant", and can raise a support ticket.
        Sanctum::actingAs($outsider);
        $this->getJson('/api/v1/me/guide-events')->assertOk()->assertJsonCount(1, 'data')->assertJsonPath('data.0.open_first', false);
        $this->getJson("/api/v1/events/{$event->id}/guide")->assertOk()->assertJsonPath('data.my_region', 'Telangana');
        $this->postJson("/api/v1/events/{$event->id}/help", ['category' => 'venue', 'message' => 'Where is the Telangana stall?'])->assertCreated();
        $this->getJson("/api/v1/events/{$event->id}/announcements")->assertOk();

        // Drafts never show, even with the switch on.
        $draft = Event::create(['title' => 'Draft', 'category' => 'conference', 'venue' => 'x', 'starts_at' => now()->addDay(), 'ends_at' => now()->addDays(2),
            'org_unit_id' => $event->org_unit_id, 'organiser_id' => $admin->id, 'guide_enabled' => true]);
        $this->getJson("/api/v1/events/{$draft->id}/guide")->assertNotFound();

        // Organisers outside the event's area cannot edit it.
        $other = $this->member('Delhi admin');
        RoleAssignment::create(['user_id' => $other->id, 'role' => 'state_admin', 'org_unit_id' => OrgUnit::where('type', 'state')->where('name', '!=', 'Telangana')->value('id')]);
        Sanctum::actingAs($other);
        $this->getJson("/api/v1/admin/events/{$event->id}/guide")->assertStatus(403);
    }

    public function test_exhibition_items_are_timeline_martyr_or_showcase(): void
    {
        $admin = $this->admin();
        $event = $this->conference($admin);
        Sanctum::actingAs($admin);
        $url = "/api/v1/admin/events/{$event->id}/guide/items";
        $this->postJson($url, ['kind' => 'exhibit', 'variant' => 'martyr', 'title' => 'A Karyakarta', 'region' => '1950 – 1974'])
            ->assertCreated()->assertJsonPath('data.variant', 'martyr')->assertJsonPath('data.region', '1950 – 1974');
        $id = $this->postJson($url, ['kind' => 'exhibit', 'variant' => 'timeline', 'title' => 'ABVP founded', 'region' => '1949'])->json('data.id');
        $this->postJson($url, ['kind' => 'exhibit', 'variant' => 'poster', 'title' => 'X'])->assertStatus(422);
        $this->patchJson("/api/v1/admin/guide-items/{$id}", ['title' => 'ABVP founded', 'variant' => 'showcase'])->assertOk()->assertJsonPath('data.variant', 'showcase');
    }

    public function test_photos_edit_reorder_and_delete(): void
    {
        $admin = $this->admin();
        $event = $this->conference($admin);
        Sanctum::actingAs($admin);
        $a = $this->postJson("/api/v1/admin/events/{$event->id}/guide/items", ['kind' => 'exhibit', 'title' => 'History of Telangana'])->json('data.id');
        $b = $this->postJson("/api/v1/admin/events/{$event->id}/guide/items", ['kind' => 'exhibit', 'title' => 'Martyrs of ABVP'])->json('data.id');

        $this->post("/api/v1/admin/guide-items/{$a}/photos", ['photo' => UploadedFile::fake()->image('a.jpg', 1200, 800)], ['Accept' => 'application/json'])
            ->assertOk()->assertJsonCount(1, 'data.photo_urls');
        $res = $this->post("/api/v1/admin/guide-items/{$a}/photos", ['photo' => UploadedFile::fake()->image('b.jpg')], ['Accept' => 'application/json'])->assertOk();
        $this->get($res->json('data.photo_urls.1'))->assertOk();
        $this->deleteJson("/api/v1/admin/guide-items/{$a}/photos/0")->assertOk()->assertJsonCount(1, 'data.photo_urls');

        $this->patchJson("/api/v1/admin/guide-items/{$a}", ['title' => 'History of Telangana', 'description' => 'From Kakatiyas to today.', 'color' => 'orange'])
            ->assertStatus(422)->assertJsonValidationErrors('color', 'error.fields');
        $this->patchJson("/api/v1/admin/guide-items/{$a}", ['title' => 'Telangana through the ages', 'description' => 'From the Kakatiyas to today.'])
            ->assertOk()->assertJsonPath('data.title', 'Telangana through the ages')->assertJsonPath('data.kind', 'exhibit');

        $this->postJson("/api/v1/admin/events/{$event->id}/guide/reorder", ['ids' => [$b, $a]])->assertOk();
        $titles = collect($this->getJson("/api/v1/admin/events/{$event->id}/guide")->json('data.items'))->pluck('title')->all();
        $this->assertSame(['Martyrs of ABVP', 'Telangana through the ages'], $titles);

        $this->deleteJson("/api/v1/admin/guide-items/{$b}")->assertOk();
        $this->assertCount(1, $this->getJson("/api/v1/admin/events/{$event->id}/guide")->json('data.items'));
    }

    public function test_support_chat_between_a_guest_and_the_help_desk(): void
    {
        $admin = $this->admin();
        $event = $this->conference($admin);
        $event->forceFill(['guide_enabled' => true])->save();
        $guest = $this->member('Guest from Delhi');
        $stranger = $this->member('Someone else');

        Sanctum::actingAs($guest);
        $id = $this->postJson("/api/v1/events/{$event->id}/help", ['category' => 'chat', 'message' => 'Which bus goes to Block G?'])
            ->assertCreated()->assertJsonPath('data.category_label', 'General question')->json('data.id');

        Sanctum::actingAs($admin);
        $this->getJson('/api/v1/admin/dashboard')->assertJsonPath('data.open_help', 1);
        $this->postJson("/api/v1/help/{$id}/reply", ['body' => 'Bus 4 from Gate 2, every 20 minutes.'])->assertOk()
            ->assertJsonPath('data.replies.0.mine', true)
            ->assertJsonPath('data.status', 'in_progress');
        // Still to do while in progress: the Help desk menu badge keeps counting it.
        $this->getJson('/api/v1/admin/dashboard')->assertJsonPath('data.open_help', 1);

        Sanctum::actingAs($guest);
        $this->getJson("/api/v1/help/{$id}")->assertOk()
            ->assertJsonPath('data.replies.0.from_team', true)
            ->assertJsonPath('data.replies.0.mine', false)
            ->assertJsonPath('data.replies.0.body', 'Bus 4 from Gate 2, every 20 minutes.');
        $this->postJson("/api/v1/help/{$id}/reply", ['body' => 'Thank you!'])->assertOk()->assertJsonPath('data.replies.1.mine', true);
        $this->assertDatabaseHas('app_notifications', ['user_id' => $guest->id, 'type' => 'help_reply']);

        Sanctum::actingAs($stranger);
        $this->getJson("/api/v1/help/{$id}")->assertStatus(403);
        $this->postJson("/api/v1/help/{$id}/reply", ['body' => 'hi'])->assertStatus(403);
    }

    public function test_gallery_takes_photos_and_videos(): void
    {
        $admin = $this->admin();
        $event = $this->conference($admin);
        Sanctum::actingAs($admin);
        $g = $this->postJson("/api/v1/admin/events/{$event->id}/guide/items", ['kind' => 'gallery', 'title' => 'Day 1 – Inauguration'])->assertCreated()->json('data.id');

        // More than 8 photos are fine in a gallery album.
        foreach (range(1, 9) as $n) {
            $this->post("/api/v1/admin/guide-items/{$g}/photos", ['photo' => UploadedFile::fake()->image("p$n.jpg")], ['Accept' => 'application/json'])->assertOk();
        }

        $this->postJson("/api/v1/admin/guide-items/{$g}/videos", ['url' => 'https://youtu.be/dQw4w9WgXcQ', 'title' => 'Opening speech'])
            ->assertOk()->assertJsonPath('data.videos.0.kind', 'youtube')
            ->assertJsonPath('data.videos.0.thumb_url', 'https://img.youtube.com/vi/dQw4w9WgXcQ/hqdefault.jpg');
        $res = $this->post("/api/v1/admin/guide-items/{$g}/videos", ['video' => UploadedFile::fake()->create('clip.mp4', 2048, 'video/mp4'), 'title' => 'Shobhayatra'], ['Accept' => 'application/json'])
            ->assertOk()->assertJsonPath('data.videos.1.kind', 'file');
        $this->assertStringContainsString('/media/guide-videos/', $res->json('data.videos.1.url'));
        Storage::disk('local')->assertExists(\App\Models\GuideItem::find($g)->videos[1]['path']);
        $this->postJson("/api/v1/admin/guide-items/{$g}/videos", ['title' => 'Nothing'])->assertStatus(422);

        // Delegates see the album with its photos and videos.
        $event->forceFill(['guide_enabled' => true])->save();
        $this->getJson("/api/v1/events/{$event->id}/guide/gallery")->assertOk()
            ->assertJsonCount(9, 'data.0.photo_urls')->assertJsonCount(2, 'data.0.videos');

        $this->deleteJson("/api/v1/admin/guide-items/{$g}/videos/0")->assertOk()->assertJsonCount(1, 'data.videos');
    }

    public function test_sessions_have_time_slots_and_speakers_and_read_in_time_order(): void
    {
        $admin = $this->admin();
        $event = $this->conference($admin);
        $event->forceFill(['guide_enabled' => true])->save();
        Sanctum::actingAs($admin);

        $url = "/api/v1/admin/events/{$event->id}/guide/items";
        $this->postJson($url, ['kind' => 'session', 'title' => 'Samapan', 'location' => 'Main stage',
            'starts_at' => '2026-12-25T16:00', 'ends_at' => '2026-12-25T17:30'])->assertCreated();
        $this->postJson($url, ['kind' => 'session', 'title' => 'Udghatan', 'location' => 'Main stage',
            'starts_at' => '2026-12-24T10:00', 'ends_at' => '2026-12-24T11:30',
            'speakers' => [['name' => 'Shri A', 'role' => 'National President'], ['name' => '  ', 'role' => ''], ['name' => 'Smt B']]])->assertCreated();
        $this->postJson($url, ['kind' => 'session', 'title' => 'Bad', 'starts_at' => '2026-12-24T12:00', 'ends_at' => '2026-12-24T11:00'])
            ->assertStatus(422);

        $items = $this->getJson("/api/v1/events/{$event->id}/guide/session")->assertOk()->json('data');
        $this->assertSame(['Udghatan', 'Samapan'], array_column($items, 'title'));
        // 10:00 India time is 04:30 UTC.
        $this->assertSame('2026-12-24T04:30:00+00:00', $items[0]['starts_at']);
        $this->assertSame([['name' => 'Shri A', 'role' => 'National President'], ['name' => 'Smt B', 'role' => null]], $items[0]['speakers']);
    }

    public function test_guests_raise_and_follow_a_help_ticket_without_an_account(): void
    {
        $admin = $this->admin();
        $event = $this->conference($admin);

        // No sign-in: name and phone are needed.
        $this->postJson("/api/v1/public/events/{$event->id}/help", ['category' => 'venue', 'message' => 'Where is gate 3?'])->assertStatus(422);
        $this->postJson("/api/v1/public/events/{$event->id}/help", ['name' => 'Ravi', 'mobile' => '12345', 'category' => 'venue', 'message' => 'Where is gate 3?'])
            ->assertStatus(422)->assertJsonPath('error.code', 'INVALID_MOBILE');
        $r = $this->postJson("/api/v1/public/events/{$event->id}/help", ['name' => 'Ravi Kumar', 'mobile' => '98480 11122', 'email' => 'ravi@example.com', 'category' => 'venue', 'message' => 'Where is gate 3?'])
            ->assertCreated()->assertJsonPath('data.raised_by', 'Ravi Kumar')->assertJsonPath('data.guest', true);
        $id = $r->json('data.id');
        $token = $r->json('data.token');
        $this->assertNotEmpty($token);

        // The help desk sees it with the guest's phone and replies.
        Sanctum::actingAs($admin);
        $row = collect($this->getJson("/api/v1/admin/events/{$event->id}/help")->assertOk()->json('data'))->firstWhere('id', $id);
        $this->assertSame('+919848011122', $row['raiser_mobile']);
        $this->assertSame('ravi@example.com', $row['raiser_email']);
        $this->postJson("/api/v1/help/$id/reply", ['body' => 'Gate 3 is next to the main stage.'])->assertOk();

        // Back as the guest, with the private link only.
        $this->app['auth']->forgetGuards();
        $this->getJson("/api/v1/public/help/$id")->assertNotFound();
        $this->getJson("/api/v1/public/help/$id?token=wrong")->assertNotFound();
        $t = $this->getJson("/api/v1/public/help/$id?token=$token")->assertOk();
        $this->assertSame([false, true], array_column($t->json('data.replies'), 'mine') === [] ? [] : [$t->json('data.replies.0.mine'), $t->json('data.replies.0.from_team')]);
        $this->assertStringNotContainsString('98480', $t->getContent()); // phone stays masked
        $this->postJson("/api/v1/public/help/$id/reply", ['token' => $token, 'body' => 'Thanks!'])->assertOk()
            ->assertJsonPath('data.replies.1.mine', true)->assertJsonPath('data.ticket_no', sprintf('HD-%04d', $id));

        // Closed: no more messages; the guest reopens it instead.
        Sanctum::actingAs($admin);
        $this->patchJson("/api/v1/admin/help/$id", ['status' => 'resolved'])->assertOk();
        $this->app['auth']->forgetGuards();
        $this->postJson("/api/v1/public/help/$id/reply", ['token' => $token, 'body' => 'One more thing'])->assertStatus(422)->assertJsonPath('error.code', 'TICKET_CLOSED');
        $this->postJson("/api/v1/public/help/$id/reopen", ['token' => $token, 'body' => 'Gate 3 is locked'])->assertOk()
            ->assertJsonPath('data.status', 'open')->assertJsonPath('data.replies.2.body', 'Gate 3 is locked');
    }

    public function test_chhatra_shakti_lists_articles_newest_first(): void
    {
        $admin = $this->admin();
        $event = $this->conference($admin);
        Sanctum::actingAs($admin);
        $this->putJson("/api/v1/admin/events/{$event->id}/guide/settings", ['guide_enabled' => true])->assertOk();
        $this->assertNotContains('magazine', collect($this->getJson("/api/v1/events/{$event->id}/guide")->json('data.sections'))->pluck('kind'));

        $this->postJson("/api/v1/admin/events/{$event->id}/guide/items", ['kind' => 'magazine', 'title' => 'Day 1: Inauguration', 'description' => 'The story', 'starts_at' => '2026-12-24'])->assertCreated();
        $this->postJson("/api/v1/admin/events/{$event->id}/guide/items", ['kind' => 'magazine', 'title' => 'Day 2: Rally', 'description' => 'More', 'starts_at' => '2026-12-25'])->assertCreated();

        $this->assertContains('magazine', collect($this->getJson("/api/v1/events/{$event->id}/guide")->json('data.sections'))->pluck('kind'));
        $this->assertNotContains('magazine', collect($this->getJson("/api/v1/events/{$event->id}/guide", ['X-Platform' => 'ios', 'X-App-Build' => '28'])->json('data.sections'))->pluck('kind'));
        $this->assertContains('magazine', collect($this->getJson("/api/v1/events/{$event->id}/guide", ['X-Platform' => 'ios', 'X-App-Build' => '29'])->json('data.sections'))->pluck('kind'));
        $this->getJson("/api/v1/events/{$event->id}/guide/magazine")->assertOk()
            ->assertJsonPath('data.0.title', 'Day 2: Rally')
            ->assertJsonPath('data.1.title', 'Day 1: Inauguration');
        // Home shows the newest articles from any published guide.
        $this->getJson('/api/v1/magazine')->assertOk()
            ->assertJsonPath('data.0.title', 'Day 2: Rally')
            ->assertJsonPath('data.0.event_id', $event->id)
            ->assertJsonCount(2, 'data');
    }

    public function test_sanchalan_samiti_lists_the_main_team_in_order(): void
    {
        $admin = $this->admin();
        $event = $this->conference($admin);
        Sanctum::actingAs($admin);
        $this->putJson("/api/v1/admin/events/{$event->id}/guide/settings", ['guide_enabled' => true])->assertOk();

        // Empty: no tile yet.
        $sections = collect($this->getJson("/api/v1/events/{$event->id}/guide")->json('data.sections'))->pluck('kind');
        $this->assertNotContains('samiti', $sections);

        $co = $this->postJson("/api/v1/admin/events/{$event->id}/guide/items", ['kind' => 'samiti', 'title' => 'Ravi Kumar', 'subtitle' => 'Co-Program Head', 'contacts' => [['name' => 'Ravi Kumar', 'role' => 'Co-Program Head', 'phone' => '9000000005', 'is_lead' => true]]])->assertCreated()->json('data.id');
        $head = $this->postJson("/api/v1/admin/events/{$event->id}/guide/items", ['kind' => 'samiti', 'title' => 'Suresh Rao', 'subtitle' => 'Program Head'])->assertCreated()->json('data.id');
        $this->postJson("/api/v1/admin/events/{$event->id}/guide/reorder", ['ids' => [$head, $co]])->assertOk();

        $this->assertContains('samiti', collect($this->getJson("/api/v1/events/{$event->id}/guide")->json('data.sections'))->pluck('kind'));
        // An app older than build 25 does not get a tile it cannot open.
        $old = $this->getJson("/api/v1/events/{$event->id}/guide", ['X-Platform' => 'android', 'X-App-Build' => '24'])->json('data.sections');
        $this->assertNotContains('samiti', collect($old)->pluck('kind'));
        $new = $this->getJson("/api/v1/events/{$event->id}/guide", ['X-Platform' => 'ios', 'X-App-Build' => '25'])->json('data.sections');
        $this->assertContains('samiti', collect($new)->pluck('kind'));
        $this->assertSame('samiti', collect($this->getJson("/api/v1/events/{$event->id}/guide", ['X-Platform' => 'android', 'X-App-Build' => '29'])->json('data.sections'))->pluck('kind')->first());
        $this->assertSame('samiti', collect($this->getJson("/api/v1/events/{$event->id}/guide")->json('data.sections'))->pluck('kind')->first());
        $this->assertSame('stay', collect($this->getJson("/api/v1/events/{$event->id}/guide", ['X-Platform' => 'android', 'X-App-Build' => '28'])->json('data.sections'))->pluck('kind')->first());

        $this->getJson("/api/v1/events/{$event->id}/guide/samiti")->assertOk()
            ->assertJsonPath('data.0.subtitle', 'Program Head')
            ->assertJsonPath('data.1.title', 'Ravi Kumar')
            ->assertJsonPath('data.1.contacts.0.phone', '9000000005');
    }
}
