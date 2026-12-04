<?php

namespace Tests\Feature;

use App\Models\AppNotification;
use App\Models\DeviceToken;
use App\Models\MemberProfile;
use App\Models\OrgUnit;
use App\Models\RoleAssignment;
use App\Models\User;
use Database\Seeders\DatabaseSeeder;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\Http;
use Laravel\Sanctum\Sanctum;
use Tests\TestCase;

class PushAndStatusTest extends TestCase
{
    use RefreshDatabase;

    protected function setUp(): void
    {
        parent::setUp();
        $this->seed(DatabaseSeeder::class);
    }

    private function admin(): User
    {
        $u = User::create(['mobile' => '+919700011111', 'name' => 'Admin']);
        $p = new MemberProfile(['full_name' => 'Admin', 'org_unit_id' => OrgUnit::where('name', 'Bharat')->value('id')]);
        $p->user_id = $u->id;
        $p->member_id = 'ABVP-T-000001';
        $p->membership_status = 'approved';
        $p->save();
        RoleAssignment::create(['user_id' => $u->id, 'role' => 'super_admin', 'org_unit_id' => OrgUnit::where('name', 'Bharat')->value('id')]);

        return $u;
    }

    private function serviceAccount(): string
    {
        $key = openssl_pkey_new(['private_key_bits' => 2048, 'private_key_type' => OPENSSL_KEYTYPE_RSA]);
        openssl_pkey_export($key, $pem);

        return json_encode(['type' => 'service_account', 'project_id' => 'abvp-connect', 'client_email' => 'push@abvp-connect.iam.gserviceaccount.com', 'private_key' => $pem]);
    }

    public function test_phones_register_and_admins_send_a_test_push(): void
    {
        $admin = $this->admin();
        Sanctum::actingAs($admin);
        $this->postJson('/api/v1/me/devices', ['token' => str_repeat('a', 40), 'platform' => 'android'])->assertOk();
        $this->postJson('/api/v1/me/devices', ['token' => str_repeat('a', 40)])->assertOk(); // same phone again: one row
        $this->assertSame(1, DeviceToken::count());

        $this->postJson('/api/v1/admin/push/test')->assertStatus(422)->assertJsonPath('error.code', 'PUSH_FAILED');
        $this->putJson('/api/v1/admin/push', ['service_account' => '{"type":"user"}'])->assertStatus(422)->assertJsonPath('error.code', 'BAD_KEY');
        $this->putJson('/api/v1/admin/push', ['service_account' => $this->serviceAccount()])->assertOk()
            ->assertJsonPath('data.enabled', true)->assertJsonPath('data.project_id', 'abvp-connect')->assertJsonPath('data.devices', 1);
        $this->assertStringNotContainsString('PRIVATE KEY', $this->getJson('/api/v1/admin/push')->getContent());

        $gone = false;
        Http::fake([
            'oauth2.googleapis.com/*' => Http::response(['access_token' => 'ya29.test', 'expires_in' => 3600]),
            'fcm.googleapis.com/*' => function () use (&$gone) {
                return $gone ? Http::response(['error' => ['status' => 'UNREGISTERED']], 404) : Http::response(['name' => 'projects/abvp-connect/messages/1']);
            },
        ]);
        $this->postJson('/api/v1/admin/push/test')->assertOk()->assertJsonPath('data.sent', 1);
        Http::assertSent(fn ($r) => str_contains($r->url(), 'fcm.googleapis.com/v1/projects/abvp-connect/messages:send')
            && $r['message']['token'] === str_repeat('a', 40) && $r['message']['notification']['title'] === 'Test notification 🔔');

        // An uninstalled app's token is forgotten.
        $gone = true;
        $this->postJson('/api/v1/admin/push/test')->assertOk()->assertJsonPath('data.removed', 1);
        $this->assertSame(0, DeviceToken::count());

        // Sign-out removes the phone.
        $this->postJson('/api/v1/me/devices', ['token' => str_repeat('b', 40)])->assertOk();
        $this->deleteJson('/api/v1/me/devices', ['token' => str_repeat('b', 40)])->assertOk();
        $this->assertSame(0, DeviceToken::count());
        $this->assertTrue(class_exists(AppNotification::class));
    }

    public function test_maintenance_and_coming_soon_are_set_by_admins_and_read_by_everyone(): void
    {
        $this->getJson('/api/v1/site')->assertJsonPath('data.status.mode', 'live');
        Sanctum::actingAs($this->admin());
        $this->putJson('/api/v1/admin/site-status', ['mode' => 'maintenance', 'title' => 'Back soon', 'message' => 'Upgrading for the Adhiveshan.', 'until' => now()->addHour()->setTimezone('Asia/Kolkata')->format('Y-m-d\TH:i'), 'web' => true, 'app' => false])
            ->assertOk()->assertJsonPath('data.mode', 'maintenance');
        $this->app['auth']->forgetGuards();
        $this->getJson('/api/v1/site')->assertJsonPath('data.status.mode', 'maintenance')
            ->assertJsonPath('data.status.title', 'Back soon')->assertJsonPath('data.status.web', true)->assertJsonPath('data.status.app', false);

        // Maintenance ends by itself at its "back at" time.
        $this->travel(2)->hours();
        \Illuminate\Support\Facades\Cache::flush();
        $this->getJson('/api/v1/site')->assertJsonPath('data.status.mode', 'live');
    }

    public function test_admins_set_store_links_and_only_real_store_addresses_are_accepted(): void
    {
        $this->getJson('/api/v1/site')->assertJsonPath('data.apps', ['android' => null, 'ios' => null]);
        Sanctum::actingAs($this->admin());

        $this->putJson('/api/v1/admin/app-links', ['android' => 'https://evil.example/play.google.com/store/apps/details?id=x'])->assertStatus(422);
        $this->putJson('/api/v1/admin/app-links', ['ios' => 'javascript:alert(1)//apps.apple.com/app/id1'])->assertStatus(422);

        $android = 'https://play.google.com/store/apps/details?id=com.abvp.connect';
        $ios = 'https://apps.apple.com/in/app/abvp-connect/id1234567890';
        $this->putJson('/api/v1/admin/app-links', ['android' => $android, 'ios' => $ios])->assertOk();
        $this->getJson('/api/v1/site')->assertJsonPath('data.apps', ['android' => $android, 'ios' => $ios]);

        $this->putJson('/api/v1/admin/app-links', ['android' => $android, 'ios' => null])->assertOk()->assertJsonPath('data.ios', null);
    }
}
