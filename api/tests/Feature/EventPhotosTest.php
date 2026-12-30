<?php

namespace Tests\Feature;

use App\Models\MemberProfile;
use App\Models\OrgUnit;
use App\Models\RoleAssignment;
use App\Models\User;
use Database\Seeders\DatabaseSeeder;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Laravel\Sanctum\Sanctum;
use Tests\TestCase;

class EventPhotosTest extends TestCase
{
    use RefreshDatabase;

    protected function setUp(): void
    {
        parent::setUp();
        $this->seed(DatabaseSeeder::class);
    }

    public function test_kwikpic_link_shows_only_while_switched_on_and_only_kwikpic_links(): void
    {
        $this->getJson('/api/v1/site')->assertOk()->assertJsonPath('data.photos', null);

        $member = User::create(['mobile' => '+919000000311', 'name' => 'Member']);
        Sanctum::actingAs($member);
        $this->putJson('/api/v1/admin/event-photos', ['enabled' => true, 'url' => 'https://kwikpic.in/g/abc'])->assertForbidden();

        $admin = User::create(['mobile' => '+919000000312', 'name' => 'Admin']);
        $admin->profile()->create(['full_name' => 'Admin', 'membership_status' => MemberProfile::STATUS_APPROVED]);
        RoleAssignment::create(['user_id' => $admin->id, 'role' => 'super_admin', 'org_unit_id' => OrgUnit::where('type', 'national')->value('id')]);
        Sanctum::actingAs($admin);

        $this->putJson('/api/v1/admin/event-photos', ['enabled' => true])->assertStatus(422)->assertJsonPath('error.code', 'PHOTOS_URL_REQUIRED');
        foreach (['https://evil.com/kwikpic.in', 'http://kwikpic.in/g/abc', 'https://kwikpic.in.evil.com/x', 'https://evil.app.link/x', 'javascript:alert(1)'] as $bad) {
            $this->putJson('/api/v1/admin/event-photos', ['enabled' => true, 'url' => $bad])->assertStatus(422)->assertJsonPath('error.code', 'NOT_KWIKPIC');
        }

        $this->putJson('/api/v1/admin/event-photos', ['enabled' => true, 'url' => 'https://www.kwikpic.in/g/abc?code=1', 'title' => 'Adhiveshan photos'])
            ->assertOk()->assertJsonPath('data.enabled', true);
        $this->getJson('/api/v1/site')->assertJsonPath('data.photos.url', 'https://www.kwikpic.in/g/abc?code=1')
            ->assertJsonPath('data.photos.title', 'Adhiveshan photos');

        $this->putJson('/api/v1/admin/event-photos', ['enabled' => true, 'url' => 'https://kwikpic-in.app.link/Wy1zSgRXh9b?groupCode=BQWA0B'])->assertOk();
        // Share links open the Kwikpic app or a store on phones; we keep the website group page instead.
        $this->getJson('/api/v1/site')->assertJsonPath('data.photos.url', 'https://www.kwikpic.in/auth/login?uCode=BQWA0B&groupCode=BQWA0B');

        $this->putJson('/api/v1/admin/event-photos', ['enabled' => false, 'url' => 'https://www.kwikpic.in/g/abc?code=1'])->assertOk();
        $this->getJson('/api/v1/site')->assertJsonPath('data.photos', null);
    }
}
