<?php

namespace Tests\Feature;

use App\Models\OrgUnit;
use App\Models\RoleAssignment;
use App\Models\Setting;
use App\Models\User;
use App\Services\MailSettings;
use App\Services\SignInSettings;
use App\Services\Sms\SmsSender;
use Database\Seeders\DatabaseSeeder;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Mail;
use Laravel\Sanctum\Sanctum;
use Tests\TestCase;

/** Settings → Email (SMTP) and SMS through 2Factor. */
class MessagingSettingsTest extends TestCase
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

    public function test_smtp_settings_are_saved_applied_and_tested(): void
    {
        Sanctum::actingAs($this->admin());
        $this->putJson('/api/v1/admin/settings/mail', ['host' => 'smtp.hostinger.com'])
            ->assertStatus(422)->assertJsonPath('error.code', 'MAIL_FROM');

        $this->putJson('/api/v1/admin/settings/mail', ['host' => 'smtp.hostinger.com', 'port' => 465, 'encryption' => 'ssl',
            'username' => 'no-reply@abvpconnect.org', 'password' => 'secret-pass', 'from_address' => 'no-reply@abvpconnect.org', 'from_name' => 'ABVP Connect'])
            ->assertOk()->assertJsonPath('data.configured', true)->assertJsonPath('data.has_password', true)
            ->assertJsonMissing(['password' => 'secret-pass']);
        $this->assertNotSame('secret-pass', Setting::where('key', 'mail.password_secret')->value('value')); // encrypted

        // Saving again without a password keeps the saved one.
        $this->putJson('/api/v1/admin/settings/mail', ['host' => 'smtp.hostinger.com', 'port' => 465, 'encryption' => 'ssl',
            'username' => 'no-reply@abvpconnect.org', 'from_address' => 'no-reply@abvpconnect.org'])->assertOk()->assertJsonPath('data.has_password', true);

        MailSettings::apply();
        $this->assertSame('smtp', config('mail.default'));
        $this->assertSame('smtps', config('mail.mailers.smtp.scheme'));
        $this->assertSame('secret-pass', config('mail.mailers.smtp.password'));
        $this->assertTrue(SignInSettings::mailReady());

        Mail::fake();
        $this->postJson('/api/v1/admin/settings/mail/test', ['to' => 'someone@example.com'])->assertOk();
    }

    public function test_admins_see_how_many_are_active_now(): void
    {
        $admin = $this->admin();
        User::create(['mobile' => '+919876555551', 'name' => 'Recent'])->forceFill(['last_seen_at' => now()->subMinutes(3)])->save();
        User::create(['mobile' => '+919876555552', 'name' => 'Old'])->forceFill(['last_seen_at' => now()->subMinutes(30), 'last_login_at' => now()->subDays(3)])->save();
        $admin->forceFill(['last_login_at' => now()->subMinute()])->save();
        Sanctum::actingAs($admin);

        $r = $this->getJson('/api/v1/admin/accounts')->assertOk();
        $this->assertSame(2, $r->json('meta.active_now'));
        $names = collect($this->getJson('/api/v1/admin/accounts?status=active_now')->assertOk()->json('data'))->pluck('name')->sort()->values()->all();
        $this->assertSame(['Admin', 'Recent'], $names);
        $d = $this->getJson('/api/v1/admin/dashboard')->assertOk();
        $this->assertSame(2, $d->json('data.active_now'));
    }

    public function test_codes_go_out_through_sms_alert(): void
    {
        Sanctum::actingAs($this->admin());
        $this->putJson('/api/v1/admin/settings/sign-in', ['sms_driver' => 'smsalert', 'smsalert_key' => 'k-123456789', 'smsalert_sender' => 'ABVPCN', 'smsalert_text' => 'Your code is 123'])
            ->assertStatus(422)->assertJsonPath('error.code', 'SMSALERT_TEXT');
        $this->putJson('/api/v1/admin/settings/sign-in', ['sms_driver' => 'smsalert', 'smsalert_key' => 'k-123456789', 'smsalert_sender' => 'ABVPCN',
            'smsalert_text' => '{otp} is your ABVP Connect login code.'])
            ->assertOk()->assertJsonPath('data.sms_driver', 'smsalert')->assertJsonPath('data.smsalert.sender', 'ABVPCN')->assertJsonPath('data.smsalert.has_key', true);

        // Sender and message are optional (no DLT registration yet).
        $this->putJson('/api/v1/admin/settings/sign-in', ['sms_driver' => 'smsalert', 'smsalert_sender' => '', 'smsalert_text' => ''])
            ->assertOk()->assertJsonPath('data.smsalert.sender', null);
        Http::fake(['www.smsalert.co.in/*' => Http::sequence()->push(['status' => 'success', 'description' => ['batchid' => '0']])->push(['status' => 'success', 'description' => ['batchid' => '1']])->push(['status' => 'error', 'description' => 'Invalid Sender'])]);
        $this->app->forgetInstance(SmsSender::class);
        $this->postJson('/api/v1/auth/send-otp', ['mobile' => '9876544444'])->assertOk();
        Http::assertSent(fn ($r) => str_starts_with($r->url(), 'https://www.smsalert.co.in/api/push.json') && $r->method() === 'POST' && $r['sender'] === 'CVDEMO'
            && str_contains($r['text'], 'is your ABVP Connect verification code'));
        $this->putJson('/api/v1/admin/settings/sign-in', ['smsalert_sender' => 'ABVPCN', 'smsalert_text' => '{otp} is your ABVP Connect login code.'])->assertOk();

        $this->app->forgetInstance(SmsSender::class);
        $this->postJson('/api/v1/auth/send-otp', ['mobile' => '9876533333'])->assertOk();
        Http::assertSent(fn ($r) => str_starts_with($r->url(), 'https://www.smsalert.co.in/api/push.json') && $r['mobileno'] === '9876533333'
            && $r['sender'] === 'ABVPCN' && preg_match('/^\d{6} is your ABVP Connect login code\.$/', $r['text']));

        $this->postJson('/api/v1/admin/settings/sign-in/test-sms', ['mobile' => '9876533333', 'driver' => 'smsalert'])
            ->assertStatus(422)->assertJsonPath('error.code', 'SMS_TEST_FAILED');
    }

    public function test_codes_go_out_through_2factor(): void
    {
        Sanctum::actingAs($this->admin());
        $this->putJson('/api/v1/admin/settings/sign-in', ['sms_driver' => 'twofactor'])
            ->assertStatus(422)->assertJsonPath('error.code', 'TWOFACTOR_INCOMPLETE');
        // A key without a template would make 2Factor call instead of text: refused.
        $this->putJson('/api/v1/admin/settings/sign-in', ['sms_driver' => 'twofactor', 'twofactor_key' => 'abcd-1234-efgh-5678'])
            ->assertStatus(422)->assertJsonPath('error.code', 'TWOFACTOR_INCOMPLETE');
        $this->putJson('/api/v1/admin/settings/sign-in', ['sms_driver' => 'twofactor', 'twofactor_key' => 'abcd-1234-efgh-5678', 'twofactor_template' => 'ABVPOTP'])
            ->assertOk()->assertJsonPath('data.sms_driver', 'twofactor')->assertJsonPath('data.twofactor.has_key', true)
            ->assertJsonPath('data.twofactor.template', 'ABVPOTP');
        $this->assertTrue(SignInSettings::smsReady());

        Http::fake(['2factor.in/*' => Http::sequence()->push(['Status' => 'Success', 'Details' => 'session-1'])->push(['Status' => 'Error', 'Details' => 'Invalid API Key'])]);
        $this->app->forgetInstance(SmsSender::class);
        $this->postJson('/api/v1/auth/send-otp', ['mobile' => '9876522222'])->assertOk();
        Http::assertSent(fn ($r) => str_starts_with($r->url(), 'https://2factor.in/API/V1/abcd-1234-efgh-5678/SMS/919876522222/') && str_ends_with($r->url(), '/ABVPOTP'));

        $this->postJson('/api/v1/admin/settings/sign-in/test-sms', ['mobile' => '9876522222', 'driver' => 'twofactor'])
            ->assertStatus(422)->assertJsonPath('error.code', 'SMS_TEST_FAILED');
    }
}
