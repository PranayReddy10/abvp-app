<?php

namespace Tests\Feature;

use App\Models\OrgUnit;
use App\Models\RoleAssignment;
use App\Models\Setting;
use App\Models\User;
use Database\Seeders\DatabaseSeeder;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Laravel\Sanctum\Sanctum;
use Tests\TestCase;

/** Settings → Sign-in → Two-step sign-in for admins. */
class AdminTwoStepTest extends TestCase
{
    use RefreshDatabase;

    protected function setUp(): void
    {
        parent::setUp();
        $this->seed(DatabaseSeeder::class);
        config(['abvp.otp.fixed_code' => '123456']);
    }

    private function admin(): User
    {
        $a = User::create(['mobile' => '+919876500999', 'name' => 'Admin']);
        $a->forceFill(['password' => 'Admin@2026'])->save();
        RoleAssignment::create(['user_id' => $a->id, 'role' => 'super_admin', 'org_unit_id' => OrgUnit::where('type', 'national')->value('id')]);

        return $a;
    }

    public function test_admin_panel_password_sign_in_needs_the_code_when_on(): void
    {
        $admin = $this->admin();
        Sanctum::actingAs($admin);
        $this->putJson('/api/v1/admin/settings/sign-in', ['admin_two_step' => true])->assertOk()->assertJsonPath('data.admin_two_step', true);
        $this->app['auth']->forgetGuards();

        $r = $this->postJson('/api/v1/auth/password', ['login' => '9876500999', 'password' => 'Admin@2026', 'device_name' => 'admin-web'])
            ->assertOk()->assertJsonPath('data.two_step', true)->assertJsonPath('data.via', 'sms')->assertJsonMissingPath('data.token');
        $challenge = $r->json('data.challenge');

        $this->postJson('/api/v1/auth/two-step', ['challenge' => $challenge, 'code' => '000000'])->assertStatus(422);
        $this->postJson('/api/v1/auth/two-step/resend', ['challenge' => $challenge])->assertOk();
        $token = $this->postJson('/api/v1/auth/two-step', ['challenge' => $challenge, 'code' => '123456', 'device_name' => 'admin-web'])
            ->assertOk()->json('data.token');
        $this->assertNotEmpty($token);
        $this->withToken($token)->getJson('/api/v1/admin/dashboard')->assertOk();

        // A broken or expired challenge is refused.
        $this->postJson('/api/v1/auth/two-step', ['challenge' => 'nope', 'code' => '123456'])->assertStatus(422)->assertJsonPath('error.code', 'TWO_STEP_EXPIRED');
    }

    public function test_a_password_token_from_the_app_cannot_use_admin_routes_while_on(): void
    {
        $this->admin();
        Setting::putMany(['security.admin_two_step' => '1']);
        $token = $this->postJson('/api/v1/auth/password', ['login' => '9876500999', 'password' => 'Admin@2026', 'device_name' => 'mobile'])
            ->assertOk()->json('data.token');
        $this->withToken($token)->getJson('/api/v1/auth/me')->assertOk();
        $this->withToken($token)->getJson('/api/v1/admin/dashboard')->assertStatus(403)->assertJsonPath('error.code', 'TWO_STEP_REQUIRED');
    }

    public function test_off_by_default_and_sms_code_sign_in_needs_no_second_code(): void
    {
        $this->admin();
        $token = $this->postJson('/api/v1/auth/password', ['login' => '9876500999', 'password' => 'Admin@2026', 'device_name' => 'admin-web'])
            ->assertOk()->json('data.token');
        $this->withToken($token)->getJson('/api/v1/admin/dashboard')->assertOk();
        $this->app['auth']->forgetGuards();

        Setting::putMany(['security.admin_two_step' => '1']);
        $this->postJson('/api/v1/auth/send-otp', ['mobile' => '9876500999'])->assertOk();
        $t2 = $this->postJson('/api/v1/auth/verify-otp', ['mobile' => '9876500999', 'code' => '123456', 'device_name' => 'admin-web'])->assertOk()->json('data.token');
        $this->app['auth']->forgetGuards();
        $this->withToken($t2)->getJson('/api/v1/admin/dashboard')->assertOk();
    }

    public function test_members_without_roles_are_never_asked(): void
    {
        Setting::putMany(['security.admin_two_step' => '1']);
        $u = User::create(['mobile' => '+919876500111', 'name' => 'Member']);
        $u->forceFill(['password' => 'Member@2026'])->save();
        $this->postJson('/api/v1/auth/password', ['login' => '9876500111', 'password' => 'Member@2026', 'device_name' => 'admin-web'])
            ->assertOk()->assertJsonMissingPath('data.two_step');
    }
}
