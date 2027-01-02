<?php

namespace Tests\Feature;

use App\Models\ChatMessage;
use App\Models\MemberProfile;
use App\Models\OrgUnit;
use App\Models\Post;
use App\Models\RoleAssignment;
use App\Models\Setting;
use App\Models\User;
use Database\Seeders\DatabaseSeeder;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\DB;
use Laravel\Sanctum\Sanctum;
use Tests\TestCase;

class ChatTest extends TestCase
{
    use RefreshDatabase;

    private int $seq = 0;

    protected function setUp(): void
    {
        parent::setUp();
        $this->seed(DatabaseSeeder::class);
    }

    private function member(string $name): User
    {
        $this->seq++;
        $user = User::create(['mobile' => '+9197000'.str_pad((string) $this->seq, 5, '0', STR_PAD_LEFT)]);
        $p = new MemberProfile(['full_name' => $name, 'org_unit_id' => OrgUnit::where('name', 'Osmania University')->value('id')]);
        $p->user_id = $user->id;
        $p->member_id = 'C'.$this->seq;
        $p->membership_status = 'approved';
        $p->save();

        return $user;
    }

    private function start(User $from, User $to): int
    {
        Sanctum::actingAs($from);

        return (int) $this->postJson('/api/v1/chats', ['member_id' => $to->profile->member_id])->assertOk()->json('data.id');
    }

    private function send(User $from, int $chat, array $body): \Illuminate\Testing\TestResponse
    {
        Sanctum::actingAs($from);

        return $this->postJson("/api/v1/chats/$chat/messages", $body);
    }

    public function test_two_members_chat_and_the_text_is_encrypted_in_the_database(): void
    {
        [$ravi, $sita] = [$this->member('Ravi'), $this->member('Sita')];
        DB::table('follows')->insert(['follower_id' => $sita->id, 'followee_id' => $ravi->id, 'created_at' => now()]);

        $chat = $this->start($ravi, $sita);
        $this->assertSame($chat, $this->start($ravi, $sita), 'one chat per pair');
        $msg = $this->send($ravi, $chat, ['text' => 'Namaste! Meeting at 5?'])->assertCreated()
            ->assertJsonPath('data.mine', true)->assertJsonPath('data.text', 'Namaste! Meeting at 5?')->json('data.id');

        // Stored scrambled, never as plain text.
        $raw = DB::table('chat_messages')->where('id', $msg)->value('body');
        $this->assertStringNotContainsString('Namaste', $raw);
        $this->assertSame('Namaste! Meeting at 5?', ChatMessage::find($msg)->body);

        // Sita follows Ravi, so it goes straight to her chats (not Requests), unread.
        Sanctum::actingAs($sita);
        $this->getJson('/api/v1/chats/unread')->assertJsonPath('data.unread_chats', 1)->assertJsonPath('data.requests', 0);
        $this->getJson('/api/v1/chats')->assertJsonPath('data.0.with.name', 'Ravi')
            ->assertJsonPath('data.0.unread', 1)->assertJsonPath('data.0.last.text', 'Namaste! Meeting at 5?')
            ->assertJsonMissingPath('data.0.with.mobile');
        $this->getJson("/api/v1/chats/$chat/messages")->assertJsonPath('data.0.mine', false)->assertJsonPath('meta.their_read_id', $msg);
        $this->postJson("/api/v1/chats/$chat/read", ['message_id' => $msg])->assertJsonPath('data.unread_chats', 0);
        $reply = $this->send($sita, $chat, ['text' => 'Yes, see you', 'reply_to_id' => $msg])->assertCreated()
            ->assertJsonPath('data.reply_to.text', 'Namaste! Meeting at 5?')->json('data.id');

        // Ravi sees his message was seen, and new messages since his last check.
        Sanctum::actingAs($ravi);
        $this->getJson("/api/v1/chats/$chat/messages?after=$msg")->assertJsonCount(1, 'data')
            ->assertJsonPath('data.0.id', $reply)->assertJsonPath('meta.their_read_id', $reply);
    }

    public function test_strangers_land_in_requests_and_can_send_only_three_until_accepted(): void
    {
        [$ravi, $sita] = [$this->member('Ravi'), $this->member('Sita')];
        $chat = $this->start($ravi, $sita);
        foreach (['Hi', 'Are you there?', 'Please reply'] as $t) {
            $this->send($ravi, $chat, ['text' => $t])->assertCreated();
        }
        $this->send($ravi, $chat, ['text' => 'Hello??'])->assertStatus(403)->assertJsonPath('error.code', 'REQUEST_PENDING');

        Sanctum::actingAs($sita);
        $this->getJson('/api/v1/chats')->assertJsonCount(0, 'data');
        $this->getJson('/api/v1/chats?box=requests')->assertJsonCount(1, 'data')->assertJsonPath('data.0.accepted', false);
        $this->getJson('/api/v1/chats/unread')->assertJsonPath('data.requests', 1);
        // Replying accepts the request; then Ravi can carry on.
        $this->send($sita, $chat, ['text' => 'Hi Ravi'])->assertCreated();
        $this->getJson('/api/v1/chats')->assertJsonCount(1, 'data');
        $this->send($ravi, $chat, ['text' => 'Thanks!'])->assertCreated();
    }

