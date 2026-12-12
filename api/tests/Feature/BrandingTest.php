<?php

namespace Tests\Feature;

use App\Models\RoleAssignment;
use App\Models\User;
use Database\Seeders\DatabaseSeeder;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Facades\Storage;
use Laravel\Sanctum\Sanctum;
use Tests\TestCase;

class BrandingTest extends TestCase
{
    use RefreshDatabase;

    protected function setUp(): void
    {
        parent::setUp();
        $this->seed(DatabaseSeeder::class);
        Storage::fake(config('abvp.media_disk'));
    }

    private function admin(): User
    {
        $u = User::create(['mobile' => '+919811100001', 'name' => 'Admin']);
        RoleAssignment::create(['user_id' => $u->id, 'role' => 'super_admin', 'org_unit_id' => \App\Models\OrgUnit::query()->value('id')]);

        return $u;
    }

    public function test_defaults_use_the_built_in_emblem_and_icon(): void
    {
        $this->getJson('/api/v1/site')->assertOk()
            ->assertJsonPath('data.brand.logo_url', null)
            ->assertJsonPath('data.brand.app_icon', 'default');
        $this->get('/api/v1/brand/logo')->assertNotFound();
    }

    public function test_admin_uploads_and_removes_a_logo(): void
    {
        Sanctum::actingAs($this->admin());
        $res = $this->post('/api/v1/admin/branding/logo', ['logo' => UploadedFile::fake()->image('logo.png', 512, 512)], ['Accept' => 'application/json'])->assertOk();
        $url = $res->json('data.logo_url');
        $this->assertStringContainsString('/api/v1/brand/logo?v=', $url);

        $this->getJson('/api/v1/site')->assertJsonPath('data.brand.logo_url', $url);
        $this->get('/api/v1/brand/logo')->assertOk()->assertHeader('Cache-Control');

        // A new upload gets a new version (so apps download it again).
        $res2 = $this->post('/api/v1/admin/branding/logo', ['logo' => UploadedFile::fake()->image('logo2.png', 600, 600)], ['Accept' => 'application/json'])->assertOk();
        $this->assertNotSame($url, $res2->json('data.logo_url'));

        $this->deleteJson('/api/v1/admin/branding/logo')->assertOk()->assertJsonPath('data.logo_url', null);
        $this->get('/api/v1/brand/logo')->assertNotFound();
    }

    public function test_bad_logos_are_refused(): void
    {
        Sanctum::actingAs($this->admin());
        $h = ['Accept' => 'application/json'];
        $this->post('/api/v1/admin/branding/logo', ['logo' => UploadedFile::fake()->image('small.png', 100, 100)], $h)->assertStatus(422);
        $this->post('/api/v1/admin/branding/logo', ['logo' => UploadedFile::fake()->image('wide.png', 1200, 400)], $h)->assertStatus(422);
        $this->post('/api/v1/admin/branding/logo', ['logo' => UploadedFile::fake()->create('doc.pdf', 10, 'application/pdf')], $h)->assertStatus(422);
    }

    public function test_admin_picks_the_app_icon(): void
    {
        Sanctum::actingAs($this->admin());
        $this->putJson('/api/v1/admin/branding/icon', ['app_icon' => 'tiranga'])->assertOk();
        $this->getJson('/api/v1/site')->assertJsonPath('data.brand.app_icon', 'tiranga');
        $this->putJson('/api/v1/admin/branding/icon', ['app_icon' => 'adhiveshan'])->assertOk();
        $this->putJson('/api/v1/admin/branding/icon', ['app_icon' => 'something'])->assertStatus(422);
    }

    public function test_only_settings_admins_can_change_branding(): void
    {
        Sanctum::actingAs(User::create(['mobile' => '+919811100002', 'name' => 'Member']));
        $this->putJson('/api/v1/admin/branding/icon', ['app_icon' => 'night'])->assertForbidden();
        $this->deleteJson('/api/v1/admin/branding/logo')->assertForbidden();
    }
}
