<?php

namespace Tests\Feature;

use App\Models\MemberProfile;
use App\Models\OrgUnit;
use App\Models\RoleAssignment;
use App\Models\User;
use Database\Seeders\DatabaseSeeder;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Laravel\Sanctum\Sanctum;
use Tests\TestCase;

class SecurityTest extends TestCase
{
    use RefreshDatabase;

    protected function setUp(): void
    {
        parent::setUp();
        $this->seed(DatabaseSeeder::class);
        Cache::flush();
        Http::fake(['ip-api.com/*' => Http::response([['status' => 'success', 'query' => '203.0.113.9', 'country' => 'India', 'regionName' => 'Telangana', 'city' => 'Hyderabad', 'isp' => 'Test ISP']])]);
    }

    private function person(string $role = '', string $password = 'StrongPass1'): User
    {
        $u = User::create(['mobile' => '+919822'.random_int(100000, 999999)]);
        $u->forceFill(['password' => $password])->save();
        $p = new MemberProfile(['full_name' => 'Ravi Teja', 'org_unit_id' => OrgUnit::where('name', 'Bharat')->value('id')]);
        $p->user_id = $u->id;
        $p->member_id = 'S'.$u->id;
        $p->membership_status = 'approved';
        $p->save();
        if ($role) {
            RoleAssignment::create(['user_id' => $u->id, 'role' => $role, 'org_unit_id' => OrgUnit::where('name', 'Bharat')->value('id')]);
        }

        return $u;
    }

    private function login(User $u, string $password, string $ip = '203.0.113.9', string $device = 'mobile')
    {
        return $this->withServerVariables(['REMOTE_ADDR' => $ip])
            ->postJson('/api/v1/auth/password', ['login' => substr($u->mobile, 3), 'password' => $password, 'device_name' => $device]);
    }

    public function test_sign_ins_are_recorded_with_ip_and_counted(): void
    {
        $u = $this->person();
        $this->login($u, 'nope')->assertStatus(422);
        $this->login($u, 'StrongPass1')->assertOk();
        $this->login($u, 'StrongPass1', '198.51.100.7', 'web')->assertOk();

        $this->assertSame(1, DB::table('login_events')->where('success', false)->where('reason', 'wrong_password')->count());
        $this->assertSame(2, DB::table('login_events')->where('user_id', $u->id)->where('success', true)->count());
        $this->assertSame('198.51.100.7', $u->fresh()->last_ip);
        // A sign-in from a new address tells the account owner.
        $this->assertDatabaseHas('app_notifications', ['user_id' => $u->id, 'type' => 'security_new_sign_in']);

        $admin = $this->person('super_admin');
        Sanctum::actingAs($admin);
        $o = $this->getJson('/api/v1/admin/security/overview')->assertOk();
        $o->assertJsonPath('data.today.logins', 2)->assertJsonPath('data.today.failed', 1)->assertJsonPath('data.today.people_signed_in', 1);
        $this->assertGreaterThanOrEqual(1, $o->json('data.today.active'));
        $this->assertGreaterThanOrEqual(2, $o->json('data.today.new_users'));
        $this->assertCount(14, $o->json('data.series'));

        $l = $this->getJson('/api/v1/admin/security/logins?status=failed')->assertOk();
        $l->assertJsonPath('data.0.reason', 'wrong_password')->assertJsonPath('data.0.ip', '203.0.113.9')
            ->assertJsonPath('data.0.place', 'Hyderabad, Telangana, India');
        $this->getJson('/api/v1/admin/security/logins?q=198.51.100.7')->assertOk()->assertJsonCount(1, 'data')->assertJsonPath('data.0.platform', 'website');
    }

    public function test_admins_see_where_each_person_uses_the_app(): void
    {
        $u = $this->person();
        $this->login($u, 'StrongPass1', '203.0.113.9', 'ios')->assertOk();
        $this->login($u, 'StrongPass1', '203.0.113.9', 'web')->assertOk();
        // An older app version signed in as "mobile"; it now says which phone on every request.
        $token = $this->login($u, 'StrongPass1')->json('data.token');
        Cache::flush();
        $this->withHeaders(['Authorization' => "Bearer $token", 'X-Platform' => 'android'])->getJson('/api/v1/notifications')->assertOk();

        $this->assertSame(['android', 'app', 'ios', 'website'], DB::table('user_platforms')->where('user_id', $u->id)->orderBy('platform')->pluck('platform')->all());
        $this->assertSame('ios', DB::table('login_events')->where('user_id', $u->id)->orderBy('id')->value('platform'));

        $admin = $this->person('super_admin');
        $this->app['auth']->forgetGuards();
        Sanctum::actingAs($admin);
        $this->getJson("/api/v1/admin/security/accounts/{$u->id}/sessions")->assertOk()->assertJsonCount(4, 'data.platforms')
            ->assertJsonPath('data.platforms.0.label', 'Android app');
        $o = $this->getJson('/api/v1/admin/security/overview')->assertOk();
        $this->assertSame(1, $o->json('data.platforms_30d.ios'));
        $this->assertSame('iPhone app', $o->json('data.platform_labels.ios'));
    }

