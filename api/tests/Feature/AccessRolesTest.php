<?php

namespace Tests\Feature;

use App\Models\MemberProfile;
use App\Models\OrgUnit;
use App\Models\RoleAssignment;
use App\Models\User;
use App\Services\RoleCatalog;
use Database\Seeders\DatabaseSeeder;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Laravel\Sanctum\Sanctum;
use Tests\TestCase;

class AccessRolesTest extends TestCase
{
    use RefreshDatabase;

    private int $seq = 0;

    protected function setUp(): void
    {
        parent::setUp();
        $this->seed(DatabaseSeeder::class);
        RoleCatalog::refresh();
    }

    protected function tearDown(): void
    {
        RoleCatalog::refresh();
        parent::tearDown();
    }

    private function person(string $role = '', string $unit = 'Bharat'): User
    {
        $this->seq++;
        $u = User::create(['mobile' => '+9196200'.str_pad((string) $this->seq, 5, '0', STR_PAD_LEFT)]);
        $p = new MemberProfile(['full_name' => 'Person '.$this->seq, 'org_unit_id' => OrgUnit::where('name', $unit)->value('id')]);
        $p->user_id = $u->id;
        $p->member_id = 'R'.$this->seq;
        $p->membership_status = 'approved';
        $p->save();
        if ($role) {
            RoleAssignment::create(['user_id' => $u->id, 'role' => $role, 'org_unit_id' => OrgUnit::where('name', $unit)->value('id')]);
        }

        return $u;
    }

    public function test_built_in_roles_keep_todays_access(): void
    {
        Sanctum::actingAs($this->person('state_admin', 'Telangana'));
        $r = $this->getJson('/api/v1/admin/access/roles')->assertOk();
        $this->assertSame(['super_admin', 'national_admin', 'state_admin', 'district_admin', 'vibhag_admin', 'verification_officer'], collect($r->json('data.roles'))->pluck('key')->all());
        $state = collect($r->json('data.roles'))->firstWhere('key', 'state_admin');
        $this->assertContains('accounts.manage', $state['permissions']);
        $this->assertNotContains('settings.manage', $state['permissions']);
        // Only super admins change roles.
        $this->postJson('/api/v1/admin/access/roles', ['label' => 'Media team', 'rank' => 35, 'permissions' => ['admin.access']])->assertStatus(403);
    }

    public function test_super_admin_creates_a_role_and_it_grants_exactly_what_was_ticked(): void
    {
        $super = $this->person('super_admin');
        Sanctum::actingAs($super);
        $this->postJson('/api/v1/admin/access/roles', ['label' => 'Media team', 'rank' => 35, 'permissions' => ['admin.access', 'feed.moderate'], 'description' => 'Runs the community'])
            ->assertOk()->assertJsonPath('data.roles.5.key', 'media_team')->assertJsonPath('data.roles.5.permissions', ['admin.access', 'feed.moderate']);
        $this->postJson('/api/v1/admin/access/roles', ['label' => 'Bad', 'rank' => 100])->assertStatus(422);

        $media = $this->person('', 'Telangana');
        $this->postJson('/api/v1/admin/role-assignments', ['member_id' => $media->profile->member_id, 'role' => 'media_team', 'org_unit_id' => OrgUnit::where('name', 'Telangana')->value('id')])->assertCreated();

        $this->app['auth']->forgetGuards();
        app(\App\Services\AccessControl::class)->forget($media);
        Sanctum::actingAs($media->fresh());
        $this->getJson('/api/v1/auth/me')->assertOk()->assertJsonPath('data.permissions', ['admin.access', 'feed.moderate']);
        $this->getJson('/api/v1/admin/moderation')->assertOk();
        $this->getJson('/api/v1/admin/accounts')->assertStatus(403);

        // In use: cannot be deleted; built-in roles never.
        $this->app['auth']->forgetGuards();
        Sanctum::actingAs($super);
        $this->deleteJson('/api/v1/admin/access/roles/media_team')->assertStatus(422)->assertJsonPath('error.code', 'ROLE_IN_USE');
        $this->deleteJson('/api/v1/admin/access/roles/state_admin')->assertStatus(422)->assertJsonPath('error.code', 'SYSTEM_ROLE');
    }

    public function test_changing_a_built_in_role_changes_access_and_super_admin_keeps_everything(): void
    {
        $super = $this->person('super_admin');
        $national = $this->person('national_admin');
        Sanctum::actingAs($super);
        $this->patchJson('/api/v1/admin/access/roles/national_admin', ['label' => 'National Admin', 'rank' => 90, 'permissions' => ['admin.access', 'members.view']])->assertOk();
        // Super admin cannot be reduced.
        $this->patchJson('/api/v1/admin/access/roles/super_admin', ['label' => 'Super Admin', 'permissions' => []])->assertOk();
        $this->getJson('/api/v1/admin/settings/sign-in')->assertOk();

        $this->app['auth']->forgetGuards();
        Sanctum::actingAs($national);
        $this->getJson('/api/v1/admin/security/overview')->assertStatus(403);
        $this->getJson('/api/v1/admin/members')->assertOk();
    }

    public function test_someone_given_edit_roles_still_cannot_raise_their_own_role(): void
    {
        $super = $this->person('super_admin');
        Sanctum::actingAs($super);
        // A super admin gives national admins the "Edit roles" permission.
        $this->patchJson('/api/v1/admin/access/roles/national_admin', ['label' => 'National Admin', 'rank' => 90, 'permissions' => ['admin.access', 'roles.manage']])->assertOk();

        $this->app['auth']->forgetGuards();
        Sanctum::actingAs($this->person('national_admin'));
        $this->getJson('/api/v1/admin/access/roles')->assertOk();
        $this->patchJson('/api/v1/admin/access/roles/national_admin', ['label' => 'National Admin', 'rank' => 99, 'permissions' => ['admin.access', 'roles.manage', 'settings.manage']])
            ->assertStatus(403)->assertJsonPath('error.code', 'SUPER_ADMIN_ONLY');
        $this->postJson('/api/v1/admin/access/roles', ['label' => 'Shadow', 'rank' => 99, 'permissions' => ['settings.manage']])->assertStatus(403);
    }
}
