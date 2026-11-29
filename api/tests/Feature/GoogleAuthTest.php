<?php

namespace Tests\Feature;

use App\Models\User;
use Database\Seeders\DatabaseSeeder;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\Http;
use Tests\TestCase;

class GoogleAuthTest extends TestCase
{
    use RefreshDatabase;

    protected function setUp(): void
    {
        parent::setUp();
        $this->seed(DatabaseSeeder::class);
        config(['services.google.client_ids' => 'web-client.apps.googleusercontent.com, android-client.apps.googleusercontent.com']);
    }

    private function googleSays(array $claims, int $status = 200): void
    {
        Http::fake(['oauth2.googleapis.com/*' => Http::response($claims + [
            'iss' => 'https://accounts.google.com', 'aud' => 'android-client.apps.googleusercontent.com', 'sub' => '1122334455',
            'email' => 'ravi@example.com', 'email_verified' => 'true', 'name' => 'Ravi', 'exp' => (string) (time() + 600),
        ], $status)]);
    }

    public function test_first_google_sign_in_links_after_one_otp_then_signs_in_directly(): void
    {
        $this->googleSays([]);
        $first = $this->postJson('/api/v1/auth/google', ['id_token' => 'token-from-phone'])->assertOk()
            ->assertJsonPath('data.linked', false)
            ->assertJsonPath('data.email', 'ravi@example.com');
        $this->assertArrayNotHasKey('token', $first->json('data'));
        $link = $first->json('data.link_token');

        $this->postJson('/api/v1/auth/send-otp', ['mobile' => '9876543210'])->assertOk();
        $this->postJson('/api/v1/auth/verify-otp', ['mobile' => '9876543210', 'code' => '123456', 'google_link_token' => $link])
            ->assertOk()->assertJsonPath('data.google_linked', true);
        $user = User::where('mobile', '+919876543210')->first();
        $this->assertSame('1122334455', $user->google_id);
        $this->assertSame('ravi@example.com', $user->google_email);

        // Next time: straight in.
        $this->postJson('/api/v1/auth/google', ['id_token' => 'token-again'])->assertOk()
            ->assertJsonPath('data.linked', true)
            ->assertJsonPath('data.is_new_user', false)
            ->assertJsonStructure(['data' => ['token', 'user']]);

        // The same Google account cannot be linked to a second number.
        $this->postJson('/api/v1/auth/send-otp', ['mobile' => '9876500000'])->assertOk();
        $this->postJson('/api/v1/auth/verify-otp', ['mobile' => '9876500000', 'code' => '123456', 'google_link_token' => $link])
            ->assertStatus(409)->assertJsonPath('error.code', 'GOOGLE_ALREADY_LINKED');
    }

    public function test_tokens_for_other_apps_unverified_or_expired_are_refused(): void
    {
        $this->googleSays(['aud' => 'someone-elses-app.apps.googleusercontent.com']);
        $this->postJson('/api/v1/auth/google', ['id_token' => 'x'])->assertStatus(401)->assertJsonPath('error.code', 'GOOGLE_TOKEN_INVALID');

        $this->googleSays(['email_verified' => 'false']);
        $this->postJson('/api/v1/auth/google', ['id_token' => 'x'])->assertStatus(401);

        $this->googleSays(['exp' => (string) (time() - 5)]);
        $this->postJson('/api/v1/auth/google', ['id_token' => 'x'])->assertStatus(401);

        $this->googleSays(['error' => 'invalid_token'], 400);
        $this->postJson('/api/v1/auth/google', ['id_token' => 'x'])->assertStatus(401);

        $this->postJson('/api/v1/auth/send-otp', ['mobile' => '9876543210'])->assertOk();
        $this->postJson('/api/v1/auth/verify-otp', ['mobile' => '9876543210', 'code' => '123456', 'google_link_token' => 'tampered'])
            ->assertStatus(422)->assertJsonPath('error.code', 'GOOGLE_LINK_INVALID');
    }

    public function test_without_client_ids_google_sign_in_says_it_is_not_set_up(): void
    {
        config(['services.google.client_ids' => '']);
        $this->postJson('/api/v1/auth/google', ['id_token' => 'x'])->assertStatus(503)->assertJsonPath('error.code', 'GOOGLE_NOT_CONFIGURED');
    }

    public function test_suspended_members_cannot_sign_in_with_google(): void
    {
        $u = User::create(['mobile' => '+919811111111']);
        $u->forceFill(['google_id' => '1122334455', 'status' => 'suspended'])->save();
        $this->googleSays([]);
        $this->postJson('/api/v1/auth/google', ['id_token' => 'x'])->assertStatus(403)->assertJsonPath('error.code', 'ACCOUNT_SUSPENDED');
    }

    public function test_admin_sets_client_ids_and_a_new_google_user_completes_the_profile(): void
    {
        config(['services.google.client_ids' => null]);
        $this->getJson('/api/v1/auth/options')->assertJsonPath('data.google', false);

        $super = User::create(['mobile' => '+919700000001']);
        \App\Models\RoleAssignment::create(['user_id' => $super->id, 'role' => 'super_admin', 'org_unit_id' => \App\Models\OrgUnit::where('name', 'Bharat')->value('id')]);
        \Laravel\Sanctum\Sanctum::actingAs($super);
        $this->putJson('/api/v1/admin/settings/sign-in', ['google_web_client_id' => 'not-an-id'])->assertStatus(422);
        $this->putJson('/api/v1/admin/settings/sign-in', ['google_web_client_id' => '123456789-abcdef.apps.googleusercontent.com'])
            ->assertOk()->assertJsonPath('data.google_enabled', true);
        $this->app['auth']->forgetGuards();
        $this->getJson('/api/v1/auth/options')->assertJsonPath('data.google', true)
            ->assertJsonPath('data.google_web_client_id', '123456789-abcdef.apps.googleusercontent.com');

        // Android and web tokens are issued to the web client ID.
        $this->googleSays(['aud' => '123456789-abcdef.apps.googleusercontent.com', 'sub' => '998877', 'email' => 'sita@example.com', 'name' => 'Sita Rao']);
        $link = $this->postJson('/api/v1/auth/google', ['id_token' => 't'])->assertOk()->json('data.link_token');
        $this->postJson('/api/v1/auth/send-otp', ['mobile' => '9876511122'])->assertOk();
        $r = $this->postJson('/api/v1/auth/verify-otp', ['mobile' => '9876511122', 'code' => '123456', 'google_link_token' => $link])->assertOk();
        $r->assertJsonPath('data.user.email', 'sita@example.com')->assertJsonPath('data.user.name', 'Sita Rao');
        $this->assertEqualsCanonicalizing(['gender', 'area'], $r->json('data.user.missing'));

        $token = $r->json('data.token');
        $district = \App\Models\OrgUnit::where('type', 'district')->value('id');
        $this->withToken($token)->patchJson('/api/v1/me/profile', ['full_name' => 'Sita Rao', 'gender' => 'female', 'org_unit_id' => $district])->assertOk();
        $this->withToken($token)->getJson('/api/v1/auth/me')->assertOk()->assertJsonPath('data.missing', []);
    }
}
