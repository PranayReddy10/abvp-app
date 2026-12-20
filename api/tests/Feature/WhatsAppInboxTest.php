<?php

namespace Tests\Feature;

use App\Models\OrgUnit;
use App\Models\RoleAssignment;
use App\Models\Setting;
use App\Models\User;
use App\Models\WhatsAppChat;
use App\Models\WhatsAppChatMessage;
use App\Services\WhatsAppInbox;
use Database\Seeders\DatabaseSeeder;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Storage;
use Laravel\Sanctum\Sanctum;
use Tests\TestCase;

class WhatsAppInboxTest extends TestCase
{
    use RefreshDatabase;

    private const TEMPLATE = [
        'name' => 'abvp_update', 'status' => 'APPROVED', 'category' => 'UTILITY', 'language' => 'en',
        'components' => [['type' => 'BODY', 'text' => 'Namaste {{1}}, we got your message.']],
    ];

    protected function setUp(): void
    {
        parent::setUp();
        $this->seed(DatabaseSeeder::class);
        config(['abvp.media_disk' => 'local']);
        Storage::fake('local');
        Setting::putMany([
            'whatsapp.phone_number_id' => '943137422209202', 'whatsapp.token_secret' => 'EAAG'.str_repeat('t', 60),
            'whatsapp.waba_id' => '1407171760982012', 'whatsapp.app_secret_secret' => str_repeat('a', 32), 'whatsapp.webhook_token_secret' => 'verify-me',
        ]);
        $n = 0;
        Http::fake([
            'graph.facebook.com/*/message_templates*' => Http::response(['data' => [self::TEMPLATE]]),
            'graph.facebook.com/*/messages' => function () use (&$n) {
                return Http::response(['messages' => [['id' => 'wamid.out'.(++$n)]], 'success' => true]);
            },
            'graph.facebook.com/*/MEDIA1' => Http::response(['url' => 'https://lookaside.fbsbx.com/whatsapp_business/attachments/?mid=1', 'mime_type' => 'image/jpeg', 'file_size' => 9]),
            'lookaside.fbsbx.com/*' => Http::response('jpegbytes', 200, ['Content-Type' => 'image/jpeg']),
        ]);
    }

    private function admin(string $type = 'national'): User
    {
        $u = User::create(['mobile' => '+91981110000'.($type === 'national' ? '9' : '8'), 'name' => 'Admin User']);
        RoleAssignment::create(['user_id' => $u->id, 'role' => $type === 'national' ? 'super_admin' : 'state_admin', 'org_unit_id' => OrgUnit::where('type', $type)->value('id')]);

        return $u;
    }

    private function hook(array $value, bool $sign = true)
    {
        $body = json_encode(['object' => 'whatsapp_business_account', 'entry' => [['changes' => [['field' => 'messages', 'value' => $value]]]]]);

        return $this->call('POST', '/api/v1/webhooks/whatsapp', [], [], [], array_filter([
            'CONTENT_TYPE' => 'application/json',
            'HTTP_X_HUB_SIGNATURE_256' => $sign ? 'sha256='.hash_hmac('sha256', $body, str_repeat('a', 32)) : 'sha256=bad',
        ]), $body);
    }

    private function incoming(string $id, array $msg, string $from = '919876500001'): array
    {
        return [
            'contacts' => [['wa_id' => $from, 'profile' => ['name' => 'Ravi K']]],
            'messages' => [['from' => $from, 'id' => $id, 'timestamp' => (string) now()->timestamp] + $msg],
        ];
    }

