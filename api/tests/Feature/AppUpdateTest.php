<?php

namespace Tests\Feature;

use App\Models\RoleAssignment;
use App\Models\User;
use Database\Seeders\DatabaseSeeder;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Laravel\Sanctum\Sanctum;
use Tests\TestCase;

class AppUpdateTest extends TestCase
{
    use RefreshDatabase;

    protected function setUp(): void
    {
        parent::setUp();
        $this->seed(DatabaseSeeder::class);
    }

    private function admin(): User
    {
        $u = User::create(['mobile' => '+919811100001', 'name' => 'Admin']);
        RoleAssignment::create(['user_id' => $u->id, 'role' => 'super_admin', 'org_unit_id' => \App\Models\OrgUnit::query()->value('id')]);

        return $u;
    }

    public function test_versions_are_empty_until_set_and_readable_without_sign_in(): void
    {
        $this->getJson('/api/v1/app/version')->assertOk()
            ->assertJsonPath('data.android.min', null)
            ->assertJsonPath('data.ios.latest', null);
    }

    public function test_admin_sets_minimum_and_latest_versions(): void
    {
        Sanctum::actingAs($this->admin());
        $this->putJson('/api/v1/admin/app-update', [
            'min_android' => '1.1.5', 'latest_android' => '1.2.0',
            'min_ios' => '1.1.5', 'latest_ios' => '1.2.0',
            'message' => 'New help desk and campus map.',
        ])->assertOk();

        $this->getJson('/api/v1/app/version')->assertOk()
            ->assertJsonPath('data.android.min', '1.1.5')
            ->assertJsonPath('data.android.latest', '1.2.0')
            ->assertJsonPath('data.ios.min', '1.1.5')
            ->assertJsonPath('data.message', 'New help desk and campus map.');
    }

    public function test_allow_not_now_is_on_by_default_and_can_be_switched_off(): void
    {
        $this->getJson('/api/v1/app/version')->assertJsonPath('data.allow_skip', true);

        Sanctum::actingAs($this->admin());
        $this->putJson('/api/v1/admin/app-update', ['min_android' => '1.1.5', 'allow_skip' => false])->assertOk();
        $this->getJson('/api/v1/app/version')->assertJsonPath('data.allow_skip', false);

        // Saving without the switch keeps the choice.
        $this->putJson('/api/v1/admin/app-update', ['min_android' => '1.1.6'])->assertOk();
        $this->getJson('/api/v1/app/version')->assertJsonPath('data.allow_skip', false);

        $this->putJson('/api/v1/admin/app-update', ['allow_skip' => true])->assertOk();
        $this->getJson('/api/v1/app/version')->assertJsonPath('data.allow_skip', true);
    }

    public function test_bad_versions_are_refused(): void
    {
        Sanctum::actingAs($this->admin());
        $this->putJson('/api/v1/admin/app-update', ['min_android' => 'latest'])->assertStatus(422);
        $this->putJson('/api/v1/admin/app-update', ['min_ios' => '2.0.0', 'latest_ios' => '1.5.0'])->assertStatus(422);
    }

    public function test_only_settings_admins_can_change_it(): void
    {
        Sanctum::actingAs(User::create(['mobile' => '+919811100002', 'name' => 'Member']));
        $this->putJson('/api/v1/admin/app-update', ['min_android' => '9.9.9'])->assertForbidden();
    }
}
