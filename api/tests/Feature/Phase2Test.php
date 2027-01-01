<?php

namespace Tests\Feature;

use App\Models\AppNotification;
use App\Models\MemberProfile;
use App\Models\Meeting;
use App\Models\MeetingInvitee;
use App\Models\MembershipApplication;
use App\Models\OrgUnit;
use App\Models\RoleAssignment;
use App\Models\User;
use App\Models\Vibhag;
use Database\Seeders\DatabaseSeeder;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Facades\Storage;
use Laravel\Sanctum\Sanctum;
use Tests\TestCase;

class Phase2Test extends TestCase
{
    use RefreshDatabase;

    private int $seq = 0;

    protected function setUp(): void
    {
        parent::setUp();
        $this->seed(DatabaseSeeder::class);
        Storage::fake('local');
    }

    private function unit(string $name): OrgUnit
    {
        return OrgUnit::where('name', $name)->firstOrFail();
    }

    private function vibhag(string $code): Vibhag
    {
        return Vibhag::where('code', $code)->firstOrFail();
    }

    private function member(string $name, string $unit = 'Osmania University', array $vibhags = ['SFD'], array $profile = []): User
    {
        $this->seq++;
        $user = User::create(['mobile' => '+9198000'.str_pad((string) $this->seq, 5, '0', STR_PAD_LEFT)]);
        $p = new MemberProfile(['full_name' => $name, 'org_unit_id' => $this->unit($unit)->id] + $profile);
        $p->user_id = $user->id;
        $p->member_id = 'M'.$this->seq;
        $p->membership_status = 'approved';
        $p->approved_at = now();
        $p->save();
        $user->vibhags()->sync(collect($vibhags)->map(fn ($c) => $this->vibhag($c)->id)->all());

        return $user;
    }

    private function role(User $user, string $role, string $unit, ?string $vibhag = null): User
    {
        RoleAssignment::create(['user_id' => $user->id, 'role' => $role, 'org_unit_id' => $this->unit($unit)->id, 'vibhag_id' => $vibhag ? $this->vibhag($vibhag)->id : null]);

        return $user;
    }

    private function meetingPayload(array $over = []): array
    {
        return $over + [
            'kind' => 'meeting',
            'title' => 'SFD Zilla Baithak',
            'mode' => 'online',
            'link' => 'https://meet.google.com/kqv-ndbx-tre',
            'starts_at' => now()->addDays(2)->setTime(19, 0)->format('Y-m-d\TH:i:sP'),
            'ends_at' => now()->addDays(2)->setTime(20, 0)->format('Y-m-d\TH:i:sP'),
            'org_unit_id' => $this->unit('Hyderabad')->id,
            'vibhag_id' => $this->vibhag('SFD')->id,
        ];
    }

    public function test_district_meeting_invites_only_the_vibhag_members_in_that_district(): void
    {
        $admin = $this->role($this->member('Kiran'), 'district_admin', 'Hyderabad');
        $sfdHyd = $this->member('Anusha');
        $thinkHyd = $this->member('Ravi', 'Osmania University', ['THINK-INDIA']);
        $sfdWgl = $this->member('Sandeep', 'Kakatiya University');

        Sanctum::actingAs($admin);
        $res = $this->postJson('/api/v1/meetings', $this->meetingPayload())
            ->assertCreated()
            ->assertJsonPath('data.provider', 'google_meet')
            ->assertJsonPath('data.rsvp_counts.pending', 1);

        $id = $res->json('data.id');
        $this->assertTrue(MeetingInvitee::where('meeting_id', $id)->where('user_id', $sfdHyd->id)->exists());
        $this->assertFalse(MeetingInvitee::where('meeting_id', $id)->whereIn('user_id', [$thinkHyd->id, $sfdWgl->id])->exists());
        $this->assertSame(1, AppNotification::where('user_id', $sfdHyd->id)->where('type', 'meeting_invite')->count());

        Sanctum::actingAs($sfdHyd);
        $this->getJson("/api/v1/meetings/$id")->assertOk()->assertJsonPath('data.link', 'https://meet.google.com/kqv-ndbx-tre');
        $this->getJson('/api/v1/meetings')->assertJsonCount(1, 'data');

        Sanctum::actingAs($sfdWgl);
        $this->getJson("/api/v1/meetings/$id")->assertStatus(403)->assertJsonPath('error.code', 'NOT_INVITED');
    }

    public function test_times_from_india_are_stored_correctly(): void
    {
        $admin = $this->role($this->member('Kiran'), 'district_admin', 'Hyderabad');
        Sanctum::actingAs($admin);

        $start = now()->addDays(3)->setTimezone('Asia/Kolkata')->setTime(19, 0);
        $id = $this->postJson('/api/v1/meetings', $this->meetingPayload([
            'starts_at' => $start->format('Y-m-d\TH:i:sP'),
            'ends_at' => $start->copy()->addHour()->format('Y-m-d\TH:i:sP'),
        ]))->json('data.id');

        $this->assertSame('13:30', Meeting::find($id)->starts_at->format('H:i'));
    }