    public function test_replies_are_saved_with_the_member_and_photos_are_copied(): void
    {
        $member = User::create(['mobile' => '+919876500001', 'name' => 'Ravi Kumar']);
        $member->profile()->create(['full_name' => 'Ravi Kumar', 'org_unit_id' => OrgUnit::query()->value('id')]);

        $this->hook($this->incoming('wamid.in1', ['type' => 'text', 'text' => ['body' => 'When does registration open?']]))->assertOk();
        $this->hook($this->incoming('wamid.in2', ['type' => 'image', 'image' => ['id' => 'MEDIA1', 'mime_type' => 'image/jpeg', 'caption' => 'My ticket']]))->assertOk();
        $this->hook($this->incoming('wamid.in1', ['type' => 'text', 'text' => ['body' => 'When does registration open?']]))->assertOk(); // Meta retry

        $chat = WhatsAppChat::sole();
        $this->assertSame('+919876500001', $chat->mobile);
        $this->assertSame($member->id, $chat->user_id);
        $this->assertSame('Ravi K', $chat->name);
        $this->assertSame(2, $chat->unread);
        $this->assertSame(2, $chat->messages()->count());

        $photo = WhatsAppChatMessage::where('type', 'image')->sole();
        $this->assertNotNull($photo->media_path);
        $this->assertSame('jpegbytes', Storage::disk('local')->get($photo->media_path));

        // Unsigned requests are ignored.
        $this->hook($this->incoming('wamid.fake', ['type' => 'text', 'text' => ['body' => 'spam']]), false)->assertForbidden();
        $this->assertSame(2, WhatsAppChatMessage::count());

        Sanctum::actingAs($this->admin());
        $this->getJson('/api/v1/admin/dashboard')->assertOk()->assertJsonPath('data.whatsapp_unread', 1);
        $list = $this->getJson('/api/v1/admin/whatsapp-inbox')->assertOk();
        $list->assertJsonPath('data.chats.0.member.name', 'Ravi Kumar')->assertJsonPath('data.chats.0.unread', 2)->assertJsonPath('data.chats.0.window_open', true);

        $open = $this->getJson("/api/v1/admin/whatsapp-inbox/{$chat->id}")->assertOk();
        $open->assertJsonPath('data.messages.1.body', 'My ticket');
        $url = $open->json('data.messages.1.media.url');
        $this->assertNotNull($url);
        $this->get($url)->assertOk();
        $this->assertSame(0, $chat->fresh()->unread);
    }

    public function test_free_reply_within_24_hours_then_only_templates(): void
    {
        $this->hook($this->incoming('wamid.in1', ['type' => 'text', 'text' => ['body' => 'Hello']]))->assertOk();
        $chat = WhatsAppChat::sole();
        Sanctum::actingAs($this->admin());

        $this->postJson("/api/v1/admin/whatsapp-inbox/{$chat->id}/reply", ['text' => 'Registration opens on Monday.'])
            ->assertOk()->assertJsonPath('data.message.status', 'sent');
        $out = WhatsAppChatMessage::where('direction', 'out')->sole();
        Http::assertSent(fn ($r) => str_ends_with($r->url(), '/messages') && ($r['text']['body'] ?? null) === 'Registration opens on Monday.' && $r['to'] === '919876500001');

        // Delivery report moves it on.
        $this->hook(['statuses' => [['id' => $out->wamid, 'status' => 'read']]])->assertOk();
        $this->assertSame('read', $out->fresh()->status);

        // After 24 hours free text is refused; an approved template still goes.
        $chat->update(['last_inbound_at' => now()->subHours(25)]);
        $this->postJson("/api/v1/admin/whatsapp-inbox/{$chat->id}/reply", ['text' => 'Hi again'])->assertStatus(422)->assertJsonPath('error.code', 'WINDOW_CLOSED');
        $this->postJson("/api/v1/admin/whatsapp-inbox/{$chat->id}/template", ['template' => 'abvp_update', 'language' => 'en', 'values' => ['1' => '{first_name}']])
            ->assertOk()->assertJsonPath('data.message.type', 'template');
        $this->assertStringContainsString('Namaste', WhatsAppChatMessage::where('type', 'template')->value('body'));
    }

    public function test_only_national_admins_open_the_inbox(): void
    {
        Sanctum::actingAs($this->admin('state'));
        $this->getJson('/api/v1/admin/whatsapp-inbox')->assertForbidden();
        $this->getJson('/api/v1/admin/dashboard')->assertOk()->assertJsonPath('data.whatsapp_unread', null);
    }

