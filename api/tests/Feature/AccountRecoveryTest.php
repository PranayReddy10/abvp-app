<?php

namespace Tests\Feature;

use App\Models\OrgUnit;
use App\Models\RoleAssignment;
use App\Models\Setting;
use App\Models\User;
use App\Services\AppleIdToken;
use Database\Seeders\DatabaseSeeder;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\Hash;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Mail;
use Laravel\Sanctum\Sanctum;
use Tests\TestCase;

/** Sign-up linking to accounts admins made, forgot password, and Sign in with Apple. */
class AccountRecoveryTest extends TestCase
{
    use RefreshDatabase;

    protected function setUp(): void
    {
        parent::setUp();
        $this->seed(DatabaseSeeder::class);
    }

    private function admin(): User
    {
        $a = User::create(['mobile' => '+919876500999', 'name' => 'Admin']);
        $a->forceFill(['password' => 'Admin@2026'])->save();
        RoleAssignment::create(['user_id' => $a->id, 'role' => 'super_admin', 'org_unit_id' => OrgUnit::where('type', 'national')->value('id')]);

        return $a;
    }

    public function test_signing_up_with_a_number_an_admin_added_takes_over_that_account(): void
    {
        Setting::putMany(['auth.otp_enabled' => '0']);
        Sanctum::actingAs($this->admin());
        $made = $this->postJson('/api/v1/admin/accounts', ['name' => 'Ravi Kumar', 'mobile' => '9876511111', 'org_unit_id' => OrgUnit::where('type', 'state')->value('id')])
            ->assertCreated()->json('data');
        $this->app['auth']->forgetGuards();

        $r = $this->postJson('/api/v1/auth/register', ['mobile' => '98765 11111', 'name' => 'Ravi K', 'gender' => 'male',
            'password' => 'Ravi@2026x', 'password_confirmation' => 'Ravi@2026x'])->assertOk()
            ->assertJsonPath('data.is_new_user', false)->assertJsonPath('data.linked_existing', true);
        $this->assertSame($made['user_id'], $r->json('data.user.id'));
        $this->assertSame($made['member_id'], User::find($made['user_id'])->profile->member_id);
        $this->assertSame('Ravi Kumar', User::find($made['user_id'])->name); // the admin's details stay
        $this->assertSame(1, User::where('mobile', '+919876511111')->count());

        // Once used, the number cannot be taken over again.
        $this->postJson('/api/v1/auth/register', ['mobile' => '9876511111', 'name' => 'Someone', 'password' => 'Other@2026', 'password_confirmation' => 'Other@2026'])
            ->assertStatus(409)->assertJsonPath('error.code', 'ACCOUNT_EXISTS');
        $this->postJson('/api/v1/auth/password', ['login' => '9876511111', 'password' => 'Ravi@2026x'])->assertOk();
    }

    public function test_an_admin_account_is_never_taken_over_at_sign_up(): void
    {
        Setting::putMany(['auth.otp_enabled' => '0']);
        $boss = User::create(['mobile' => '+919876522222', 'name' => 'Boss']);
        RoleAssignment::create(['user_id' => $boss->id, 'role' => 'super_admin', 'org_unit_id' => OrgUnit::where('type', 'national')->value('id')]);
        $this->postJson('/api/v1/auth/register', ['mobile' => '9876522222', 'name' => 'Not Boss', 'password' => 'Take@2026x', 'password_confirmation' => 'Take@2026x'])
            ->assertStatus(409);
        $this->assertNull($boss->fresh()->password);
    }