    public function test_vibhag_admin_can_only_call_meetings_for_their_vibhag(): void
    {
        $thinkAdmin = $this->role($this->member('Harsha'), 'vibhag_admin', 'Hyderabad', 'THINK-INDIA');
        Sanctum::actingAs($thinkAdmin);

        $this->postJson('/api/v1/meetings', $this->meetingPayload())->assertStatus(403)->assertJsonPath('error.code', 'FORBIDDEN_SCOPE');
        $this->postJson('/api/v1/meetings', $this->meetingPayload(['vibhag_id' => $this->vibhag('THINK-INDIA')->id]))->assertCreated();
    }

    public function test_ordinary_members_can_only_schedule_one_to_one_calls(): void
    {
        $ravi = $this->member('Ravi');
        $kiran = $this->member('Kiran');
        Sanctum::actingAs($ravi);

        $this->postJson('/api/v1/meetings', $this->meetingPayload())->assertStatus(403);
        $payload = $this->meetingPayload([
            'kind' => 'call', 'title' => 'Tree plantation plan', 'link' => 'https://zoom.us/j/123',
            'org_unit_id' => null, 'vibhag_id' => null, 'member_ids' => [$kiran->profile->member_id],
        ]);

        // Video calls are off until the member turns them on in their settings.
        $this->getJson('/api/v1/members/'.$kiran->profile->member_id)->assertOk()->assertJsonPath('data.allow_calls', false);
        $this->postJson('/api/v1/meetings', $payload)->assertStatus(403)->assertJsonPath('error.code', 'CALLS_OFF');
        Sanctum::actingAs($kiran);
        $this->putJson('/api/v1/me/privacy', ['allow_calls' => true])->assertOk()->assertJsonPath('data.allow_calls', true);
        Sanctum::actingAs($ravi);
        $this->getJson('/api/v1/members/'.$kiran->profile->member_id)->assertJsonPath('data.allow_calls', true);

        $call = $this->postJson('/api/v1/meetings', $payload)->assertCreated()->assertJsonPath('data.provider', 'zoom');

        Sanctum::actingAs($kiran);
        $this->postJson('/api/v1/meetings/'.$call->json('data.id').'/rsvp', ['rsvp' => 'going'])->assertOk()->assertJsonPath('data.my_rsvp', 'going');
        $this->assertSame(1, AppNotification::where('user_id', $ravi->id)->where('type', 'call_reply')->count());

        // "Show when I'm active": off by default, so others see nothing until it is turned on.
        $kiran->forceFill(['last_seen_at' => now()])->save();
        Sanctum::actingAs($ravi);
        $this->getJson('/api/v1/members/'.$kiran->profile->member_id)->assertJsonPath('data.active_now', false)
            ->assertJsonPath('data.last_active_at', null)->assertJsonMissingPath('data.mobile_verified');
        Sanctum::actingAs($kiran);
        $this->getJson('/api/v1/me/profile')->assertJsonPath('data.show_activity', false);
        $this->putJson('/api/v1/me/privacy', ['show_activity' => true])->assertOk()->assertJsonPath('data.show_activity', true);
        $kiran->forceFill(['last_seen_at' => now()])->save();
        Sanctum::actingAs($ravi);
        $this->getJson('/api/v1/members/'.$kiran->profile->member_id)->assertJsonPath('data.active_now', true);
        Sanctum::actingAs($kiran);
        $this->putJson('/api/v1/me/privacy', ['show_activity' => false])->assertOk()->assertJsonPath('data.show_activity', false);
        Sanctum::actingAs($ravi);
        $this->getJson('/api/v1/members/'.$kiran->profile->member_id)->assertJsonPath('data.active_now', false)->assertJsonPath('data.last_active_at', null);
    }

    public function test_join_records_attendance_but_not_too_early(): void
    {
        $admin = $this->role($this->member('Kiran'), 'district_admin', 'Hyderabad');
        $anusha = $this->member('Anusha');
        Sanctum::actingAs($admin);
        $id = $this->postJson('/api/v1/meetings', $this->meetingPayload())->json('data.id');

        Sanctum::actingAs($anusha);
        $this->postJson("/api/v1/meetings/$id/join")->assertJsonPath('error.code', 'TOO_EARLY');

        $this->travelTo(Meeting::find($id)->starts_at->copy()->subMinutes(5));
        $this->postJson("/api/v1/meetings/$id/join")->assertOk()->assertJsonPath('data.link', 'https://meet.google.com/kqv-ndbx-tre');
        $this->assertNotNull(MeetingInvitee::where('meeting_id', $id)->where('user_id', $anusha->id)->value('joined_at'));
    }