    public function test_only_the_two_people_can_read_or_write_a_chat(): void
    {
        [$ravi, $sita, $arjun] = [$this->member('Ravi'), $this->member('Sita'), $this->member('Arjun')];
        $chat = $this->start($ravi, $sita);
        $this->send($ravi, $chat, ['text' => 'Private'])->assertCreated();
        $msg = ChatMessage::first()->id;

        Sanctum::actingAs($arjun);
        $this->getJson("/api/v1/chats/$chat")->assertNotFound();
        $this->getJson("/api/v1/chats/$chat/messages")->assertNotFound();
        $this->postJson("/api/v1/chats/$chat/messages", ['text' => 'Sneaky'])->assertNotFound();
        $this->postJson("/api/v1/chats/$chat/read")->assertNotFound();
        $this->deleteJson("/api/v1/chats/$chat/messages/$msg")->assertNotFound();
        $this->postJson("/api/v1/chats/$chat/messages/$msg/report", ['reason' => 'spam'])->assertNotFound();
        $this->assertSame(1, ChatMessage::count());
    }

    public function test_blocked_people_cannot_message_either_way(): void
    {
        [$ravi, $sita] = [$this->member('Ravi'), $this->member('Sita')];
        $chat = $this->start($ravi, $sita);
        DB::table('user_blocks')->insert(['blocker_id' => $sita->id, 'blocked_id' => $ravi->id, 'created_at' => now()]);
        $this->send($ravi, $chat, ['text' => 'Hi'])->assertStatus(403)->assertJsonPath('error.code', 'BLOCKED');
        Sanctum::actingAs($ravi);
        $this->postJson('/api/v1/chats', ['member_id' => $sita->profile->member_id])->assertStatus(403);
        $this->send($sita, $chat, ['text' => 'Hi'])->assertStatus(403);
    }

    public function test_sharing_a_post_shows_it_only_to_readers_who_may_see_it(): void
    {
        [$ravi, $sita] = [$this->member('Ravi'), $this->member('Sita')];
        DB::table('follows')->insert(['follower_id' => $sita->id, 'followee_id' => $ravi->id, 'created_at' => now()]);
        $post = Post::create(['user_id' => $ravi->id, 'body' => 'Rally today at Tank Bund', 'audience' => 'members']);
        $chat = $this->start($ravi, $sita);
        $this->send($ravi, $chat, ['post_id' => $post->id])->assertCreated()->assertJsonPath('data.post.id', $post->id)
            ->assertJsonPath('data.post.text', 'Rally today at Tank Bund');
        $this->send($ravi, $chat, ['member_id' => $sita->profile->member_id])->assertCreated()->assertJsonPath('data.member.name', 'Sita');

        // Hidden by admins later: the card says it's unavailable instead of showing it.
        $post->forceFill(['hidden_at' => now()])->save();
        Sanctum::actingAs($sita);
        $this->getJson("/api/v1/chats/$chat/messages")->assertJsonPath('data.0.post.unavailable', true)
            ->assertJsonMissingPath('data.0.post.text');
        $this->getJson('/api/v1/chats')->assertJsonPath('data.0.last.text', 'Shared a profile');
    }