    public function test_forgot_password_by_sms_code(): void
    {
        Setting::putMany(['auth.otp_enabled' => '0']); // works even with sign-in codes off
        $u = User::create(['mobile' => '+919876533333', 'name' => 'Sita']);
        $u->forceFill(['password' => 'OldPass@26'])->save();
        $u->createToken('old phone');

        $this->getJson('/api/v1/auth/options')->assertJsonPath('data.password_reset.sms', true);
        $this->postJson('/api/v1/auth/forgot-password', ['login' => '98765 33333'])->assertOk()->assertJsonPath('data.via', 'sms');
        // An unknown number gets the same answer.
        $this->postJson('/api/v1/auth/forgot-password', ['login' => '9876544444'])->assertOk()->assertJsonPath('data.via', 'sms');

        $this->postJson('/api/v1/auth/reset-password', ['login' => '9876533333', 'code' => '000000', 'password' => 'NewPass@26', 'password_confirmation' => 'NewPass@26'])
            ->assertStatus(422)->assertJsonPath('error.code', 'OTP_INVALID');
        $r = $this->postJson('/api/v1/auth/reset-password', ['login' => '9876533333', 'code' => '123456', 'password' => 'NewPass@26', 'password_confirmation' => 'NewPass@26'])
            ->assertOk()->assertJsonPath('data.password_reset', true);
        $this->assertNotEmpty($r->json('data.token'));
        $this->assertTrue(Hash::check('NewPass@26', $u->fresh()->password));
        $this->assertSame(1, $u->tokens()->count()); // the old phone is signed out
        // The code works once.
        $this->postJson('/api/v1/auth/reset-password', ['login' => '9876533333', 'code' => '123456', 'password' => 'Again@2026', 'password_confirmation' => 'Again@2026'])->assertStatus(422);
    }

    public function test_forgot_password_by_email(): void
    {
        Mail::fake();
        $u = User::create(['mobile' => '+919876555555', 'name' => 'Priya', 'email' => 'priya@example.com']);
        $this->postJson('/api/v1/auth/forgot-password', ['login' => 'Priya@example.com'])->assertOk()->assertJsonPath('data.via', 'email');
        $this->postJson('/api/v1/auth/reset-password', ['login' => 'priya@example.com', 'code' => '123456', 'password' => 'Priya@2026', 'password_confirmation' => 'Priya@2026'])->assertOk();
        $this->assertTrue(Hash::check('Priya@2026', $u->fresh()->password));
        $this->assertNull($u->fresh()->mobile_verified_at); // an email code does not prove the mobile
    }

    public function test_the_code_email_is_html_and_resets_are_limited_per_number(): void
    {
        config(['mail.default' => 'array']);
        Setting::putMany(['auth.otp_enabled' => '0']);
        User::create(['mobile' => '+919876577777', 'name' => 'Meena', 'email' => 'meena@example.com']);
        $this->postJson('/api/v1/auth/forgot-password', ['login' => 'meena@example.com'])->assertOk();
        $sent = app('mailer')->getSymfonyTransport()->messages();
        $this->assertCount(1, $sent);
        $msg = $sent[0]->getOriginalMessage();
        $this->assertStringContainsString('<html', (string) $msg->getHtmlBody());
        $this->assertStringContainsString('123456', (string) $msg->getHtmlBody());
        $this->assertStringContainsString('123456', (string) $msg->getTextBody());

        // Three codes per number in 10 minutes; a different number is not blocked.
        $this->postJson('/api/v1/auth/forgot-password', ['login' => '98765 88888'])->assertOk();
        $this->postJson('/api/v1/auth/forgot-password', ['login' => '+919876588888'])->assertOk();
        $this->postJson('/api/v1/auth/forgot-password', ['login' => '9876588888'])->assertOk();
        $this->postJson('/api/v1/auth/forgot-password', ['login' => '9876588888'])->assertStatus(429)
            ->assertJsonPath('error.message', fn ($m) => str_contains($m, 'minutes'));
        $this->postJson('/api/v1/auth/forgot-password', ['login' => '9876599999'])->assertOk();
    }

    public function test_an_admin_sets_a_new_password_for_someone(): void
    {
        $u = User::create(['mobile' => '+919876566666', 'name' => 'Kiran']);
        $u->createToken('phone');
        Sanctum::actingAs($this->admin());
        $this->putJson("/api/v1/admin/accounts/{$u->id}/password", ['password' => 'Kiran@2026'])->assertOk();
        $this->assertTrue(Hash::check('Kiran@2026', $u->fresh()->password));
        $this->assertSame(0, $u->tokens()->count());
    }