    public function test_minutes_create_action_items_for_the_assignee(): void
    {
        $admin = $this->role($this->member('Kiran'), 'district_admin', 'Hyderabad');
        $anusha = $this->member('Anusha');
        Sanctum::actingAs($admin);
        $id = $this->postJson('/api/v1/meetings', $this->meetingPayload())->json('data.id');

        $this->putJson("/api/v1/meetings/$id/minutes", [
            'minutes' => 'Lake clean-up reviewed.',
            'action_items' => [['title' => 'Book venue for tree plantation', 'member_id' => $anusha->profile->member_id, 'due_on' => now()->addDays(5)->toDateString()]],
        ])->assertOk()->assertJsonCount(1, 'data.action_items');

        Sanctum::actingAs($anusha);
        $item = $this->getJson('/api/v1/me/action-items')->assertJsonCount(1, 'data')->json('data.0.id');
        $this->postJson("/api/v1/action-items/$item/done")->assertJsonPath('data.done', true);
        $this->get("/api/v1/meetings/$id/calendar.ics")->assertOk()->assertHeader('Content-Type', 'text/calendar; charset=utf-8');
    }

    public function test_state_circular_reaches_members_below_it_and_tracks_reads(): void
    {
        $state = $this->role($this->member('Prashanth'), 'state_admin', 'Telangana');
        $hyd = $this->member('Anusha');
        $wgl = $this->member('Sandeep', 'Kakatiya University');
        $ap = $this->member('Lakshmi', 'Andhra University');

        Sanctum::actingAs($state);
        $id = $this->post('/api/v1/admin/circulars', [
            'title' => 'Sadasyata Abhiyan 2026–27 guidelines',
            'body' => 'Every unit plans one membership drive before 15 December.',
            'org_unit_id' => $this->unit('Telangana')->id,
            'attachment' => UploadedFile::fake()->create('guidelines.pdf', 200, 'application/pdf'),
        ], ['Accept' => 'application/json'])->assertCreated()->assertJsonPath('data.audience_size', 3)->json('data.id');

        Sanctum::actingAs($hyd);
        $this->getJson('/api/v1/circulars')->assertJsonCount(1, 'data')->assertJsonPath('meta.unread', 1);
        $this->getJson("/api/v1/circulars/$id")->assertOk()->assertJsonPath('data.from', 'Telangana');
        $this->getJson('/api/v1/circulars')->assertJsonPath('data.0.is_read', true)->assertJsonPath('meta.unread', 0);

        Sanctum::actingAs($ap);
        $this->getJson('/api/v1/circulars')->assertJsonCount(0, 'data');
        $this->getJson("/api/v1/circulars/$id")->assertNotFound();

        Sanctum::actingAs($state);
        $this->getJson('/api/v1/admin/circulars')->assertJsonPath('data.0.reads', 1)->assertJsonPath('data.0.read_rate', 33);
        $this->postJson("/api/v1/admin/circulars/$id/remind")->assertJsonPath('data.reminded', 2);
        $this->assertSame(1, AppNotification::where('user_id', $wgl->id)->where('type', 'circular_reminder')->count());
        $this->assertSame(0, AppNotification::where('user_id', $hyd->id)->where('type', 'circular_reminder')->count());
    }

    public function test_only_that_vibhags_coordinators_can_post_in_its_space(): void
    {
        $sfdAdmin = $this->role($this->member('Kiran'), 'vibhag_admin', 'Hyderabad', 'SFD');
        $thinkAdmin = $this->role($this->member('Harsha'), 'vibhag_admin', 'Hyderabad', 'THINK-INDIA');
        $anusha = $this->member('Anusha');
        $sfd = $this->vibhag('SFD');

        Sanctum::actingAs($thinkAdmin);
        $this->postJson("/api/v1/spaces/{$sfd->id}/posts", ['body' => 'Hello SFD'])->assertStatus(403);

        Sanctum::actingAs($sfdAdmin);
        $this->postJson("/api/v1/spaces/{$sfd->id}/posts", ['body' => 'Lake clean-up done. 86 students joined.'])->assertCreated();

        Sanctum::actingAs($anusha);
        $this->getJson("/api/v1/spaces/{$sfd->id}/posts")->assertJsonCount(1, 'data')->assertJsonPath('data.0.author', 'Kiran');
        $this->getJson("/api/v1/spaces/{$sfd->id}")->assertJsonPath('data.is_member', true)->assertJsonPath('data.can_post', false);
        $this->deleteJson("/api/v1/spaces/{$sfd->id}/join")->assertOk();
        $this->getJson('/api/v1/spaces')->assertJsonPath('data.0.is_member', false);
    }