    public function test_admins_block_an_ip_and_it_cannot_use_the_api(): void
    {
        $u = $this->person();
        Sanctum::actingAs($this->person('state_admin'));
        $this->getJson('/api/v1/admin/security/overview')->assertStatus(403);

        Sanctum::actingAs($this->person('super_admin'));
        $this->postJson('/api/v1/admin/security/blocked', ['ip' => '203.0.113.9', 'reason' => 'Many wrong passwords', 'hours' => 24])
            ->assertOk()->assertJsonPath('data.0.ip', '203.0.113.9')->assertJsonPath('data.0.active', true);

        $this->login($u, 'StrongPass1')->assertStatus(403)->assertJsonPath('error.code', 'ACCESS_BLOCKED');
        $this->login($u, 'StrongPass1', '198.51.100.7')->assertOk();

        $id = DB::table('blocked_ips')->value('id');
        $this->deleteJson("/api/v1/admin/security/blocked/$id")->assertOk()->assertJsonCount(0, 'data');
        $this->login($u, 'StrongPass1')->assertOk();
    }

    public function test_devices_can_be_listed_and_signed_out(): void
    {
        $u = $this->person();
        $t1 = $this->login($u, 'StrongPass1')->json('data.token');
        $this->login($u, 'StrongPass1', '198.51.100.7', 'web');
        $this->assertSame(2, $u->tokens()->count());

        $this->withToken($t1)->getJson('/api/v1/me/sessions')->assertOk()->assertJsonCount(2, 'data');
        $this->withToken($t1)->postJson('/api/v1/me/sessions/sign-out-others')->assertOk()->assertJsonPath('data.signed_out', 1);
        $this->assertSame(1, $u->tokens()->count());

        $this->app['auth']->forgetGuards();
        Sanctum::actingAs($this->person('super_admin'));
        $this->postJson("/api/v1/admin/security/accounts/{$u->id}/sign-out")->assertOk()->assertJsonPath('data.signed_out', 1);
        $this->assertSame(0, $u->tokens()->count());
    }

    public function test_a_faked_forwarded_for_header_does_not_change_the_visitor_ip(): void
    {
        \Illuminate\Support\Facades\Route::get('/__ip', fn (\Illuminate\Http\Request $r) => $r->ip());

        // From a normal visitor the header is ignored, so per-IP limits cannot be dodged.
        $this->withServerVariables(['REMOTE_ADDR' => '203.0.113.9'])
            ->withHeader('X-Forwarded-For', '1.2.3.4')
            ->get('/__ip')->assertSee('203.0.113.9');

        // From our own local proxy it is still used.
        $this->withServerVariables(['REMOTE_ADDR' => '127.0.0.1'])
            ->withHeader('X-Forwarded-For', '1.2.3.4')
            ->get('/__ip')->assertSee('1.2.3.4');
    }

    public function test_signed_out_api_calls_get_401_even_without_asking_for_json(): void
    {
        $this->get('/api/v1/admin/accounts')->assertStatus(401)
            ->assertJsonPath('error.code', 'UNAUTHENTICATED');
    }

    public function test_sign_in_tokens_expire(): void
    {
        $this->assertGreaterThan(0, (int) config('sanctum.expiration'));
        $user = User::create(['mobile' => '+919833'.random_int(100000, 999999), 'status' => 'active']);
        $token = $user->createToken('x')->plainTextToken;
        $this->withToken($token)->getJson('/api/v1/me/blocked')->assertOk();

        $this->travel((int) config('sanctum.expiration') + 1)->minutes();
        $this->app['auth']->forgetGuards();
        $this->withToken($token)->getJson('/api/v1/me/blocked')->assertStatus(401);
    }

    public function test_the_app_version_each_person_uses_shows_in_analysis(): void
    {
        $a = $this->person();
        $b = $this->person();
        $c = $this->person();
        $call = function (User $u, array $headers) {
            $this->app['auth']->forgetGuards();
            $token = $u->createToken('android')->plainTextToken;
            $this->withHeaders(['Authorization' => "Bearer $token"] + $headers)->getJson('/api/v1/notifications')->assertOk();
        };
        Cache::flush();
        $call($a, ['X-Platform' => 'android', 'X-App-Build' => '38', 'X-App-Version' => '1.3.8']);
        $call($b, ['X-Platform' => 'ios', 'X-App-Build' => '38', 'X-App-Version' => '1.3.8']);
        $call($c, ['X-Platform' => 'android', 'X-App-Build' => '37']); // an older app sends no version name
        // Nonsense headers are ignored, not stored.
        $call($a, ['X-Platform' => 'ios', 'X-App-Build' => 'drop table', 'X-App-Version' => '<b>1</b>']);

        $this->assertSame(38, (int) DB::table('user_platforms')->where('user_id', $a->id)->where('platform', 'android')->value('app_build'));
        $this->assertNull(DB::table('user_platforms')->where('user_id', $a->id)->where('platform', 'ios')->value('app_build'));

        // Updating the app is recorded straight away.
        $call($c, ['X-Platform' => 'android', 'X-App-Build' => '38', 'X-App-Version' => '1.3.8']);
        $this->assertSame('1.3.8', DB::table('user_platforms')->where('user_id', $c->id)->where('platform', 'android')->value('app_version'));

        $admin = $this->person('super_admin');
        $this->app['auth']->forgetGuards();
        Sanctum::actingAs($admin);
        $v = $this->getJson('/api/v1/admin/analytics/usage?days=30')->assertOk()->json('data.app_versions');
        $this->assertSame('1.3.8 (38)', $v[0]['label']);
        $this->assertSame(2, $v[0]['android']);
        $this->assertSame(1, $v[0]['ios']);
        $this->assertSame('Unknown (very old app)', $v[1]['label']);
        $this->assertSame(1, $v[1]['ios']); // $a's iPhone row, sent without a usable version

        $this->getJson("/api/v1/admin/security/accounts/{$c->id}/sessions")->assertOk()
            ->assertJsonPath('data.platforms.0.version', '1.3.8 (38)');
    }
}