    private function appleKey(): array
    {
        $key = openssl_pkey_new(['private_key_bits' => 2048, 'private_key_type' => OPENSSL_KEYTYPE_RSA]);
        $d = openssl_pkey_get_details($key)['rsa'];
        $b64 = fn ($s) => rtrim(strtr(base64_encode($s), '+/', '-_'), '=');
        Http::fake(['appleid.apple.com/*' => Http::response(['keys' => [['kty' => 'RSA', 'kid' => 'K1', 'alg' => 'RS256', 'use' => 'sig', 'n' => $b64($d['n']), 'e' => $b64($d['e'])]]])]);

        return [$key, $b64];
    }

    private function appleToken($key, $b64, array $claims): string
    {
        $h = $b64(json_encode(['alg' => 'RS256', 'kid' => 'K1']));
        $p = $b64(json_encode($claims + ['iss' => AppleIdToken::ISSUER, 'aud' => 'org.abvpconnect.app', 'sub' => '001234.apple', 'exp' => time() + 600, 'email' => 'x1@privaterelay.appleid.com', 'is_private_email' => 'true']));
        openssl_sign("{$h}.{$p}", $sig, $key, OPENSSL_ALGO_SHA256);

        return "{$h}.{$p}.".$b64($sig);
    }

    public function test_sign_in_with_apple_is_switched_on_in_settings_and_links_like_google(): void
    {
        [$key, $b64] = $this->appleKey();
        $token = fn (array $c = []) => $this->appleToken($key, $b64, $c);

        // Off by default.
        $this->getJson('/api/v1/auth/options')->assertJsonPath('data.apple', false);
        $this->postJson('/api/v1/auth/apple', ['identity_token' => $token()])->assertStatus(503);

        Sanctum::actingAs($this->admin());
        $this->putJson('/api/v1/admin/settings/sign-in', ['apple_on' => true])->assertStatus(422);
        $this->putJson('/api/v1/admin/settings/sign-in', ['apple_on' => true, 'apple_bundle_id' => 'org.abvpconnect.app'])->assertOk()
            ->assertJsonPath('data.apple_enabled', true);
        $this->app['auth']->forgetGuards();
        $this->getJson('/api/v1/auth/options')->assertJsonPath('data.apple', true);

        // A forged or foreign token is refused.
        $this->postJson('/api/v1/auth/apple', ['identity_token' => $token(['aud' => 'com.other.app'])])->assertStatus(401);
        $this->postJson('/api/v1/auth/apple', ['identity_token' => $token(['exp' => time() - 10])])->assertStatus(401);
        $this->postJson('/api/v1/auth/apple', ['identity_token' => substr($token(), 0, -6).'AAAAAA'])->assertStatus(401);

        // First time: link with the mobile number (sign-in codes on).
        $first = $this->postJson('/api/v1/auth/apple', ['identity_token' => $token(), 'name' => 'Anil Rao'])->assertOk()
            ->assertJsonPath('data.linked', false)->assertJsonPath('data.email', null)->assertJsonPath('data.name', 'Anil Rao');
        $this->postJson('/api/v1/auth/send-otp', ['mobile' => '9876577777'])->assertOk();
        $this->postJson('/api/v1/auth/verify-otp', ['mobile' => '9876577777', 'code' => '123456', 'link_token' => $first->json('data.link_token')])
            ->assertOk()->assertJsonPath('data.apple_linked', true);
        $u = User::where('mobile', '+919876577777')->first();
        $this->assertSame('001234.apple', $u->apple_id);
        $this->assertSame('Anil Rao', $u->name);
        $this->assertNull($u->email); // the private relay address is not used as their email

        // Next time: straight in.
        $this->postJson('/api/v1/auth/apple', ['identity_token' => $token()])->assertOk()
            ->assertJsonPath('data.linked', true)->assertJsonPath('data.user.apple_linked', true);
    }
}