    public function test_activity_reports_are_for_own_unit_and_roll_up_to_admins(): void
    {
        $anusha = $this->member('Anusha');
        $district = $this->role($this->member('Kiran'), 'district_admin', 'Hyderabad');
        $warangal = $this->role($this->member('Raju', 'Kakatiya University'), 'district_admin', 'Warangal');

        Sanctum::actingAs($anusha);
        $payload = [
            'title' => 'Lake clean-up drive', 'programme_type' => 'seva', 'held_on' => now()->subDay()->toDateString(),
            'place' => 'Saroornagar Lake', 'participants' => 86, 'institutions' => 4, 'vibhag_id' => $this->vibhag('SFD')->id,
            'photos' => [UploadedFile::fake()->image('a.jpg', 800, 600)],
        ];
        $this->post('/api/v1/activity-reports', $payload, ['Accept' => 'application/json'])->assertCreated()->assertJsonCount(1, 'data.photo_urls');
        $this->post('/api/v1/activity-reports', $payload + ['org_unit_id' => $this->unit('Kakatiya University')->id], ['Accept' => 'application/json'])
            ->assertStatus(403);

        Sanctum::actingAs($district);
        $this->getJson('/api/v1/admin/activity-reports')->assertJsonCount(1, 'data')->assertJsonPath('meta.total_participants', 86);

        Sanctum::actingAs($warangal);
        $this->getJson('/api/v1/admin/activity-reports')->assertJsonCount(0, 'data');
    }

    public function test_leaderboard_ranks_jilas_by_posts_and_members_joined(): void
    {
        $state = $this->role($this->member('Prashanth'), 'state_admin', 'Telangana');
        $a = $this->member('Anusha', 'Osmania University');
        $this->member('Ravi', 'Secunderabad');
        $k = $this->member('Sandeep', 'Kakatiya University');
        $this->member('Lakshmi', 'Andhra University');
        $post = fn ($u) => \Illuminate\Support\Facades\DB::table('posts')->insert(['user_id' => $u->id, 'body' => 'Hi', 'audience' => 'members', 'likes_count' => 2, 'created_at' => now(), 'updated_at' => now()]);
        $post($k);
        $post($k);
        $post($k);
        $post($a);

        Sanctum::actingAs($state);
        $rows = collect($this->getJson('/api/v1/admin/insights/leaderboard?level=district&days=30')->assertOk()
            ->assertJsonPath('data.scope.name', 'Telangana')->json('data.rows'))->keyBy('name');
        $this->assertArrayNotHasKey('Visakhapatnam', $rows->all()); // outside Telangana
        // Hyderabad: Prashanth, Anusha, Ravi joined (3×3) + 1 post = 10. Warangal: 1 joined (3) + 3 posts = 6.
        $this->assertSame(10, $rows['Hyderabad']['score']);
        $this->assertSame(1, $rows['Hyderabad']['rank']);
        $this->assertSame(3, $rows['Warangal']['posts']);
        $this->assertSame(6, $rows['Warangal']['likes']);
        $this->assertSame(2, $rows['Warangal']['rank']);

        $this->getJson('/api/v1/admin/insights/leaderboard?unit_id='.$this->unit('Andhra Pradesh')->id)->assertStatus(403);
        Sanctum::actingAs($a);
        $this->getJson('/api/v1/admin/insights/leaderboard')->assertStatus(403);
    }

    public function test_area_insights_compare_areas_with_trends_blood_groups_and_posting_times(): void
    {
        $state = $this->role($this->member('Prashanth'), 'state_admin', 'Telangana');
        $this->member('Anusha', 'Osmania University', [], ['gender' => 'female', 'blood_group' => 'O+']);
        $ravi = $this->member('Ravi', 'Secunderabad', [], ['gender' => 'male', 'blood_group' => 'B+']);
        $this->member('Sandeep', 'Kakatiya University');
        $this->member('Lakshmi', 'Andhra University');
        \Illuminate\Support\Facades\DB::table('posts')->insert(['user_id' => $ravi->id, 'body' => 'Hi', 'audience' => 'members', 'created_at' => now(), 'updated_at' => now()]);
        \Illuminate\Support\Facades\DB::table('user_platforms')->insert(['user_id' => $ravi->id, 'platform' => 'android', 'first_seen_at' => now(), 'last_seen_at' => now()]);

        Sanctum::actingAs($state);
        $res = $this->getJson('/api/v1/admin/insights/areas?days=30')->assertOk()
            ->assertJsonPath('data.scope.name', 'Telangana')
            ->assertJsonPath('data.summary.members', 4)
            ->assertJsonPath('data.summary.posts', 1);
        $areas = collect($res->json('data.areas'))->keyBy('name');
        $this->assertSame(3, $areas['Hyderabad']['members']);
        $this->assertSame(1, $areas['Hyderabad']['posts']);
        $this->assertSame(1, $areas['Hyderabad']['female']);
        $this->assertSame(1, $areas['Warangal']['members']);
        $blood = collect($res->json('data.blood_groups'))->pluck('count', 'label');
        $this->assertSame(1, $blood['O+']);
        $this->assertSame(1, collect($res->json('data.platforms'))->firstWhere('label', 'Android')['count']);
        $this->assertSame(1, array_sum(array_map('array_sum', $res->json('data.heatmap'))));
        $this->assertCount(31, $res->json('data.series'));

        $this->getJson('/api/v1/admin/insights/areas?unit_id='.$this->unit('Andhra Pradesh')->id)->assertStatus(403);
    }

