<?php

namespace Tests\Feature;

use App\Models\OrgUnit;
use App\Models\RoleAssignment;
use App\Models\User;
use Database\Seeders\DatabaseSeeder;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\Storage;
use Laravel\Sanctum\Sanctum;
use Tests\TestCase;

/** Settings → Health check (on demand) and the "mobile verified" flag. */
class HealthCheckTest extends TestCase
{
    use RefreshDatabase;

    public function test_super_admins_run_the_health_check_on_demand(): void
    {
        $this->seed(DatabaseSeeder::class);
        Storage::fake(config('abvp.media_disk'));
        $a = User::create(['mobile' => '+919876500999', 'name' => 'Admin']);
        RoleAssignment::create(['user_id' => $a->id, 'role' => 'super_admin', 'org_unit_id' => OrgUnit::where('type', 'national')->value('id')]);
        Sanctum::actingAs($a);

        $r = $this->postJson('/api/v1/admin/settings/health')->assertOk();
        $checks = collect($r->json('data.checks'))->keyBy('key');
        $this->assertSame('ok', $checks['database']['status']);
        $this->assertSame('ok', $checks['migrations']['status']);
        $this->assertSame('ok', $checks['storage']['status']);
        $this->assertSame('ok', $checks['cache']['status']);
        $this->assertArrayHasKey('sms', $checks->all());

        $member = User::create(['mobile' => '+919876500111', 'name' => 'Member']);
        Sanctum::actingAs($member);
        $this->postJson('/api/v1/admin/settings/health')->assertForbidden();
    }

    public function test_me_says_whether_the_mobile_is_verified(): void
    {
        $u = User::create(['mobile' => '+919876500222', 'name' => 'M']);
        Sanctum::actingAs($u);
        $this->getJson('/api/v1/auth/me')->assertOk()->assertJsonPath('data.mobile_verified', false);
        $u->forceFill(['mobile_verified_at' => now()])->save();
        $this->getJson('/api/v1/auth/me')->assertOk()->assertJsonPath('data.mobile_verified', true);
    }
}