    public function test_unsend_within_an_hour_delete_chat_for_me_and_report(): void
    {
        [$ravi, $sita] = [$this->member('Ravi'), $this->member('Sita')];
        DB::table('follows')->insert(['follower_id' => $sita->id, 'followee_id' => $ravi->id, 'created_at' => now()]);
        $chat = $this->start($ravi, $sita);
        $a = $this->send($ravi, $chat, ['text' => 'Oops wrong chat'])->json('data.id');
        $b = $this->send($ravi, $chat, ['text' => 'You are useless'])->json('data.id');

        Sanctum::actingAs($sita);
        $this->deleteJson("/api/v1/chats/$chat/messages/$a")->assertStatus(403)->assertJsonPath('error.code', 'NOT_YOURS');
        $this->postJson("/api/v1/chats/$chat/messages/$b/report", ['reason' => 'abuse', 'note' => 'Rude'])->assertOk();
        $this->postJson("/api/v1/chats/$chat/messages/$b/report", ['reason' => 'harassment'])->assertOk();
        $this->assertSame(1, DB::table('chat_reports')->count(), 'one report per person per message');

        Sanctum::actingAs($ravi);
        $this->postJson("/api/v1/chats/$chat/messages/$b/report", ['reason' => 'spam'])->assertJsonPath('error.code', 'OWN_MESSAGE');
        $this->deleteJson("/api/v1/chats/$chat/messages/$a")->assertOk();
        $this->assertNull(DB::table('chat_messages')->where('id', $a)->value('body'), 'unsent text is wiped');
        $this->getJson("/api/v1/chats/$chat/messages")->assertJsonPath('data.0.deleted', true)->assertJsonPath('data.0.text', null);
        $this->travel(61)->minutes();
        $this->deleteJson("/api/v1/chats/$chat/messages/$b")->assertStatus(403)->assertJsonPath('error.code', 'TOO_LATE');

        // Sita deletes the chat for herself; Ravi still has it. A new message brings it back.
        Sanctum::actingAs($sita);
        $this->deleteJson("/api/v1/chats/$chat")->assertOk();
        $this->getJson('/api/v1/chats')->assertJsonCount(0, 'data');
        Sanctum::actingAs($ravi);
        $this->getJson('/api/v1/chats')->assertJsonCount(1, 'data');
        $this->send($ravi, $chat, ['text' => 'Sorry'])->assertCreated();
        Sanctum::actingAs($sita);
        $this->getJson("/api/v1/chats/$chat/messages")->assertJsonCount(1, 'data')->assertJsonPath('data.0.text', 'Sorry');
    }

    public function test_only_top_admins_see_reported_messages_and_can_turn_chat_off(): void
    {
        [$ravi, $sita] = [$this->member('Ravi'), $this->member('Sita')];
        DB::table('follows')->insert(['follower_id' => $sita->id, 'followee_id' => $ravi->id, 'created_at' => now()]);
        $chat = $this->start($ravi, $sita);
        $this->send($ravi, $chat, ['text' => 'Hello'])->assertCreated();
        $bad = $this->send($ravi, $chat, ['text' => 'Send me your OTP'])->json('data.id');
        Sanctum::actingAs($sita);
        $this->postJson("/api/v1/chats/$chat/messages/$bad/report", ['reason' => 'spam'])->assertOk();

        $district = $this->member('District admin');
        RoleAssignment::create(['user_id' => $district->id, 'role' => 'district_admin', 'org_unit_id' => OrgUnit::where('name', 'Hyderabad')->value('id')]);
        Sanctum::actingAs($district);
        $this->getJson('/api/v1/admin/chat/reports')->assertForbidden();

        $top = $this->member('National admin');
        RoleAssignment::create(['user_id' => $top->id, 'role' => 'super_admin', 'org_unit_id' => OrgUnit::where('name', 'Bharat')->value('id')]);
        Sanctum::actingAs($top);
        $r = $this->getJson('/api/v1/admin/chat/reports')->assertOk()->assertJsonCount(1, 'data')
            ->assertJsonPath('data.0.message.text', 'Send me your OTP')->assertJsonPath('data.0.context.0.text', 'Hello')
            ->assertJsonPath('data.0.sender.name', 'Ravi')->json('data.0.id');
        $this->postJson("/api/v1/admin/chat/reports/$r/review")->assertOk();
        $this->getJson('/api/v1/admin/chat/reports')->assertJsonCount(0, 'data');
        // No admin route lists chats or their messages.
        $this->getJson("/api/v1/chats/$chat/messages")->assertNotFound();

        $this->putJson('/api/v1/admin/chat', ['enabled' => false])->assertJsonPath('data.enabled', false);
        $this->assertSame('0', Setting::value('chat.enabled'));
        Sanctum::actingAs($ravi);
        $this->getJson('/api/v1/chats')->assertStatus(403)->assertJsonPath('error.code', 'CHAT_OFF');
    }