    public function test_content_insights_count_photos_videos_and_find_top_posts(): void
    {
        $state = $this->role($this->member('Prashanth'), 'state_admin', 'Telangana');
        $ravi = $this->member('Ravi', 'Secunderabad');
        $anu = $this->member('Anusha', 'Osmania University');
        $far = $this->member('Lakshmi', 'Andhra University');
        $db = \Illuminate\Support\Facades\DB::table('posts');
        $p1 = $db->insertGetId(['user_id' => $ravi->id, 'body' => 'Rally #abvp', 'photos' => json_encode(['a.jpg', 'b.jpg']), 'audience' => 'members', 'created_at' => now(), 'updated_at' => now()]);
        $p2 = $db->insertGetId(['user_id' => $anu->id, 'body' => 'Video #abvp', 'videos' => json_encode([['path' => 'v.mp4']]), 'audience' => 'members', 'created_at' => now()->subDays(2), 'updated_at' => now()]);
        $db->insert(['user_id' => $anu->id, 'body' => 'Just text', 'audience' => 'members', 'created_at' => now(), 'updated_at' => now()]);
        $db->insert(['user_id' => $far->id, 'body' => 'Not in Telangana', 'photos' => json_encode(['x.jpg']), 'audience' => 'members', 'created_at' => now(), 'updated_at' => now()]);
        foreach ([$ravi, $anu, $state] as $u) {
            \Illuminate\Support\Facades\DB::table('post_likes')->insert(['post_id' => $p2, 'user_id' => $u->id, 'created_at' => now()]);
        }
        \Illuminate\Support\Facades\DB::table('post_likes')->insert(['post_id' => $p1, 'user_id' => $anu->id, 'created_at' => now()]);
        \Illuminate\Support\Facades\DB::table('post_reports')->insert(['post_id' => $p1, 'user_id' => $anu->id, 'reason' => 'spam', 'created_at' => now()]);
        \Illuminate\Support\Facades\DB::table('post_views')->insert(['post_id' => $p1, 'user_id' => $anu->id, 'created_at' => now()]);

        Sanctum::actingAs($state);
        $res = $this->getJson('/api/v1/admin/insights/content?days=30')->assertOk()
            ->assertJsonPath('data.totals.posts', 3)
            ->assertJsonPath('data.totals.photos', 2)
            ->assertJsonPath('data.totals.videos', 1)
            ->assertJsonPath('data.totals.text_only', 1)
            ->assertJsonPath('data.totals.likes', 4)
            ->assertJsonPath('data.totals.reports', 1)
            ->assertJsonPath('data.today.posts', 2)
            ->assertJsonPath('data.today.photos', 2)
            ->assertJsonPath('data.top.liked.0.id', $p2)
            ->assertJsonPath('data.top.liked.0.count', 3)
            ->assertJsonPath('data.top.reported.0.id', $p1)
            ->assertJsonPath('data.top.viewed.0.id', $p1)
            ->assertJsonPath('data.hashtags.0.tag', '#abvp')
            ->assertJsonPath('data.hashtags.0.posts', 2)
            ->assertJsonPath('data.all_time.live', 3);
        $this->assertSame(3, array_sum(array_column($res->json('data.series'), 'posts')));
        $this->assertSame('Anusha', $res->json('data.creators.0.name'));

        $this->getJson('/api/v1/admin/insights/content?unit_id='.$this->unit('Andhra Pradesh')->id)->assertStatus(403);

        // Bharat counts every post, as admin → Community does (here 4, one of them outside Telangana).
        $nat = $this->role($this->member('Nation Admin'), 'super_admin', 'Bharat');
        Sanctum::actingAs($nat);
        $this->getJson('/api/v1/admin/insights/content?days=30')->assertOk()->assertJsonPath('data.all_time.live', 4);
    }

