<?php

namespace Tests\Feature;

use App\Models\MemberProfile;
use App\Models\OrgUnit;
use App\Models\Post;
use App\Models\User;
use Database\Seeders\DatabaseSeeder;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Storage;
use Tests\TestCase;

class PublicCommunityTest extends TestCase
{
    use RefreshDatabase;

    protected function setUp(): void
    {
        parent::setUp();
        $this->seed(DatabaseSeeder::class);
        Storage::fake('local');
    }

    private function member(string $name, string $mobile, bool $public = true): User
    {
        $u = User::create(['mobile' => $mobile, 'status' => 'active', 'email' => strtolower($name).'@example.com']);
        $p = new MemberProfile(['full_name' => $name, 'org_unit_id' => OrgUnit::where('name', 'Osmania University')->value('id'),
            'bio' => 'Karyakarta from Osmania', 'institution' => 'Osmania University', 'date_of_birth' => '2004-05-06', 'public_profile' => $public]);
        $p->user_id = $u->id;
        $p->member_id = 'ABVP-P-'.substr($mobile, -4);
        $p->membership_status = 'approved';
        $p->save();

        return $u;
    }

    public function test_anyone_sees_a_public_profile_and_its_posts_but_no_personal_details(): void
    {
        $u = $this->member('Anusha', '+919811100001');
        $fan = $this->member('Ravi', '+919811100002');
        DB::table('follows')->insert(['follower_id' => $fan->id, 'followee_id' => $u->id, 'created_at' => now()]);
        \App\Models\Responsibility::create(['user_id' => $u->id, 'title' => 'Nagar Mantri', 'starts_on' => now()->subYear()->toDateString()]);
        \App\Models\Responsibility::create(['user_id' => $u->id, 'title' => 'Old role', 'starts_on' => now()->subYears(3)->toDateString(), 'ends_on' => now()->subYear()->toDateString()]);
        $live = Post::create(['user_id' => $u->id, 'body' => 'Rally today', 'audience' => 'members']);
        Post::create(['user_id' => $u->id, 'body' => 'District plan', 'audience' => 'area']);
        Post::create(['user_id' => $u->id, 'body' => 'Waiting post', 'audience' => 'members'])->forceFill(['hidden_at' => now()])->save();

        $r = $this->getJson('/api/v1/public/members/ABVP-P-0001')->assertOk()
            ->assertJsonPath('data.full_name', 'Anusha')
            ->assertJsonPath('data.place', 'Hyderabad')
            ->assertJsonPath('data.social.posts', 1)
            ->assertJsonPath('data.social.followers', 1)
            ->assertJsonPath('data.roles', ['Nagar Mantri']);
        foreach (['+919811100001', 'anusha@example.com', '2004-05-06', 'Osmania University', 'mobile', 'email', 'is_following'] as $secret) {
            $this->assertStringNotContainsString($secret, $r->getContent());
        }

        $posts = $this->getJson('/api/v1/public/members/ABVP-P-0001/posts')->assertOk()->json('data');
        $this->assertSame(['Rally today'], array_column($posts, 'body'));
        $this->assertArrayNotHasKey('replies', $posts[0]);

        // One post by its link: content and counts, never the replies.
        $this->getJson("/api/v1/public/posts/{$live->id}")->assertOk()
            ->assertJsonPath('data.body', 'Rally today')
            ->assertJsonPath('data.author.member_id', 'ABVP-P-0001')
            ->assertJsonMissingPath('data.replies');

        // In the sitemap.
        $map = $this->getJson('/api/v1/public/sitemap')->assertOk()->json('data');
        $this->assertSame([$live->id], array_column($map['posts'], 'id'));
        // Every public profile is listed, with or without posts.
        $this->assertEqualsCanonicalizing(['ABVP-P-0001', 'ABVP-P-0002'], array_column($map['members'], 'member_id'));
        $this->assertContains('https://abvpconnect.org/', array_column($map['pages'], 'loc'));
        $this->assertNotEmpty($map['indexnow_key']);
    }