    public function test_the_official_chat_is_one_way_from_admins_to_every_member(): void
    {
        $admin = $this->member('Admin');
        RoleAssignment::create(['user_id' => $admin->id, 'role' => 'super_admin', 'org_unit_id' => OrgUnit::whereNull('parent_id')->value('id')]);
        $ravi = $this->member('Ravi');
        $sita = $this->member('Sita');

        // Members cannot post to it.
        Sanctum::actingAs($ravi);
        $this->postJson('/api/v1/admin/chat/announcements', ['body' => 'Hi'])->assertForbidden();
        $this->getJson('/api/v1/chats/official')->assertOk()->assertJsonCount(0, 'data.messages');

        Sanctum::actingAs($admin);
        $this->postJson('/api/v1/admin/chat/announcements', ['body' => 'Version 1.3.8 is out', 'link_url' => 'http://insecure.example', 'notify' => true])
            ->assertStatus(422);
        $id = $this->postJson('/api/v1/admin/chat/announcements', [
            'body' => 'Version 1.3.8 is out', 'link_url' => 'https://abvpconnect.org/app', 'link_label' => 'Update now', 'notify' => true,
        ])->assertCreated()->json('data.id');
        $this->postJson('/api/v1/admin/chat/announcements', ['body' => 'Second update'])->assertCreated();

        // Everyone sees it, unread, with the link button.
        Sanctum::actingAs($sita);
        $this->getJson('/api/v1/chats/unread')->assertOk()->assertJsonPath('data.official_unread', 2)
            ->assertJsonPath('data.official_last.body', 'Second update');
        $r = $this->getJson('/api/v1/chats/official')->assertOk()
            ->assertJsonPath('data.name', 'ABVP Connect')
            ->assertJsonPath('data.messages.0.body', 'Version 1.3.8 is out')
            ->assertJsonPath('data.messages.0.link_url', 'https://abvpconnect.org/app')
            ->assertJsonPath('data.messages.0.link_label', 'Update now')
            ->assertJsonPath('data.messages.1.link_label', null);
        $last = $r->json('data.messages.1.id');
        $this->postJson('/api/v1/chats/official/read', ['id' => $last])->assertOk()->assertJsonPath('data.official_unread', 0);
        $this->assertSame($last, $sita->fresh()->official_read_id);
        // A made-up id cannot push the marker past the newest message.
        $this->postJson('/api/v1/chats/official/read', ['id' => 999999])->assertOk();
        $this->assertSame($last, $sita->fresh()->official_read_id);

        // Ravi has not read it yet; the admin sees who has.
        Sanctum::actingAs($ravi);
        $this->getJson('/api/v1/chats/unread')->assertJsonPath('data.official_unread', 2);
        Sanctum::actingAs($admin);
        $this->getJson('/api/v1/admin/chat/announcements')->assertOk()
            ->assertJsonPath('data.items.0.seen', 1)->assertJsonPath('data.items.1.notified', true);

        // Deleting removes it for everyone.
        $this->deleteJson("/api/v1/admin/chat/announcements/$id")->assertOk();
        Sanctum::actingAs($ravi);
        $this->getJson('/api/v1/chats/official')->assertJsonCount(1, 'data.messages');
        $this->getJson('/api/v1/chats/unread')->assertJsonPath('data.official_unread', 1);
    }

    public function test_an_update_can_carry_a_picture_and_deleting_it_removes_the_file(): void
    {
        \Illuminate\Support\Facades\Storage::fake(config('abvp.media_disk'));
        $admin = $this->member('Admin');
        RoleAssignment::create(['user_id' => $admin->id, 'role' => 'super_admin', 'org_unit_id' => OrgUnit::whereNull('parent_id')->value('id')]);
        $ravi = $this->member('Ravi');

        Sanctum::actingAs($admin);
        $this->post('/api/v1/admin/chat/announcements', ['body' => 'Poster', 'image' => \Illuminate\Http\UploadedFile::fake()->create('a.pdf', 10)], ['Accept' => 'application/json'])
            ->assertStatus(422);
        $id = $this->post('/api/v1/admin/chat/announcements', [
            'body' => 'Rally poster', 'link_url' => 'https://abvpconnect.org/events', 'link_label' => 'See events',
            'image' => \Illuminate\Http\UploadedFile::fake()->image('poster.jpg', 1600, 1200),
        ], ['Accept' => 'application/json'])->assertCreated()->json('data.id');

        $a = \App\Models\ChatAnnouncement::find($id);
        $this->assertNotNull($a->image_path);
        \Illuminate\Support\Facades\Storage::disk(config('abvp.media_disk'))->assertExists($a->image_path);

        Sanctum::actingAs($ravi);
        $url = $this->getJson('/api/v1/chats/official')->assertOk()
            ->assertJsonPath('data.messages.0.link_label', 'See events')->json('data.messages.0.image_url');
        $this->assertStringContainsString("/media/chat-updates/$id", $url);
        $this->get(parse_url($url, PHP_URL_PATH).'?'.parse_url($url, PHP_URL_QUERY))->assertOk();

        Sanctum::actingAs($admin);
        $this->deleteJson("/api/v1/admin/chat/announcements/$id")->assertOk();
        \Illuminate\Support\Facades\Storage::disk(config('abvp.media_disk'))->assertMissing($a->image_path);
        $this->get("/api/v1/media/chat-updates/$id")->assertNotFound();
    }
}