    public function test_sangathan_is_open_to_approved_members_and_never_shows_phone_numbers(): void
    {
        $admin = $this->role($this->member('Prashanth'), 'state_admin', 'Telangana');
        $ravi = $this->member('Ravi', 'Secunderabad');
        $anu = $this->member('Anusha', 'Osmania University');
        $sandeep = $this->member('Sandeep', 'Kakatiya University');
        $plain = $this->member('Lakshmi', 'Osmania University');
        $ap = $this->member('Kiran', 'Andhra University');
        $post = fn ($level, $name) => \App\Models\SangathanPost::where('level', $level)->where('name', $name)->value('id');
        $team = \App\Models\SangathanTeam::where('name', 'Social Media')->value('id');
        $tg = $this->unit('Telangana');

        Sanctum::actingAs($admin);
        $this->postJson('/api/v1/admin/sangathan/members', ['member' => 'M2', 'org_unit_id' => $tg->id, 'post_id' => $post('state', 'Prant Mantri')])->assertCreated();
        $this->postJson('/api/v1/admin/sangathan/members', ['member' => 'M3', 'org_unit_id' => $tg->id, 'team_id' => $team, 'team_role' => 'head'])->assertCreated();
        $this->postJson('/api/v1/admin/sangathan/members', ['member' => 'M4', 'org_unit_id' => $this->unit('Hyderabad')->id, 'post_id' => $post('district', 'Jila Sanyojak')])->assertCreated();
        // A prant post cannot be given at a district, and another prant is outside this admin's area.
        $this->postJson('/api/v1/admin/sangathan/members', ['member' => 'M4', 'org_unit_id' => $this->unit('Hyderabad')->id, 'post_id' => $post('state', 'Prant Adhyaksh')])->assertStatus(422);
        $this->postJson('/api/v1/admin/sangathan/members', ['member' => 'M6', 'org_unit_id' => $this->unit('Andhra Pradesh')->id, 'post_id' => $post('state', 'Prant Mantri')])->assertStatus(403);
        $node = $this->getJson('/api/v1/admin/sangathan/'.$tg->id)->assertOk()->assertJsonPath('data.people.0.post', 'Prant Mantri');
        $this->assertSame('Anusha', $node->json('data.teams.0.people.0.name'));
        $this->getJson('/api/v1/admin/sangathan/settings')->assertStatus(403);

        // An ordinary approved member sees the whole tree too (it is only names and dayitva).
        Sanctum::actingAs($plain);
        $this->getJson('/api/v1/auth/me')->assertJsonPath('data.sangathan', true);
        $this->getJson('/api/v1/sangathan')->assertOk();
        $this->getJson('/api/v1/sangathan/units/'.$tg->id)->assertOk()->assertJsonPath('data.people.0.name', 'Ravi');
        $this->getJson('/api/v1/sangathan/units/'.$this->unit('Andhra Pradesh')->id)->assertOk();

        // Someone whose membership is not approved yet sees nothing.
        $pending = $this->member('Pending');
        $pending->profile->forceFill(['membership_status' => 'submitted'])->save();
        Sanctum::actingAs($pending->fresh());
        $this->getJson('/api/v1/auth/me')->assertJsonPath('data.sangathan', false);
        $this->getJson('/api/v1/sangathan')->assertStatus(403);
        $this->getJson('/api/v1/sangathan/units/'.$tg->id)->assertStatus(403);

        // A karyakarta starts from their own prant, with no phone numbers anywhere.
        Sanctum::actingAs($ravi);
        $this->getJson('/api/v1/auth/me')->assertJsonPath('data.sangathan', true);
        $home = $this->getJson('/api/v1/sangathan')->assertOk()->assertJsonPath('data.home.0.name', 'Telangana');
        $this->assertContains('Telangana', collect($home->json('data.kendriya.children'))->pluck('name')->all());
        $res = $this->getJson('/api/v1/sangathan/units/'.$tg->id)->assertOk()
            ->assertJsonPath('data.people.0.name', 'Ravi')
            ->assertJsonPath('data.teams.0.name', 'Social Media')
            ->assertJsonPath('data.teams.0.people.0.role', 'head');
        $this->assertSame(1, collect($res->json('data.children'))->firstWhere('name', 'Hyderabad')['people']);
        $json = $res->getContent();
        foreach (['+9198', 'mobile', 'email', 'blood'] as $secret) {
            $this->assertStringNotContainsString($secret, $json);
        }
        $this->assertArrayNotHasKey('id', $res->json('data.people.0'));
        // Everyone who opens the profile sees the dayitva, without contact details.
        Sanctum::actingAs($plain);
        $this->getJson('/api/v1/members/M2')->assertOk()->assertJsonPath('data.dayitva.0.title', 'Prant Mantri')->assertJsonPath('data.dayitva.0.area', 'Telangana');
        $this->getJson('/api/v1/public/members/M3')->assertOk()->assertJsonPath('data.dayitva.0.title', 'Social Media team head');
        Sanctum::actingAs($ravi);

        // Removing the dayitva keeps the tree open to them as a member.
        Sanctum::actingAs($admin);
        $id = \App\Models\SangathanMember::where('user_id', $ravi->id)->value('id');
        $this->deleteJson('/api/v1/admin/sangathan/members/'.$id)->assertOk();
        Sanctum::actingAs($ravi);
        $this->getJson('/api/v1/sangathan')->assertOk();

        // National admins set the term and the post list.
        $nat = $this->role($this->member('Nation'), 'super_admin', 'Bharat');
        Sanctum::actingAs($nat);
        $this->putJson('/api/v1/admin/sangathan/settings', ['term' => '2027-28', 'teams' => [['name' => 'Legal cell']]])->assertOk()
            ->assertJsonPath('data.term', '2027-28');
        $this->assertTrue(\App\Models\SangathanTeam::where('name', 'Legal cell')->exists());
        unset($sandeep, $ap);
    }

