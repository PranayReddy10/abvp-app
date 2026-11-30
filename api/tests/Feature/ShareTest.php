<?php

namespace Tests\Feature;

use App\Models\MemberProfile;
use App\Models\OrgUnit;
use App\Models\Post;
use App\Models\User;
use Database\Seeders\DatabaseSeeder;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\Storage;
use Tests\TestCase;

class ShareTest extends TestCase
{
    use RefreshDatabase;

    protected function setUp(): void
    {
        parent::setUp();
        $this->seed(DatabaseSeeder::class);
        Storage::fake('local');
    }

    private function author(): User
    {
        $u = User::create(['mobile' => '+919811122233', 'status' => 'active']);
        $p = new MemberProfile(['full_name' => 'Anusha Rao', 'org_unit_id' => OrgUnit::where('name', 'Hyderabad')->value('id')]);
        $p->user_id = $u->id;
        $p->member_id = 'ABVP-T-1';
        $p->membership_status = 'approved';
        $p->save();

        return $u;
    }

    public function test_a_post_for_all_members_previews_its_text_and_photo_without_sign_in(): void
    {
        $u = $this->author();
        Storage::disk('local')->put('posts/a.jpg', 'jpeg-bytes');
        $post = Post::create(['user_id' => $u->id, 'body' => "Rally at Osmania today\nall welcome #abvp", 'audience' => 'members', 'photos' => ['posts/a.jpg']]);

        $this->getJson("/api/v1/share/posts/{$post->id}")->assertOk()
            ->assertJsonPath('data.public', true)
            ->assertJsonPath('data.url', "https://abvpconnect.org/community/post/{$post->id}")
            ->assertJsonPath('data.title', 'Anusha Rao: Rally at Osmania today all welcome #abvp')
            ->assertJsonPath('data.image', route('share.postImage', ['id' => $post->id]));
        $this->get("/api/v1/share/posts/{$post->id}/image")->assertOk();

        // A YouTube-only post uses the video thumbnail.
        $yt = Post::create(['user_id' => $u->id, 'audience' => 'members', 'videos' => [['url' => 'https://youtu.be/dQw4w9WgXcQ']]]);
        $this->getJson("/api/v1/share/posts/{$yt->id}")->assertJsonPath('data.image', 'https://img.youtube.com/vi/dQw4w9WgXcQ/hqdefault.jpg');
    }

    public function test_district_hidden_or_missing_posts_show_only_a_plain_card(): void
    {
        $u = $this->author();
        Storage::disk('local')->put('posts/b.jpg', 'x');
        $area = Post::create(['user_id' => $u->id, 'body' => 'District only plan', 'audience' => 'area', 'photos' => ['posts/b.jpg']]);
        $hidden = Post::create(['user_id' => $u->id, 'body' => 'Turned down', 'audience' => 'members']);
        $hidden->forceFill(['hidden_at' => now()])->save();

        foreach ([$area->id, $hidden->id, 999999] as $id) {
            $r = $this->getJson("/api/v1/share/posts/$id")->assertOk()->assertJsonPath('data.public', false);
            $this->assertStringNotContainsString('District only', $r->getContent());
            $this->assertStringNotContainsString('Turned down', $r->getContent());
        }
        $this->get("/api/v1/share/posts/{$area->id}/image")->assertNotFound();
    }
}
