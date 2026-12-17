<?php

namespace Tests\Feature;

use App\Models\OrgUnit;
use App\Models\RoleAssignment;
use App\Models\Setting;
use App\Models\User;
use Database\Seeders\DatabaseSeeder;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Http\Client\Request as HttpRequest;
use Illuminate\Support\Facades\Http;
use Laravel\Sanctum\Sanctum;
use Tests\TestCase;

class WhatsAppOtpTest extends TestCase
{
    use RefreshDatabase;

    protected function setUp(): void
    {
        parent::setUp();
        $this->seed(DatabaseSeeder::class);
    }

    private function superAdmin(): User
    {
        $u = User::create(['mobile' => '+919811100009', 'name' => 'Admin']);
        RoleAssignment::create(['user_id' => $u->id, 'role' => 'super_admin', 'org_unit_id' => OrgUnit::whereNull('parent_id')->value('id')]);

        return $u;
    }

    public function test_admin_sets_up_whatsapp_and_codes_go_on_whatsapp(): void
    {
        Http::fake(['graph.facebook.com/*' => Http::response(['messages' => [['id' => 'wamid.X']]])]);
        Sanctum::actingAs($this->superAdmin());

        $this->getJson('/api/v1/admin/settings/whatsapp')->assertOk()->assertJsonPath('data.enabled', false)->assertJsonPath('data.token_set', false);
        $this->putJson('/api/v1/admin/settings/whatsapp', ['enabled' => true, 'phone_number_id' => '123456789012345', 'template' => 'abvp_login_code'])
            ->assertStatus(422)->assertJsonPath('error.code', 'WHATSAPP_INCOMPLETE');
        $this->putJson('/api/v1/admin/settings/whatsapp', ['enabled' => true, 'phone_number_id' => '+91 98765', 'token' => str_repeat('a', 40), 'template' => 'abvp_login_code'])->assertStatus(422);

        $this->putJson('/api/v1/admin/settings/whatsapp', [
            'enabled' => true, 'phone_number_id' => '123456789012345', 'token' => 'EAAG'.str_repeat('x', 60), 'template' => 'abvp_login_code', 'language' => 'en',
        ])->assertOk()->assertJsonPath('data.ready', true)->assertJsonPath('data.token_set', true)->assertJsonMissingPath('data.token');

        $this->postJson('/api/v1/admin/settings/whatsapp/test', ['mobile' => '9876500001'])->assertOk();

        Sanctum::actingAs(new User);
        $this->app['auth']->forgetGuards();
        $this->getJson('/api/v1/auth/options')->assertJsonPath('data.otp_channel', 'whatsapp');
        $this->postJson('/api/v1/auth/send-otp', ['mobile' => '9876500002'])->assertOk();

        Http::assertSent(fn (HttpRequest $r) => str_contains($r->url(), 'graph.facebook.com/v21.0/123456789012345/messages')
            && $r['to'] === '919876500002'
            && $r['template']['name'] === 'abvp_login_code'
            && $r['template']['components'][0]['parameters'][0]['text'] === $r['template']['components'][1]['parameters'][0]['text']
            && $r->hasHeader('Authorization', 'Bearer EAAG'.str_repeat('x', 60)));
    }

    public function test_switched_off_codes_go_by_sms_and_whatsapp_errors_are_explained(): void
    {
        Http::fake(['graph.facebook.com/*' => Http::response(['error' => ['message' => '(#132001) Template name does not exist in the translation']], 400)]);
        Setting::putMany(['whatsapp.enabled' => '0', 'whatsapp.phone_number_id' => '123456789012345', 'whatsapp.token_secret' => 'EAAG'.str_repeat('x', 60), 'whatsapp.template' => 'wrong_name']);
        $this->getJson('/api/v1/auth/options')->assertJsonPath('data.otp_channel', 'sms');

        Sanctum::actingAs($this->superAdmin());
        $this->postJson('/api/v1/admin/settings/whatsapp/test', ['mobile' => '9876500001'])
            ->assertStatus(422)->assertJsonPath('error.code', 'WHATSAPP_FAILED');
        $this->assertStringContainsString('Template name does not exist', $this->postJson('/api/v1/admin/settings/whatsapp/test', ['mobile' => '9876500001'])->json('error.message'));
    }
}
