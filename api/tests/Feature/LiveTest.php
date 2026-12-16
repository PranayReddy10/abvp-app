<?php

namespace Tests\Feature;

use App\Http\Controllers\Api\V1\Admin\LiveController;
use App\Models\MemberProfile;
use App\Models\OrgUnit;
use App\Models\RoleAssignment;
use App\Models\User;
use Database\Seeders\DatabaseSeeder;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Laravel\Sanctum\Sanctum;
use Tests\TestCase;

class LiveTest extends TestCase
{
    use RefreshDatabase;

    protected function setUp(): void
    {
        parent::setUp();
        $this->seed(DatabaseSeeder::class);
    }

    private function admin(): User
    {
        $u = User::create(['mobile' => '+919000000301', 'name' => 'Admin']);
        $u->profile()->create(['full_name' => 'Admin', 'membership_status' => MemberProfile::STATUS_APPROVED]);
        RoleAssignment::create(['user_id' => $u->id, 'role' => 'super_admin', 'org_unit_id' => OrgUnit::where('type', 'national')->value('id')]);

        return $u;
    }

    public function test_live_link_shows_only_while_switched_on(): void
    {
        $this->getJson('/api/v1/site')->assertOk()->assertJsonPath('data.live', null);

        Sanctum::actingAs($this->admin());
        $this->putJson('/api/v1/admin/live', ['enabled' => true, 'url' => null])->assertStatus(422)->assertJsonPath('error.code', 'LIVE_URL_REQUIRED');
        $this->putJson('/api/v1/admin/live', ['enabled' => true, 'url' => 'https://vimeo.com/123'])->assertStatus(422)->assertJsonPath('error.code', 'NOT_YOUTUBE');
        $this->putJson('/api/v1/admin/live', ['enabled' => true, 'url' => 'https://www.youtube.com/live/abcDEF12345?si=x', 'title' => 'Inauguration'])
            ->assertOk()->assertJsonPath('data.video_id', 'abcDEF12345');

        $this->getJson('/api/v1/site')->assertJsonPath('data.live.video_id', 'abcDEF12345')->assertJsonPath('data.live.title', 'Inauguration');

        // Off again: the link is kept for next time, but nothing shows.
        $this->putJson('/api/v1/admin/live', ['enabled' => false, 'url' => 'https://youtu.be/abcDEF12345'])->assertOk()->assertJsonPath('data.url', 'https://youtu.be/abcDEF12345');
        $this->getJson('/api/v1/site')->assertJsonPath('data.live', null);
    }

    public function test_video_ids_from_every_kind_of_youtube_link(): void
    {
        $this->assertSame('abcDEF12345', LiveController::videoId('https://www.youtube.com/watch?v=abcDEF12345&t=3'));
        $this->assertSame('abcDEF12345', LiveController::videoId('https://youtu.be/abcDEF12345'));
        $this->assertSame('abcDEF12345', LiveController::videoId('https://m.youtube.com/live/abcDEF12345'));
        $this->assertNull(LiveController::videoId('https://www.youtube.com/@ABVPVoice/live'));
    }
}
