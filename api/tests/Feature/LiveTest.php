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

    public function test_viewer_count_from_app_watchers_or_youtube(): void
    {
        Sanctum::actingAs($this->admin());
        // Nothing live: no count.
        $this->postJson('/api/v1/live/ping', ['device' => 'phone-aaaa1'])->assertOk()->assertJsonPath('data.viewers', null);

        $this->putJson('/api/v1/admin/live', ['enabled' => true, 'url' => 'https://youtu.be/abcDEF12345'])->assertOk()
            ->assertJsonPath('data.youtube_key_set', false);
        // Without a YouTube key: people watching in the app, each device once.
        $this->postJson('/api/v1/live/ping', ['device' => 'phone-aaaa1'])->assertJsonPath('data.viewers', 1)->assertJsonPath('data.source', 'app');
        $this->postJson('/api/v1/live/ping', ['device' => 'phone-bbbb2'])->assertJsonPath('data.viewers', 2);
        $this->postJson('/api/v1/live/ping', ['device' => 'phone-aaaa1'])->assertJsonPath('data.viewers', 2);
        $this->postJson('/api/v1/live/ping', ['device' => 'bad id!'])->assertStatus(422);

        // With a key: YouTube's own live count; the key is never sent back.
        \Illuminate\Support\Facades\Http::fake(['www.googleapis.com/*' => \Illuminate\Support\Facades\Http::response(
            ['items' => [['liveStreamingDetails' => ['concurrentViewers' => '1234']]]]
        )]);
        $this->putJson('/api/v1/admin/live', ['enabled' => true, 'url' => 'https://youtu.be/abcDEF12345', 'youtube_key' => 'AIzaTestKey'])
            ->assertOk()->assertJsonPath('data.youtube_key_set', true)->assertJsonMissingPath('data.youtube_key');
        $this->postJson('/api/v1/live/ping', ['device' => 'phone-aaaa1'])->assertJsonPath('data.viewers', 1234)->assertJsonPath('data.source', 'youtube');
        $this->assertNotSame('AIzaTestKey', \DB::table('settings')->where('key', 'live.youtube_key_secret')->value('value'));
    }

    public function test_video_ids_from_every_kind_of_youtube_link(): void
    {
        $this->assertSame('abcDEF12345', LiveController::videoId('https://www.youtube.com/watch?v=abcDEF12345&t=3'));
        $this->assertSame('abcDEF12345', LiveController::videoId('https://youtu.be/abcDEF12345'));
        $this->assertSame('abcDEF12345', LiveController::videoId('https://m.youtube.com/live/abcDEF12345'));
        $this->assertNull(LiveController::videoId('https://www.youtube.com/@ABVPVoice/live'));
    }
}
