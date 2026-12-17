<?php

namespace Tests\Feature;

use App\Models\OrgUnit;
use App\Models\RoleAssignment;
use App\Models\Setting;
use App\Models\User;
use App\Models\WhatsAppCampaign;
use App\Models\WhatsAppMessage;
use App\Models\WhatsAppOptOut;
use Database\Seeders\DatabaseSeeder;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Http\Client\Request as HttpRequest;
use Illuminate\Support\Facades\Http;
use Laravel\Sanctum\Sanctum;
use Tests\TestCase;

class WhatsAppMessagesTest extends TestCase
{
    use RefreshDatabase;

    private ?array $metaError = null;

    private const TEMPLATE = [
        'name' => 'delegate_welcome', 'status' => 'APPROVED', 'category' => 'MARKETING', 'language' => 'en', 'parameter_format' => 'POSITIONAL',
        'components' => [
            ['type' => 'HEADER', 'format' => 'TEXT', 'text' => 'Welcome to Bhagyanagar'],
            ['type' => 'BODY', 'text' => 'Namaste {{1}} ji, welcome delegate of {{2}} to the {{3}}. Hostel: {{4}}'],
            ['type' => 'FOOTER', 'text' => 'Reply STOP to opt out'],
            ['type' => 'BUTTONS', 'buttons' => [['type' => 'URL', 'text' => 'Open guide', 'url' => 'https://abvpconnect.org/{{1}}']]],
        ],
    ];

    protected function setUp(): void
    {
        parent::setUp();
        $this->seed(DatabaseSeeder::class);
        Setting::putMany([
            'whatsapp.phone_number_id' => '943137422209202', 'whatsapp.token_secret' => 'EAAG'.str_repeat('t', 60),
            'whatsapp.waba_id' => '1407171760982012', 'whatsapp.app_secret_secret' => str_repeat('a', 32), 'whatsapp.webhook_token_secret' => 'verify-me',
        ]);
        $n = 0;
        Http::fake([
            'graph.facebook.com/*/message_templates*' => Http::response(['data' => [self::TEMPLATE,
                ['name' => 'abvp_login_code', 'status' => 'APPROVED', 'category' => 'AUTHENTICATION', 'language' => 'en', 'components' => []],
                ['name' => 'draft_one', 'status' => 'PENDING', 'category' => 'MARKETING', 'language' => 'en', 'components' => []]]]),
            'graph.facebook.com/*/messages' => function () use (&$n) {
                return $this->metaError ? Http::response(['error' => $this->metaError], 401) : Http::response(['messages' => [['id' => 'wamid.'.(++$n)]]]);
            },
        ]);
    }

    private function admin(): User
    {
        $u = User::create(['mobile' => '+919811100009', 'name' => 'Admin User']);
        RoleAssignment::create(['user_id' => $u->id, 'role' => 'super_admin', 'org_unit_id' => OrgUnit::whereNull('parent_id')->value('id')]);

        return $u;
    }

    private function member(string $mobile, string $name, string $prant): User
    {
        $u = User::create(['mobile' => $mobile, 'name' => $name, 'prant' => $prant]);
        $u->profile()->create(['full_name' => $name, 'org_unit_id' => OrgUnit::query()->value('id')]);

        return $u;
    }

    public function test_templates_list_only_approved_announcement_templates(): void
    {
        Sanctum::actingAs($this->admin());
        $this->getJson('/api/v1/admin/whatsapp-campaigns')->assertOk()->assertJsonPath('data.ready', true);
        $t = $this->getJson('/api/v1/admin/whatsapp-campaigns/templates')->assertOk()->json('data');
        $this->assertCount(1, $t);
        $this->assertSame('delegate_welcome', $t[0]['name']);
        $this->assertSame(['body:1', 'body:2', 'body:3', 'body:4', 'button:0'], array_column($t[0]['slots'], 'key'));
    }