    public function test_private_profiles_and_non_public_posts_stay_hidden(): void
    {
        $u = $this->member('Sita', '+919811100003', public: false);
        $area = Post::create(['user_id' => $u->id, 'body' => 'District only', 'audience' => 'area']);
        $open = Post::create(['user_id' => $u->id, 'body' => 'For everyone', 'audience' => 'members']);

        $this->getJson('/api/v1/public/members/ABVP-P-0003')->assertNotFound()->assertJsonPath('error.code', 'NOT_PUBLIC');
        $this->getJson('/api/v1/public/members/ABVP-P-0003/posts')->assertNotFound();
        $this->getJson("/api/v1/public/posts/{$area->id}")->assertNotFound();
        // A post for all members is still public, but its private author has no link or photo.
        $this->getJson("/api/v1/public/posts/{$open->id}")->assertOk()
            ->assertJsonPath('data.author.name', 'Sita')->assertJsonPath('data.author.member_id', null);
        $this->getJson('/api/v1/share/members/ABVP-P-0003')->assertJsonPath('data.public', false);
        $this->assertSame([], $this->getJson('/api/v1/public/sitemap')->json('data.members'));

        // The member switches the public profile on from their own profile.
        \Laravel\Sanctum\Sanctum::actingAs($u);
        $this->patchJson('/api/v1/me/profile', ['public_profile' => true])->assertOk();
        $this->getJson('/api/v1/public/members/ABVP-P-0003')->assertOk();
        $this->getJson('/api/v1/share/members/ABVP-P-0003')->assertJsonPath('data.public', true)->assertJsonPath('data.title', 'Sita (@sita) · Hyderabad')->assertJsonPath('data.url', 'https://abvpconnect.org/@sita');
    }

    public function test_admins_see_what_the_sitemap_holds_and_events_have_previews(): void
    {
        $this->member('Anusha', '+919811100001');
        $admin = $this->member('Admin', '+919811100009');
        \App\Models\RoleAssignment::create(['user_id' => $admin->id, 'role' => 'super_admin', 'org_unit_id' => OrgUnit::where('name', 'Bharat')->value('id')]);
        $e = \App\Models\Event::create(['title' => 'Rashtriya Adhiveshan', 'category' => 'conference', 'venue' => 'Hyderabad', 'description' => 'The 72nd national conference.',
            'starts_at' => '2026-12-24 04:30:00', 'ends_at' => '2026-12-27 12:30:00', 'org_unit_id' => OrgUnit::where('name', 'Telangana')->value('id'), 'organiser_id' => $admin->id]);
        $e->forceFill(['status' => 'published', 'published_at' => now()])->save();

        $this->getJson("/api/v1/share/events/{$e->id}")->assertOk()->assertJsonPath('data.public', true)
            ->assertJsonPath('data.event.start', '2026-12-24T10:00:00+05:30')
            ->assertJsonPath('data.description', 'The 72nd national conference. 24 Dec 2026 – 27 Dec 2026 · Hyderabad');

        \Laravel\Sanctum\Sanctum::actingAs($admin);
        $this->getJson('/api/v1/admin/seo')->assertOk()
            ->assertJsonPath('data.counts.profiles', 2)
            ->assertJsonPath('data.counts.events', 1)
            ->assertJsonPath('data.sitemap_url', 'https://abvpconnect.org/sitemap.xml');
        $this->postJson('/api/v1/admin/seo/submit')->assertOk()->assertJsonPath('data.submitted', 8 + 1 + 2);
    }

    public function test_home_page_highlights_show_only_public_photo_posts_and_totals(): void
    {
        $u = $this->member('Anusha', '+919811100011');
        Post::create(['user_id' => $u->id, 'body' => 'Rally photos', 'audience' => 'members', 'photos' => ['posts/a.jpg']]);
        Post::create(['user_id' => $u->id, 'body' => 'Text only', 'audience' => 'members']);
        Post::create(['user_id' => $u->id, 'body' => 'District only', 'audience' => 'area', 'photos' => ['posts/b.jpg']]);
        Post::create(['user_id' => $u->id, 'body' => 'Waiting', 'audience' => 'members', 'photos' => ['posts/c.jpg']])->forceFill(['hidden_at' => now()])->save();

        $r = $this->getJson('/api/v1/public/highlights')->assertOk();
        $this->assertSame(['Rally photos'], array_column($r->json('data.posts'), 'body'));
        $this->assertSame(1, $r->json('data.stats.members'));
        $this->assertSame(2, $r->json('data.stats.posts'));
        $this->assertGreaterThan(0, $r->json('data.stats.prants'));
        $this->assertStringNotContainsString('+919811100011', $r->getContent());
    }

    public function test_highlight_photo_links_survive_the_cache(): void
    {
        // The live server caches in files, where only plain arrays survive (no objects).
        config(['cache.default' => 'file']);
        \Illuminate\Support\Facades\Cache::forget('public.highlights');
        $u = $this->member('Kiran', '+919811100012');
        Post::create(['user_id' => $u->id, 'body' => 'Two photos', 'audience' => 'members', 'photos' => ['posts/x.jpg', 'posts/y.jpg']]);

        $this->getJson('/api/v1/public/highlights')->assertOk(); // fills the cache
        $urls = $this->getJson('/api/v1/public/highlights')->assertOk()->json('data.posts.0.photo_urls');
        \Illuminate\Support\Facades\Cache::forget('public.highlights');

        $this->assertIsList($urls);
        $this->assertCount(2, $urls);
        $this->assertStringContainsString('http', $urls[0]);
    }
}