    public function test_members_request_a_dayitva_and_an_admin_approves_it(): void
    {
        $admin = $this->role($this->member('Prashanth'), 'state_admin', 'Telangana');
        $ravi = $this->member('Ravi', 'Secunderabad');
        $anu = $this->member('Anusha', 'Osmania University');
        $tg = $this->unit('Telangana');
        $post = \App\Models\SangathanPost::where('level', 'state')->where('name', 'Prant Mantri')->value('id');

        // Ravi asks for Anusha (missed), and for himself with a wrong-level post.
        Sanctum::actingAs($ravi);
        $this->getJson('/api/v1/sangathan/request-options?unit_id='.$tg->id)->assertOk()->assertJsonPath('data.level', 'state');
        $this->postJson('/api/v1/sangathan/requests', ['kind' => 'add', 'member' => 'M3', 'org_unit_id' => $tg->id, 'post_id' => $post, 'note' => 'Missed in the list'])
            ->assertCreated()->assertJsonPath('data.status', 'pending')->assertJsonPath('data.summary', 'Prant Mantri · Telangana');
        $this->postJson('/api/v1/sangathan/requests', ['kind' => 'add', 'member' => 'M3', 'org_unit_id' => $tg->id, 'post_id' => $post])->assertStatus(422);
        $this->postJson('/api/v1/sangathan/requests', ['kind' => 'add', 'org_unit_id' => $this->unit('Hyderabad')->id, 'post_id' => $post])->assertStatus(422);
        $this->postJson('/api/v1/sangathan/requests', ['kind' => 'correction'])->assertStatus(422);
        $this->postJson('/api/v1/sangathan/requests', ['kind' => 'correction', 'note' => 'My name is spelt wrong'])->assertCreated();
        $this->getJson('/api/v1/sangathan/requests')->assertOk()->assertJsonCount(2, 'data');
        // Asking does not change anything yet.
        $this->assertSame(0, \App\Models\SangathanMember::count());

        // The admin sees and approves it; the dayitva is added and Ravi is told.
        Sanctum::actingAs($admin);
        $this->getJson('/api/v1/admin/dashboard')->assertJsonPath('data.pending_sangathan', 2);
        $list = $this->getJson('/api/v1/admin/sangathan/requests')->assertOk();
        $id = collect($list->json('data'))->firstWhere('kind', 'add')['id'];
        $this->assertSame('Ravi', collect($list->json('data'))->firstWhere('kind', 'add')['requested_by']['name']);
        // The reviewer sees both people, the asker's other requests, and the queue's numbers; never a phone number.
        $row = collect($list->json('data'))->firstWhere('kind', 'add');
        $this->assertSame('Anusha', $row['person_card']['name']);
        $this->assertSame('Ravi', $row['asker_card']['name']);
        $this->assertSame(1, $row['asker_history']['total']);
        $this->assertSame(1, $row['asker_history']['pending']);
        $this->assertSame(0, $row['waited_days']);
        $this->assertSame(2, $list->json('meta.stats.pending'));
        $this->assertSame(1, $list->json('meta.stats.by_kind.correction'));
        $this->assertStringNotContainsString('+9198', $list->getContent());
        $this->postJson("/api/v1/admin/sangathan/requests/$id/review", ['decision' => 'approve', 'admin_note' => 'Added'])->assertOk()->assertJsonPath('data.status', 'approved');
        $this->postJson("/api/v1/admin/sangathan/requests/$id/review", ['decision' => 'approve'])->assertStatus(422);
        $this->assertTrue(\App\Models\SangathanMember::where('user_id', $anu->id)->where('post_id', $post)->exists());
        $this->assertTrue(\App\Models\AppNotification::where('user_id', $ravi->id)->where('type', 'sangathan_request')->exists());

        // Remove: someone asks to take a dayitva off; approving removes it.
        Sanctum::actingAs($anu);
        $opts = $this->getJson('/api/v1/sangathan/request-options?member=M3')->assertOk();
        $dayitva = $opts->json('data.dayitvas.0.id');
        $rid = $this->postJson('/api/v1/sangathan/requests', ['kind' => 'remove', 'sangathan_member_id' => $dayitva, 'note' => 'Term over'])->assertCreated()->json('data.id');
        Sanctum::actingAs($admin);
        $this->postJson("/api/v1/admin/sangathan/requests/$rid/review", ['decision' => 'approve'])->assertOk();
        $this->assertFalse(\App\Models\SangathanMember::where('id', $dayitva)->exists());

        // Reject keeps the note for the requester to read.
        $cid = \App\Models\SangathanRequest::where('kind', 'correction')->value('id');
        $this->postJson("/api/v1/admin/sangathan/requests/$cid/review", ['decision' => 'reject', 'admin_note' => 'Please edit your name in your profile'])->assertOk();
        Sanctum::actingAs($ravi);
        $mine = collect($this->getJson('/api/v1/sangathan/requests')->json('data'))->firstWhere('kind', 'correction');
        $this->assertSame('rejected', $mine['status']);
        $this->assertSame('Please edit your name in your profile', $mine['admin_note']);

        // An admin of another prant does not see Telangana requests.
        $apAdmin = $this->role($this->member('Kiran', 'Andhra University'), 'state_admin', 'Andhra Pradesh');
        Sanctum::actingAs($ravi);
        $this->postJson('/api/v1/sangathan/requests', ['kind' => 'add', 'org_unit_id' => $tg->id, 'post_id' => $post])->assertCreated();
        Sanctum::actingAs($apAdmin);
        $this->getJson('/api/v1/admin/sangathan/requests')->assertOk()->assertJsonCount(0, 'data');
    }