    public function test_sheet_numbers_and_members_are_sent_with_their_own_details(): void
    {
        Sanctum::actingAs($this->admin());
        $ravi = $this->member('+919876500001', 'Ravi Kumar', 'Telangana');
        WhatsAppOptOut::create(['mobile' => '+919876500003']);

        $values = ['body:1' => '{first_name}', 'body:2' => '{prant}', 'body:3' => '72nd National Conference', 'body:4' => '{Hostel}', 'button:0' => 'guide/1'];
        $r = $this->postJson('/api/v1/admin/whatsapp-campaigns', [
            'template' => 'delegate_welcome', 'language' => 'en', 'values' => $values, 'audience' => 'list',
            'user_ids' => [$ravi->id],
            'rows' => [
                ['mobile' => '98765 00002', 'fields' => ['Name' => 'Sita Devi', 'Prant' => 'Vidarbha', 'Hostel' => 'Block A']],
                ['mobile' => '9876500003', 'fields' => ['Name' => 'Opted Out']],
                ['mobile' => '+91 98765 00001', 'fields' => ['Hostel' => 'Block C']], // Ravi again, from the sheet
                ['mobile' => '12345', 'fields' => []],
            ],
        ])->assertCreated()->assertJsonPath('data.recipients', 2);
        $this->assertStringContainsString('Namaste', $r->json('data.preview'));

        $this->artisan('abvp:send-whatsapp')->assertSuccessful();

        Http::assertSent(fn (HttpRequest $q) => str_ends_with($q->url(), '943137422209202/messages') && $q['to'] === '919876500002'
            && $q['template']['components'][0]['parameters'][0]['text'] === 'Sita'
            && $q['template']['components'][0]['parameters'][1]['text'] === 'Vidarbha'
            && $q['template']['components'][0]['parameters'][3]['text'] === 'Block A'
            && $q['template']['components'][1]['sub_type'] === 'url' && $q['template']['components'][1]['parameters'][0]['text'] === 'guide/1');
        Http::assertSent(fn (HttpRequest $q) => str_ends_with($q->url(), '/messages') && $q['to'] === '919876500001'
            && $q['template']['components'][0]['parameters'][0]['text'] === 'Ravi'
            && $q['template']['components'][0]['parameters'][1]['text'] === 'Telangana'
            && $q['template']['components'][0]['parameters'][3]['text'] === 'Block C');
        Http::assertNotSent(fn (HttpRequest $q) => str_ends_with($q->url(), '/messages') && $q['to'] === '919876500003');

        $c = WhatsAppCampaign::first();
        $this->assertSame('sent', $c->status);
        $this->assertSame(2, $c->sent);

        // Meta reports delivery and read; a late "sent" never moves it back.
        $wamid = WhatsAppMessage::where('mobile', '+919876500002')->value('wamid');
        $this->hook(['statuses' => [['id' => $wamid, 'status' => 'read']]])->assertOk();
        $this->hook(['statuses' => [['id' => $wamid, 'status' => 'delivered']]])->assertOk();
        $other = WhatsAppMessage::where('mobile', '+919876500001')->value('wamid');
        $this->hook(['statuses' => [['id' => $other, 'status' => 'failed', 'errors' => [['code' => 131049, 'title' => 'Not delivered to keep healthy ecosystem']]]]])->assertOk();
        $c->refresh();
        $this->assertSame([1, 1, 1, 1], [$c->sent, $c->delivered, $c->read, $c->failed]);
        $this->getJson("/api/v1/admin/whatsapp-campaigns/{$c->id}/failures")->assertOk()->assertJsonPath('data.0.error', '(131049) Not delivered to keep healthy ecosystem');
    }

    public function test_group_send_skips_people_without_mobile_or_who_replied_stop(): void
    {
        Sanctum::actingAs($this->admin());
        $this->member('+919876500011', 'A One', 'Telangana');
        $this->member('+919876500012', 'B Two', 'Telangana');
        $this->hook(['messages' => [['from' => '919876500012', 'type' => 'text', 'text' => ['body' => 'STOP']]]])->assertOk();
        $this->assertTrue(WhatsAppOptOut::where('mobile', '+919876500012')->exists());

        $p = $this->postJson('/api/v1/admin/whatsapp-campaigns/preview', ['group' => 'everyone'])->assertOk()->json('data');
        $this->assertSame($p['people'] - 1, $p['reachable']);
        $this->postJson('/api/v1/admin/whatsapp-campaigns', ['template' => 'delegate_welcome', 'language' => 'en', 'values' => ['body:1' => '{name}'], 'audience' => 'group', 'group' => 'everyone'])
            ->assertCreated()->assertJsonPath('data.recipients', $p['reachable']);
    }

    public function test_webhook_needs_meta_signature_and_verify_token(): void
    {
        $this->get('/api/v1/webhooks/whatsapp?hub.mode=subscribe&hub.verify_token=verify-me&hub.challenge=42')->assertOk()->assertSee('42');
        $this->get('/api/v1/webhooks/whatsapp?hub.mode=subscribe&hub.verify_token=wrong&hub.challenge=42')->assertForbidden();
        $this->postJson('/api/v1/webhooks/whatsapp', ['entry' => []], ['X-Hub-Signature-256' => 'sha256=bad'])->assertForbidden();
    }

    public function test_paused_on_token_error_and_stopping_skips_the_rest(): void
    {
        $this->metaError = ['code' => 190, 'message' => 'Token expired'];
        Sanctum::actingAs($this->admin());
        $c = $this->postJson('/api/v1/admin/whatsapp-campaigns', ['template' => 'delegate_welcome', 'language' => 'en', 'audience' => 'list',
            'rows' => [['mobile' => '9876500021'], ['mobile' => '9876500022']]])->assertCreated()->json('data.id');
        $this->artisan('abvp:send-whatsapp')->assertSuccessful();
        $camp = WhatsAppCampaign::find($c);
        $this->assertSame('sending', $camp->status);
        $this->assertStringContainsString('Token expired', $camp->last_error);
        $this->assertSame(2, $camp->messages()->where('status', 'pending')->count());

        $this->postJson("/api/v1/admin/whatsapp-campaigns/{$c}/cancel")->assertOk()->assertJsonPath('data.status', 'cancelled')->assertJsonPath('data.skipped', 2);
    }

    private function hook(array $value)
    {
        $body = json_encode(['object' => 'whatsapp_business_account', 'entry' => [['changes' => [['field' => 'messages', 'value' => $value]]]]]);

        return $this->call('POST', '/api/v1/webhooks/whatsapp', [], [], [], [
            'CONTENT_TYPE' => 'application/json', 'HTTP_X_HUB_SIGNATURE_256' => 'sha256='.hash_hmac('sha256', $body, str_repeat('a', 32)),
        ], $body);
    }
}