    public function test_messages_older_than_90_days_are_deleted_with_their_files(): void
    {
        $this->hook($this->incoming('wamid.in2', ['type' => 'image', 'image' => ['id' => 'MEDIA1', 'mime_type' => 'image/jpeg']]))->assertOk();
        $m = WhatsAppChatMessage::sole();
        $path = $m->media_path;
        $this->assertTrue(Storage::disk('local')->exists($path));

        $m->forceFill(['created_at' => now()->subDays(91)])->save();
        WhatsAppInbox::prune();

        $this->assertSame(0, WhatsAppChatMessage::count());
        $this->assertSame(0, WhatsAppChat::count());
        $this->assertFalse(Storage::disk('local')->exists($path));
    }

    public function test_insights_combine_meta_numbers_and_ours(): void
    {
        Http::fake([
            'graph.facebook.com/*/1407171760982012*' => function ($r) {
                $q = $r->data()['fields'] ?? '';
                if (str_contains($q, 'pricing_analytics')) {
                    return Http::response(['pricing_analytics' => ['data' => [['data_points' => [
                        ['start' => now()->subDay()->timestamp, 'pricing_category' => 'AUTHENTICATION', 'pricing_type' => 'REGULAR', 'volume' => 40, 'cost' => 4.6],
                        ['start' => now()->subDay()->timestamp, 'pricing_category' => 'SERVICE', 'pricing_type' => 'FREE_CUSTOMER_SERVICE', 'volume' => 5, 'cost' => 0],
                    ]]]]]);
                }

                return Http::response(['currency' => 'INR', 'analytics' => ['data_points' => [
                    ['start' => now()->subDays(2)->timestamp, 'sent' => 30, 'delivered' => 28],
                    ['start' => now()->subDay()->timestamp, 'sent' => 15, 'delivered' => 15],
                ]]]);
            },
            'graph.facebook.com/*/943137422209202?*' => Http::response(['display_phone_number' => '+91 90000 00000', 'verified_name' => 'ABVP Connect', 'quality_rating' => 'GREEN', 'messaging_limit_tier' => 'TIER_1K']),
        ]);
        $this->hook($this->incoming('wamid.in1', ['type' => 'text', 'text' => ['body' => 'Hi']]))->assertOk();
        Sanctum::actingAs($this->admin());

        $r = $this->getJson('/api/v1/admin/whatsapp-insights?days=30')->assertOk();
        $r->assertJsonPath('data.meta.sent', 45)->assertJsonPath('data.meta.delivered', 43)
            ->assertJsonPath('data.meta.cost', 4.6)->assertJsonPath('data.meta.currency', 'INR')
            ->assertJsonPath('data.meta.by_category.0.category', 'authentication')
            ->assertJsonPath('data.meta.by_category.1.free', 5)
            ->assertJsonPath('data.meta.phone.daily_limit', 1000)->assertJsonPath('data.meta.phone.quality', 'GREEN')
            ->assertJsonPath('data.ours.inbox_in', 1)->assertJsonPath('data.ours.inbox_people', 1);

        Sanctum::actingAs($this->admin('state'));
        $this->getJson('/api/v1/admin/whatsapp-insights')->assertForbidden();
    }

    public function test_connection_check_shows_refused_webhooks_and_subscribes_the_account(): void
    {
        Http::fake(['graph.facebook.com/*/subscribed_apps' => function ($r) {
            return $r->method() === 'POST' ? Http::response(['success' => true]) : Http::response(['data' => []]);
        }]);
        $this->hook($this->incoming('wamid.x', ['type' => 'text', 'text' => ['body' => 'Hi']]), false)->assertForbidden();
        Sanctum::actingAs($this->admin());

        $h = $this->getJson('/api/v1/admin/whatsapp-inbox/health')->assertOk();
        $this->assertNotNull($h->json('data.last_bad_signature'));
        $this->assertNull($h->json('data.last_message'));
        $h->assertJsonPath('data.subscribed_apps', [])->assertJsonPath('data.app_secret_set', true);

        $this->postJson('/api/v1/admin/whatsapp-inbox/subscribe')->assertOk()->assertJsonPath('data.subscribed', true);
        Http::assertSent(fn ($r) => $r->method() === 'POST' && str_ends_with($r->url(), '/1407171760982012/subscribed_apps'));
    }
}