    public function test_analytics_summarises_the_area_and_rolls_up_units(): void
    {
        $state = $this->role($this->member('Prashanth'), 'state_admin', 'Telangana');
        $this->member('Anusha', 'Osmania University', ['SFD'], ['gender' => 'female', 'date_of_birth' => now()->subYears(20)]);
        $this->member('Ravi', 'Secunderabad', ['THINK-INDIA'], ['gender' => 'male']);
        $this->member('Sandeep', 'Kakatiya University');
        $this->member('Lakshmi', 'Andhra University');

        $applicant = User::create(['mobile' => '+919811111111']);
        $p = new MemberProfile(['full_name' => 'Waiting Person', 'org_unit_id' => $this->unit('Kukatpally')->id]);
        $p->user_id = $applicant->id;
        $p->save();
        MembershipApplication::create(['user_id' => $applicant->id, 'org_unit_id' => $this->unit('Kukatpally')->id, 'status' => 'submitted', 'submitted_at' => now()->subDays(9)]);

        Sanctum::actingAs($this->member('Reporter'));
        $this->postJson('/api/v1/activity-reports', ['title' => 'Campus contact', 'programme_type' => 'campus_contact', 'held_on' => now()->toDateString(), 'participants' => 40])->assertCreated();

        Sanctum::actingAs($state);
        $res = $this->getJson('/api/v1/admin/analytics?months=6')->assertOk()
            ->assertJsonPath('data.scope.name', 'Telangana')
            ->assertJsonPath('data.summary.members_total', 5) // Prashanth, Anusha, Ravi, Sandeep, Reporter (not AP)
            ->assertJsonPath('data.summary.pending_now', 1)
            ->assertJsonPath('data.summary.pending_over_7_days', 1)
            ->assertJsonPath('data.summary.reports_submitted', 1)
            ->assertJsonPath('data.summary.participants_reached', 40)
            ->assertJsonCount(6, 'data.monthly');

        $units = collect($res->json('data.units'))->keyBy('name');
        $this->assertSame(4, $units['Hyderabad']['members']);
        $this->assertSame(1, $units['Hyderabad']['reports']);
        $this->assertContains('Applications waiting over 7 days', $units['Hyderabad']['attention']);
        $this->assertSame(1, $units['Warangal']['members']);

        $this->getJson('/api/v1/admin/analytics?unit_id='.$this->unit('Hyderabad')->id)
            ->assertJsonPath('data.scope.name', 'Hyderabad')
            ->assertJsonPath('data.scope.parent_id', $this->unit('Telangana')->id);

        $this->getJson('/api/v1/admin/analytics?unit_id='.$this->unit('Andhra Pradesh')->id)->assertStatus(403);
    }

    public function test_reminders_go_out_once(): void
    {
        $admin = $this->role($this->member('Kiran'), 'district_admin', 'Hyderabad');
        $anusha = $this->member('Anusha');
        Sanctum::actingAs($admin);
        $id = $this->postJson('/api/v1/meetings', $this->meetingPayload())->json('data.id');

        $this->travelTo(Meeting::find($id)->starts_at->copy()->subHours(24));
        $this->artisan('abvp:meeting-reminders')->assertSuccessful();
        $this->artisan('abvp:meeting-reminders')->assertSuccessful();

        $this->assertSame(1, AppNotification::where('user_id', $anusha->id)->where('type', 'meeting_reminder')->count());
    }
}
