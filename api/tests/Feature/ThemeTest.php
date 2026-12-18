<?php

namespace Tests\Feature;

use App\Models\OrgUnit;
use App\Models\RoleAssignment;
use App\Models\User;
use Database\Seeders\DatabaseSeeder;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Facades\Storage;
use Laravel\Sanctum\Sanctum;
use Tests\TestCase;

class ThemeTest extends TestCase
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
        $u = User::create(['mobile' => '+919811300001', 'name' => 'Admin']);
        RoleAssignment::create(['user_id' => $u->id, 'role' => 'super_admin', 'org_unit_id' => OrgUnit::query()->value('id')]);

        return $u;
    }

    public function test_the_telangana_theme_shows_on_home_between_its_dates(): void
    {
        $this->getJson('/api/v1/site')->assertOk()->assertJsonPath('data.theme', null);
        Sanctum::actingAs($this->admin());
        $this->putJson('/api/v1/admin/theme', [
            'on' => true, 'preset' => 'telangana', 'title' => null, 'subtitle' => 'See you in Hyderabad',
            'link' => '/guide', 'link_label' => 'Open guide', 'until' => now()->addDays(3)->toIso8601String(),
        ])->assertOk();
        $this->getJson('/api/v1/site')
            ->assertJsonPath('data.theme.preset', 'telangana')
            ->assertJsonPath('data.theme.title', 'Swagatam to Bhagyanagar')
            ->assertJsonPath('data.theme.subtitle', 'See you in Hyderabad')
            ->assertJsonPath('data.theme.link', '/guide')
            ->assertJsonPath('data.theme.image_url', rtrim(config('abvp.web_url'), '/').'/themes/telangana-sunset-skyline.webp')
            ->assertJsonPath('data.theme.garland', true)
            ->assertJsonPath('data.theme.garland_url', rtrim(config('abvp.web_url'), '/').'/themes/telangana-lights.webp')
            ->assertJsonPath('data.theme.top', '#a02000');

        $this->travel(4)->days();
        $this->getJson('/api/v1/site')->assertJsonPath('data.theme', null);
    }

    public function test_a_custom_banner_needs_an_upload_first(): void
    {
        Sanctum::actingAs($this->admin());
        $this->putJson('/api/v1/admin/theme', ['on' => true, 'preset' => 'custom'])->assertStatus(422);
        $this->post('/api/v1/admin/theme/banner', ['banner' => UploadedFile::fake()->image('b.jpg', 1500, 620)], ['Accept' => 'application/json'])->assertOk();
        $this->putJson('/api/v1/admin/theme', ['on' => true, 'preset' => 'custom', 'title' => 'Happy Diwali', 'garland' => true, 'top' => '#1b1464', 'bottom' => '#e67700'])->assertOk();
        $url = $this->getJson('/api/v1/site')->assertJsonPath('data.theme.title', 'Happy Diwali')
            ->assertJsonPath('data.theme.garland', true)->assertJsonPath('data.theme.top', '#1b1464')
            ->assertJsonPath('data.theme.bottom', '#e67700')->json('data.theme.image_url');
        $this->assertStringContainsString('/api/v1/theme/banner', $url);
        $this->get('/api/v1/theme/banner')->assertOk();
    }
}
