<?php

namespace Tests\Feature;

use App\Models\AppNotification;
use App\Models\MemberProfile;
use App\Models\OrgUnit;
use App\Http\Controllers\Api\V1\FeedController;
use App\Models\Post;
use App\Models\RoleAssignment;
use App\Models\User;
use App\Models\Vibhag;
use Database\Seeders\DatabaseSeeder;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Facades\Storage;
use Laravel\Sanctum\Sanctum;
use Tests\TestCase;

class FeedTest extends TestCase
{
    use RefreshDatabase;

    private int $seq = 0;

    protected function setUp(): void
    {
        parent::setUp();
        $this->seed(DatabaseSeeder::class);
        Storage::fake('local');
    }

    private function member(string $name, string $unit = 'Osmania University', array $vibhags = ['SFD'], bool $approved = true): User
    {
        $this->seq++;
        $user = User::create(['mobile' => '+9198000'.str_pad((string) $this->seq, 5, '0', STR_PAD_LEFT)]);
        $p = new MemberProfile(['full_name' => $name, 'org_unit_id' => OrgUnit::where('name', $unit)->value('id')]);
        $p->user_id = $user->id;
        $p->member_id = 'M'.$this->seq;
        $p->membership_status = $approved ? 'approved' : 'submitted';
        $p->save();
        $user->vibhags()->sync(Vibhag::whereIn('code', $vibhags)->pluck('id'));

        return $user;
    }

    private function createPost(User $u, array $data, array $files = []): \Illuminate\Testing\TestResponse
    {
        Sanctum::actingAs($u);

        return $this->post('/api/v1/posts', $data + ['audience' => 'members'] + $files, ['Accept' => 'application/json']);
    }

    public function test_members_post_with_photos_and_hashtags_and_others_see_it(): void
    {
        $a = $this->member('Anusha');
        $b = $this->member('Ravi', 'Kakatiya University');

        $this->createPost($a, ['body' => 'Lake clean-up done! 86 students joined. #SwachhParisar #SFD'], ['photos' => [UploadedFile::fake()->image('a.jpg', 800, 600), UploadedFile::fake()->image('b.jpg', 800, 600)]])
            ->assertCreated()->assertJsonCount(2, 'data.photo_urls')->assertJsonPath('data.author.name', 'Anusha');

        Sanctum::actingAs($b);
        $this->getJson('/api/v1/feed')->assertJsonCount(1, 'data')->assertJsonPath('data.0.body', 'Lake clean-up done! 86 students joined. #SwachhParisar #SFD');
        $this->getJson('/api/v1/feed?tag=swachhparisar')->assertJsonCount(1, 'data');
        $this->getJson('/api/v1/feed?tag=other')->assertJsonCount(0, 'data');
        $this->getJson('/api/v1/feed/trending')->assertJsonPath('data.0.posts', 1);
    }

    public function test_members_save_posts_privately_and_see_them_newest_saved_first(): void
    {
        $a = $this->member('Anusha');
        $b = $this->member('Ravi', 'Kakatiya University');
        $one = $this->createPost($a, ['body' => 'First post'])->json('data.id');
        $two = $this->createPost($a, ['body' => 'Second post'])->json('data.id');

        Sanctum::actingAs($b);
        $this->postJson("/api/v1/posts/{$one}/save")->assertOk()->assertJsonPath('data.saved', true);
        $this->travel(1)->minutes();
        $this->postJson("/api/v1/posts/{$two}/save")->assertJsonPath('data.saved', true);
        $this->getJson("/api/v1/me/saved")->assertJsonCount(2, "data")
            ->assertJsonPath('data.0.id', $two)->assertJsonPath('data.0.saved', true);
        $this->getJson("/api/v1/posts/{$one}")->assertJsonPath('data.saved', true);

        // Tapping again unsaves.
        $this->postJson("/api/v1/posts/{$two}/save")->assertJsonPath('data.saved', false);
        $this->getJson('/api/v1/me/saved')->assertJsonCount(1, 'data')->assertJsonPath('data.0.id', $one);

        // Saves are private: the author doesn't see Ravi's save, and has none of their own.
        Sanctum::actingAs($a);
        $this->getJson('/api/v1/me/saved')->assertJsonCount(0, 'data');
        $this->getJson("/api/v1/posts/{$one}")->assertJsonPath('data.saved', false);

        // A deleted post drops out of the list.
        $this->deleteJson("/api/v1/posts/{$one}")->assertOk();
        Sanctum::actingAs($b);
        $this->getJson('/api/v1/me/saved')->assertJsonCount(0, 'data');
    }

    public function test_posts_carry_a_video_or_a_link_and_a_share_link_and_files_go_with_the_post(): void
    {
        $a = $this->member('Anusha');
        $r = $this->createPost($a, ['body' => 'Rally highlights'], ['video' => UploadedFile::fake()->create('rally.mp4', 2048, 'video/mp4')])->assertCreated();
        $r->assertJsonPath('data.videos.0.kind', 'file')->assertJsonPath('data.share_url', 'https://abvpconnect.org/community/post/'.$r->json('data.id'));
        $post = \App\Models\Post::find($r->json('data.id'));
        $path = $post->videos[0]['path'];
        Storage::disk('local')->assertExists($path);

        // Only a video, no text: fine. A YouTube link shows as YouTube with a thumbnail.
        $this->createPost($a, ['video_url' => 'https://youtu.be/dQw4w9WgXcQ'])->assertCreated()
            ->assertJsonPath('data.videos.0.kind', 'youtube')->assertJsonPath('data.videos.0.youtube_id', 'dQw4w9WgXcQ');
        $this->createPost($a, ['video_url' => 'https://youtu.be/dQw4w9WgXcQ'], ['video' => UploadedFile::fake()->create('x.mp4', 10, 'video/mp4')])->assertStatus(422);
        // Up to 65 MB is fine; more is refused.
        $this->createPost($a, ['body' => '60 MB clip'], ['video' => UploadedFile::fake()->create('ok.mp4', 61440, 'video/mp4')])->assertCreated();
        $this->createPost($a, ['body' => 'too big'], ['video' => UploadedFile::fake()->create('big.mp4', 66600, 'video/mp4')])->assertStatus(422);

        // Admins see the video and the share link in Community (admin panel), and can post one too.
        $admin = $this->member('Admin');
        RoleAssignment::create(['user_id' => $admin->id, 'role' => 'super_admin', 'org_unit_id' => OrgUnit::where('name', 'Bharat')->value('id')]);
        $this->createPost($admin, ['body' => 'Watch the rally'], ['video' => UploadedFile::fake()->create('r.mp4', 100, 'video/mp4')])->assertCreated();
        Sanctum::actingAs($admin);
        $list = collect($this->getJson('/api/v1/admin/moderation?status=all')->assertOk()->json('data'))->keyBy('id');
        $this->assertSame('file', $list[$post->id]['videos'][0]['kind']);
        $this->assertSame('https://abvpconnect.org/community/post/'.$post->id, $list[$post->id]['share_url']);

        Sanctum::actingAs($a);
        $this->deleteJson('/api/v1/posts/'.$post->id)->assertOk();
        Storage::disk('local')->assertMissing($path);
    }

    public function test_reels_list_only_uploaded_videos_and_say_if_you_follow_the_author(): void
    {
        $a = $this->member('Anusha');
        $b = $this->member('Ravi', 'Kakatiya University');
        $clip = $this->createPost($a, ['body' => 'Rally'], ['video' => UploadedFile::fake()->create('rally.mp4', 200, 'video/mp4')])->assertCreated()->json('data.id');
        $this->createPost($a, ['video_url' => 'https://youtu.be/dQw4w9WgXcQ'])->assertCreated();
        $this->createPost($a, ['body' => 'Just text'])->assertCreated();

        Sanctum::actingAs($b);
        $reels = $this->getJson('/api/v1/feed?videos=1')->assertOk()->json('data');
        $this->assertSame([$clip], array_column($reels, 'id'));
        $this->assertFalse($reels[0]['following_author']);
        $this->assertCount(3, $this->getJson('/api/v1/feed')->json('data'));

        $this->postJson('/api/v1/members/'.$a->profile->member_id.'/follow')->assertOk();
        $this->assertTrue($this->getJson('/api/v1/feed?videos=1')->json('data.0.following_author'));
    }

    public function test_audience_limits_who_sees_a_post(): void
    {
        $hyd = $this->member('Anusha');
        $hydThink = $this->member('Harsha', 'Secunderabad', ['THINK-INDIA']);
        $wgl = $this->member('Ravi', 'Kakatiya University');

        $this->createPost($hyd, ['body' => 'Hyderabad baithak at 6', 'audience' => 'area'])->assertCreated()->assertJsonPath('data.audience_label', 'Only my district');
        $this->createPost($hyd, ['body' => 'SFD only', 'audience' => 'vibhag', 'vibhag_id' => Vibhag::where('code', 'SFD')->value('id')])->assertCreated();
        $this->createPost($hyd, ['body' => 'Think India', 'audience' => 'vibhag', 'vibhag_id' => Vibhag::where('code', 'THINK-INDIA')->value('id')])->assertStatus(403);

        Sanctum::actingAs($hydThink);
        $this->assertSame(['Hyderabad baithak at 6'], collect($this->getJson('/api/v1/feed')->json('data'))->pluck('body')->all());
        Sanctum::actingAs($wgl);
        $this->assertSame(['SFD only'], collect($this->getJson('/api/v1/feed')->json('data'))->pluck('body')->all());
    }

    public function test_everyone_signed_in_uses_the_community(): void
    {
        $applicant = $this->member('Applicant', approved: false);
        Sanctum::actingAs($applicant);
        $this->getJson('/api/v1/feed')->assertOk();
        $this->createPost($applicant, ['body' => 'hi from a delegate'])->assertStatus(201);

        // A brand-new account with no name cannot post until it adds one.
        $nameless = \App\Models\User::create(['mobile' => '+919811100099']);
        Sanctum::actingAs($nameless);
        $this->getJson('/api/v1/feed')->assertOk();
        $this->createPost($nameless, ['body' => 'hi'])->assertStatus(422)->assertJsonPath('error.code', 'NAME_REQUIRED');
    }

    public function test_uploaded_videos_get_a_cover_picture_and_old_ones_can_be_filled_in(): void
    {
        if (! \App\Support\VideoCover::available()) {
            $this->markTestSkipped('ffmpeg is not installed');
        }
        $mp4 = sys_get_temp_dir().'/cover-test-'.uniqid().'.mp4';
        exec('ffmpeg -y -loglevel error -f lavfi -i color=c=orange:s=320x240:d=2 -pix_fmt yuv420p '.escapeshellarg($mp4));
        $this->assertFileExists($mp4);

        $a = $this->member('Anusha');
        $r = $this->createPost($a, ['body' => 'Rally'], ['video' => new UploadedFile($mp4, 'rally.mp4', 'video/mp4', null, true)])->assertCreated();
        $post = Post::find($r->json('data.id'));
        $this->assertNotEmpty($post->videos[0]['cover'] ?? null);
        Storage::disk('local')->assertExists($post->videos[0]['cover']);
        $this->assertNotNull($r->json('data.videos.0.thumb_url'));
        $this->get($r->json('data.videos.0.thumb_url'))->assertOk();

        // An older video without a cover: the command makes one.
        $old = Post::create(['user_id' => $a->id, 'audience' => 'members', 'videos' => [['path' => 'posts/videos/old.mp4']]]);
        Storage::disk('local')->put('posts/videos/old.mp4', file_get_contents($mp4));
        $this->artisan('abvp:video-covers')->assertSuccessful();
        $this->assertNotEmpty($old->fresh()->videos[0]['cover'] ?? null);
        @unlink($mp4);
    }

    public function test_my_prant_tab_shows_posts_from_my_state_only(): void
    {
        $bharat = OrgUnit::where('name', 'Bharat')->first();
        $karnataka = OrgUnit::create(['name' => 'Karnataka', 'type' => 'state', 'code' => 'KA', 'parent_id' => $bharat->id]);
        OrgUnit::create(['name' => 'Bengaluru', 'type' => 'district', 'code' => 'BLR', 'parent_id' => $karnataka->id]);
        $ts = $this->member('Anusha');
        $ka = $this->member('Kiran', 'Bengaluru');
        $this->createPost($ts, ['body' => 'Telangana post']);
        $this->createPost($ka, ['body' => 'Karnataka post']);

        Sanctum::actingAs($ts);
        $this->getJson('/api/v1/feed?tab=prant')->assertOk()
            ->assertJsonCount(1, 'data')->assertJsonPath('data.0.body', 'Telangana post');
        $this->assertCount(2, $this->getJson('/api/v1/feed')->json('data'));

        // My vibhag: only members under my vibhag (none set yet → empty).
        $this->getJson('/api/v1/feed?tab=vibhag')->assertOk()->assertJsonCount(0, 'data');
        $telangana = OrgUnit::where('name', 'Telangana')->first();
        $vibhag = OrgUnit::create(['name' => 'LB Nagar', 'type' => 'vibhag', 'code' => 'LBN', 'parent_id' => $telangana->id]);
        $ts->profile->update(['org_unit_id' => $vibhag->id]);
        $ts->unsetRelation('profile');
        $this->getJson('/api/v1/feed?tab=vibhag')->assertJsonCount(1, 'data')->assertJsonPath('data.0.body', 'Telangana post');
        $this->getJson('/api/v1/feed?tab=prant')->assertJsonCount(1, 'data');
    }

    public function test_like_comment_repost_and_follow(): void
    {
        $a = $this->member('Anusha');
        $b = $this->member('Ravi');
        $id = $this->createPost($a, ['body' => 'Tree plantation on Saturday'])->json('data.id');

        Sanctum::actingAs($b);
        $this->postJson("/api/v1/posts/$id/like")->assertJsonPath('data.liked', true)->assertJsonPath('data.likes_count', 1);
        $this->postJson("/api/v1/posts/$id/like")->assertJsonPath('data.liked', false)->assertJsonPath('data.likes_count', 0);
        $this->postJson("/api/v1/posts/$id/like");
        $this->postJson("/api/v1/posts/$id/comments", ['body' => 'Count me in'])->assertCreated();
        $this->post('/api/v1/posts', ['repost_of_id' => $id, 'audience' => 'members'], ['Accept' => 'application/json'])->assertCreated()->assertJsonPath('data.repost_of.id', $id);
        $this->post('/api/v1/posts', ['repost_of_id' => $id, 'audience' => 'members'], ['Accept' => 'application/json'])->assertStatus(409);
        $this->postJson('/api/v1/members/M1/follow')->assertJsonPath('data.following', true)->assertJsonPath('data.followers', 1);

        $this->getJson("/api/v1/posts/$id")->assertJsonPath('data.likes', 1)->assertJsonPath('data.comments', 1)->assertJsonPath('data.reposts', 1)
            ->assertJsonPath('data.liked', true)->assertJsonPath('data.reposted', true)->assertJsonPath('data.replies.0.body', 'Count me in');
        $this->getJson('/api/v1/members/M1')->assertJsonPath('data.social.followers', 1)->assertJsonPath('data.social.is_following', true);
        $this->getJson('/api/v1/feed?tab=following')->assertJsonCount(1, 'data');

        $types = AppNotification::where('user_id', $a->id)->pluck('type')->sort()->values()->all();
        $this->assertSame(['new_follower', 'post_comment', 'post_repost'], $types);

        Sanctum::actingAs($a);
        // Each one shows who did it.
        $actor = $this->getJson('/api/v1/notifications')->assertOk()->json('data.0.actor');
        $this->assertNotEmpty($actor['name']);
        $this->deleteJson("/api/v1/posts/$id")->assertOk();
    }

    public function test_blocking_hides_posts_and_comments_both_ways_and_ends_follows(): void
    {
        $a = $this->member('Anusha');
        $b = $this->member('Ravi');
        $c = $this->member('Kiran');
        $postA = $this->createPost($a, ['body' => 'Rally on Monday'])->json('data.id');
        $postB = $this->createPost($b, ['body' => 'Something rude'])->json('data.id');
        Sanctum::actingAs($b);
        $this->postJson("/api/v1/posts/$postA/comments", ['body' => 'Rude comment'])->assertCreated();
        $this->postJson('/api/v1/members/M1/follow')->assertJsonPath('data.following', true);
        Sanctum::actingAs($c);
        $this->postJson("/api/v1/posts/$postA/comments", ['body' => 'Nice'])->assertCreated();

        Sanctum::actingAs($c);
        $quote = $this->post('/api/v1/posts', ['repost_of_id' => $postB, 'body' => 'Look at this', 'audience' => 'members'], ['Accept' => 'application/json'])->json('data.id');

        // Anusha blocks Ravi.
        Sanctum::actingAs($a);
        $this->postJson('/api/v1/members/M2/block')->assertJsonPath('data.blocked', true);
        $this->postJson('/api/v1/members/M2/block')->assertOk(); // twice is fine
        $this->assertDatabaseMissing('follows', ['follower_id' => $b->id, 'followee_id' => $a->id]);
        $ids = collect($this->getJson('/api/v1/feed')->json('data'))->pluck('id');
        $this->assertTrue($ids->contains($postA));
        $this->assertFalse($ids->contains($postB));
        $this->assertFalse($ids->contains($quote)); // reposts of his posts go too
        $this->getJson("/api/v1/posts/$postB")->assertNotFound();
        $this->getJson("/api/v1/posts/$postA")->assertJsonCount(1, 'data.replies')->assertJsonPath('data.replies.0.body', 'Nice');
        $this->getJson('/api/v1/members/M2')->assertJsonPath('data.social.is_blocked', true);
        $this->getJson('/api/v1/me/blocked')->assertJsonCount(1, 'data')->assertJsonPath('data.0.member_id', 'M2');
        $this->postJson('/api/v1/members/M2/follow')->assertStatus(403);
        $this->postJson('/api/v1/members/M1/block')->assertStatus(422);

        // And Ravi no longer sees Anusha's posts or can follow her.
        Sanctum::actingAs($b);
        $this->assertFalse(collect($this->getJson('/api/v1/feed')->json('data'))->pluck('id')->contains($postA));
        $this->postJson("/api/v1/posts/$postA/comments", ['body' => 'Again'])->assertNotFound();
        $this->postJson('/api/v1/members/M1/follow')->assertStatus(403);

        // Unblocking brings everything back.
        Sanctum::actingAs($a);
        $this->deleteJson('/api/v1/members/M2/block')->assertJsonPath('data.blocked', false);
        $this->getJson("/api/v1/posts/$postB")->assertOk();
        $this->getJson('/api/v1/me/blocked')->assertJsonCount(0, 'data');
    }

    public function test_reports_auto_hide_and_admins_in_scope_moderate(): void
    {
        $author = $this->member('Troll');
        $id = $this->createPost($author, ['body' => 'Something abusive'])->json('data.id');

        foreach (range(1, 5) as $i) {
            Sanctum::actingAs($this->member("Reporter $i"));
            $this->postJson("/api/v1/posts/$id/report", ['reason' => 'abuse'])->assertOk();
            if ($i === 1) {
                // Reporting twice counts once.
                $this->postJson("/api/v1/posts/$id/report", ['reason' => 'abuse'])->assertJsonPath('data.already', true);
            }
        }
        $this->assertSame(5, Post::find($id)->reports_count);
        $this->assertNotNull(Post::find($id)->hidden_at);
        $this->getJson('/api/v1/feed')->assertJsonCount(0, 'data');

        Sanctum::actingAs($author);
        $this->getJson('/api/v1/feed')->assertJsonPath('data.0.hidden', true); // the author still sees their own

        $wgl = $this->member('Warangal admin', 'Kakatiya University');
        RoleAssignment::create(['user_id' => $wgl->id, 'role' => 'district_admin', 'org_unit_id' => OrgUnit::where('name', 'Warangal')->value('id')]);
        Sanctum::actingAs($wgl);
        $this->getJson('/api/v1/admin/moderation?status=hidden')->assertJsonCount(0, 'data');
        $this->postJson("/api/v1/admin/moderation/posts/$id", ['action' => 'restore'])->assertStatus(403);

        $hyd = $this->member('Hyderabad admin');
        RoleAssignment::create(['user_id' => $hyd->id, 'role' => 'district_admin', 'org_unit_id' => OrgUnit::where('name', 'Hyderabad')->value('id')]);
        Sanctum::actingAs($hyd);
        $this->getJson('/api/v1/admin/moderation?status=reported')->assertJsonPath('data.0.reports_count', 5)->assertJsonPath('data.0.reasons.0.count', 5);
        $this->postJson("/api/v1/admin/moderation/posts/$id", ['action' => 'hide', 'reason' => 'Abusive language'])->assertJsonPath('data.hidden', true);
        $this->assertSame(1, AppNotification::where('user_id', $author->id)->where('type', 'post_hidden')->count());
    }

    public function test_admins_see_who_reported_and_new_reports_come_back(): void
    {
        $author = $this->member('Poster');
        $id = $this->createPost($author, ['body' => 'Hello'])->json('data.id');
        $rep = $this->member('Ravi Reporter');
        Sanctum::actingAs($rep);
        $this->postJson("/api/v1/posts/$id/report", ['reason' => 'spam', 'note' => 'Comment #7 by Troll: buy now – selling links'])->assertOk();

        $hyd = $this->member('Hyderabad admin');
        RoleAssignment::create(['user_id' => $hyd->id, 'role' => 'district_admin', 'org_unit_id' => OrgUnit::where('name', 'Hyderabad')->value('id')]);
        Sanctum::actingAs($hyd);
        $this->getJson('/api/v1/admin/moderation?status=reported')
            ->assertJsonPath('data.0.reports.0.by.name', 'Ravi Reporter')
            ->assertJsonPath('data.0.reports.0.comment.id', 7)
            ->assertJsonPath('data.0.reports.0.comment.text', 'buy now')
            ->assertJsonPath('data.0.reports.0.note', 'selling links')
            ->assertJsonPath('data.0.reports.0.new', true);
        $this->getJson('/api/v1/admin/moderation/settings')->assertJsonPath('data.reported', 1);

        // A second comment before any review: both show.
        Sanctum::actingAs($rep);
        $this->postJson("/api/v1/posts/$id/report", ['reason' => 'spam', 'note' => 'Comment #8 by Troll: more spam'])->assertOk();
        Sanctum::actingAs($hyd);
        $this->getJson('/api/v1/admin/moderation?status=reported')->assertJsonCount(2, 'data.0.reports')->assertJsonPath('data.0.reports.1.comment.id', 8);

        $this->postJson("/api/v1/admin/moderation/posts/$id", ['action' => 'dismiss'])->assertOk();
        $this->getJson('/api/v1/admin/moderation?status=reported')->assertJsonCount(0, 'data');

        // The same person reports another comment on it later: it shows up again.
        $this->travel(2)->minutes();
        Sanctum::actingAs($rep);
        $this->postJson("/api/v1/posts/$id/report", ['reason' => 'abuse', 'note' => 'Comment #9 by Troll: rude words'])->assertOk()->assertJsonMissingPath('data.already');
        $this->assertSame(1, Post::find($id)->reports_count);
        Sanctum::actingAs($hyd);
        $this->getJson('/api/v1/admin/moderation?status=reported')
            ->assertJsonCount(1, 'data')
            ->assertJsonCount(1, 'data.0.reports')
            ->assertJsonPath('data.0.reports.0.comment.id', 9)
            ->assertJsonPath('data.0.reports.0.reason', FeedController::REPORT_REASONS['abuse'])
            ->assertJsonPath('data.0.reports.0.new', true);
    }

    public function test_big_photos_get_a_small_feed_copy(): void
    {
        $u = $this->member('Photographer');
        $res = $this->createPost($u, ['body' => 'Big'], ['photos' => [UploadedFile::fake()->image('big.jpg', 3000, 2000), UploadedFile::fake()->image('small.jpg', 400, 300)]])->assertCreated();
        $post = Post::find($res->json('data.id'));
        $this->assertCount(2, $post->photo_thumbs);
        $this->assertStringContainsString('/thumbs/', $post->photo_thumbs[0]);
        [$w, $h] = getimagesizefromstring(Storage::disk('local')->get($post->photo_thumbs[0]));
        $this->assertSame([1080, 720], [$w, $h]);
        $this->assertSame($post->photos[1], $post->photo_thumbs[1]); // already small: used as it is

        $this->getJson('/api/v1/feed')->assertJsonCount(2, 'data.0.thumb_urls');

        // An older post without copies gets them the first time the feed asks.
        $post->forceFill(['photo_thumbs' => null])->saveQuietly();
        $url = $this->getJson('/api/v1/feed')->json('data.0.thumb_urls.0');
        $this->get($url)->assertOk();
        $this->assertNotEmpty(Post::find($post->id)->photo_thumbs[0]);

        // Deleting the post removes the copy too.
        $thumb = Post::find($post->id)->photo_thumbs[0];
        Post::find($post->id)->delete();
        $this->assertFalse(Storage::disk('local')->exists($thumb));
    }

    public function test_admins_in_scope_delete_a_post_for_good(): void
    {
        $author = $this->member('Troll');
        $id = $this->createPost($author, ['body' => 'Delete me'], ['photos' => [UploadedFile::fake()->image('a.jpg')]])->json('data.id');
        $photo = Post::find($id)->photos[0];
        $fan = $this->member('Fan');
        $this->createPost($fan, ['repost_of_id' => $id])->assertCreated();
        $this->postJson("/api/v1/posts/$id/like")->assertSuccessful();

        $wgl = $this->member('Warangal admin', 'Kakatiya University');
        RoleAssignment::create(['user_id' => $wgl->id, 'role' => 'district_admin', 'org_unit_id' => OrgUnit::where('name', 'Warangal')->value('id')]);
        Sanctum::actingAs($wgl);
        $this->deleteJson("/api/v1/admin/moderation/posts/$id", ['reason' => 'Spam'])->assertStatus(403);
        Sanctum::actingAs($fan);
        $this->deleteJson("/api/v1/admin/moderation/posts/$id", ['reason' => 'Spam'])->assertStatus(403);

        $hyd = $this->member('Hyderabad admin');
        RoleAssignment::create(['user_id' => $hyd->id, 'role' => 'district_admin', 'org_unit_id' => OrgUnit::where('name', 'Hyderabad')->value('id')]);
        Sanctum::actingAs($hyd);
        $this->deleteJson("/api/v1/admin/moderation/posts/$id")->assertStatus(422); // a reason is required
        $this->deleteJson("/api/v1/admin/moderation/posts/$id", ['reason' => 'Spam links'])->assertOk()->assertJsonPath('data.deleted', true);

        $this->assertNull(Post::find($id));
        $this->assertSame(0, Post::where('repost_of_id', $id)->count());
        $this->assertSame(0, \Illuminate\Support\Facades\DB::table('post_likes')->where('post_id', $id)->count());
        Storage::disk('local')->assertMissing($photo);
        $this->assertSame('Spam links', AppNotification::where('user_id', $author->id)->where('title', 'One of your posts was removed')->value('body'));
    }

    public function test_posting_is_rate_limited(): void
    {
        $a = $this->member('Anusha');
        foreach (range(1, 10) as $i) {
            $this->createPost($a, ['body' => "Post $i"])->assertCreated();
        }
        $this->createPost($a, ['body' => 'one too many'])->assertStatus(429);
    }

    public function test_event_cover_upload(): void
    {
        $admin = $this->member('Admin');
        RoleAssignment::create(['user_id' => $admin->id, 'role' => 'state_admin', 'org_unit_id' => OrgUnit::where('name', 'Telangana')->value('id')]);
        Sanctum::actingAs($admin);
        $id = $this->postJson('/api/v1/admin/events', ['title' => 'Yuva Sammelan', 'category' => 'programme', 'venue' => 'Hyderabad',
            'starts_at' => now()->addDays(3)->toIso8601String(), 'ends_at' => now()->addDays(3)->addHours(4)->toIso8601String(),
            'org_unit_id' => OrgUnit::where('name', 'Hyderabad')->value('id')])->json('data.id');
        $this->post("/api/v1/admin/events/$id/cover", ['cover' => UploadedFile::fake()->image('c.jpg', 1200, 700)], ['Accept' => 'application/json'])->assertOk();
        $this->getJson("/api/v1/admin/events/$id")->assertJsonPath('data.cover_url', fn ($u) => str_contains($u, '/media/events/'));
    }

    public function test_blue_tick_members_post_without_waiting_and_can_write_longer_posts(): void
    {
        \App\Models\Setting::putMany(['community.approval_required' => '1']);
        $plain = $this->member('Plain');
        $blue = $this->member('Blue');
        $blue->profile->forceFill(['verified_at' => now()])->save();

        $this->createPost($plain, ['body' => 'Hello'])->assertCreated()->assertJsonPath('data.pending', true);
        $this->createPost($blue, ['body' => 'Hello'])->assertCreated()->assertJsonPath('data.pending', false);
        $this->createPost($plain, ['body' => str_repeat('a', 3000)])->assertStatus(422);
        $this->createPost($blue, ['body' => str_repeat('a', 3000)])->assertCreated();
    }

    public function test_posts_wait_for_approval_when_switched_on_and_admins_post_directly(): void
    {
        $admin = $this->member('Hyderabad admin');
        RoleAssignment::create(['user_id' => $admin->id, 'role' => 'super_admin', 'org_unit_id' => OrgUnit::where('name', 'Bharat')->value('id')]);
        Sanctum::actingAs($admin);
        $this->getJson('/api/v1/admin/moderation/settings')->assertOk()->assertJsonPath('data.approval_required', false);
        $this->putJson('/api/v1/admin/moderation/settings', ['approval_required' => true])->assertOk()->assertJsonPath('data.approval_required', true);

        $author = $this->member('Ravi');
        $id = $this->createPost($author, ['body' => 'Hello everyone'])->assertCreated()->assertJsonPath('data.pending', true)->json('data.id');
        $reader = $this->member('Sita');
        Sanctum::actingAs($reader);
        $this->getJson('/api/v1/feed')->assertJsonCount(0, 'data');

        // An admin's own post goes live straight away.
        $this->createPost($admin, ['body' => 'Welcome to the conference'])->assertCreated()->assertJsonPath('data.pending', false);

        $this->travel(2)->hours(); // approved later than the admin's post was written

        Sanctum::actingAs($admin);
        $this->getJson('/api/v1/admin/moderation/settings')->assertJsonPath('data.pending', 1);
        // The Community menu badge counts it too.
        $this->getJson('/api/v1/admin/dashboard')->assertJsonPath('data.pending_posts', 1);
        $this->getJson('/api/v1/admin/moderation?status=pending')->assertJsonCount(1, 'data')->assertJsonPath('data.0.pending', true);
        $this->postJson("/api/v1/admin/moderation/posts/$id", ['action' => 'approve'])->assertJsonPath('data.hidden', false);
        $this->getJson('/api/v1/admin/dashboard')->assertJsonPath('data.pending_posts', 0);
        $this->assertSame(1, AppNotification::where('user_id', $author->id)->where('type', 'post_approved')->count());

        Sanctum::actingAs($reader);
        // Approved just now, so it is the newest post – at the top, with the approval time.
        $feed = $this->getJson('/api/v1/feed')->assertJsonCount(2, 'data')->assertJsonPath('data.0.id', $id);
        $this->assertSame(now()->toIso8601String(), $feed->json('data.0.at'));

        // Not approving: the author sees "Not approved" with the reason; admins find it under Not approved.
        Sanctum::actingAs($admin);
        $this->getJson('/api/v1/admin/moderation')->assertJsonCount(2, 'data'); // Approved tab first: both live posts
        $no = $this->createPost($author, ['body' => 'Buy my phone'])->json('data.id');
        Sanctum::actingAs($admin);
        $this->postJson("/api/v1/admin/moderation/posts/$no", ['action' => 'hide', 'reason' => 'No selling, please'])->assertOk();
        $this->getJson('/api/v1/admin/moderation?status=rejected')->assertJsonCount(1, 'data')->assertJsonPath('data.0.status', 'rejected');

        $this->getJson('/api/v1/admin/moderation?status=hidden')->assertJsonCount(0, 'data');
        $this->assertSame(1, AppNotification::where('user_id', $author->id)->where('type', 'post_hidden')->where('title', 'Your post was not approved')->count());
        Sanctum::actingAs($author);
        $mine = collect($this->getJson('/api/v1/feed')->json('data'))->firstWhere('id', $no);
        $this->assertSame('rejected', $mine['status']);
        $this->assertSame('No selling, please', $mine['status_reason']);
        Sanctum::actingAs($reader);
        $this->assertNull(collect($this->getJson('/api/v1/feed')->json('data'))->firstWhere('id', $no));

        // Approving it after all: it goes live now, at the top of the feed with the approval time.
        Sanctum::actingAs($admin);
        $this->travel(3)->hours();
        $this->postJson("/api/v1/admin/moderation/posts/$no", ['action' => 'approve'])->assertJsonPath('data.hidden', false);
        Sanctum::actingAs($reader);
        $this->getJson('/api/v1/feed')->assertJsonPath('data.0.id', $no)->assertJsonPath('data.0.at', now()->toIso8601String());

        // Switched off: posts go live again.
        Sanctum::actingAs($admin);
        $this->putJson('/api/v1/admin/moderation/settings', ['approval_required' => false])->assertOk();
        $this->createPost($author, ['body' => 'Live now'])->assertJsonPath('data.pending', false);
    }

    public function test_followers_and_following_lists_without_phone_numbers(): void
    {
        $me = $this->member('Anusha');
        $ravi = $this->member('Ravi');
        $sita = $this->member('Sita');
        Sanctum::actingAs($ravi);
        $this->postJson('/api/v1/members/M1/follow')->assertOk();
        Sanctum::actingAs($sita);
        $this->postJson('/api/v1/members/M1/follow')->assertOk();
        $this->postJson('/api/v1/members/M2/follow')->assertOk();

        // Anusha opens her own followers: Sita (newest) and Ravi; she follows neither yet.
        Sanctum::actingAs($me);
        $r = $this->getJson('/api/v1/members/M1/followers')->assertOk();
        $this->assertEqualsCanonicalizing(['Ravi', 'Sita'], array_column($r->json('data'), 'name'));
        $this->assertFalse($r->json('data.0.is_following'));
        $this->assertStringNotContainsString('+9198000', $r->getContent());
        $this->getJson('/api/v1/members/M1/following')->assertOk()->assertJsonCount(0, 'data');
        $this->assertEqualsCanonicalizing(['Anusha', 'Ravi'], array_column($this->getJson('/api/v1/members/M3/following')->json('data'), 'name'));
        $this->getJson('/api/v1/members/M1/nonsense')->assertNotFound();
    }

    public function test_reel_views_count_each_person_once_and_not_the_author(): void
    {
        $author = $this->member('Anil');
        $a = $this->member('Bala');
        $b = $this->member('Chitra');
        Sanctum::actingAs($author);
        $id = $this->postJson('/api/v1/posts', ['body' => 'Rally video', 'audience' => 'members'])->assertCreated()->json('data.id');

        $this->postJson("/api/v1/posts/$id/view")->assertOk()->assertJsonPath('data.views', 0);
        Sanctum::actingAs($a);
        $this->postJson("/api/v1/posts/$id/view")->assertOk()->assertJsonPath('data.views', 1);
        $this->postJson("/api/v1/posts/$id/view")->assertOk()->assertJsonPath('data.views', 1);
        Sanctum::actingAs($b);
        $this->postJson("/api/v1/posts/$id/view")->assertOk()->assertJsonPath('data.views', 2);
        $this->getJson("/api/v1/posts/$id")->assertOk()->assertJsonPath('data.views', 2);
    }

    public function test_admin_community_list_pages_through_all_posts_with_a_total(): void
    {
        $author = $this->member('Busy Poster');
        for ($i = 1; $i <= 120; $i++) {
            Post::create(['user_id' => $author->id, 'body' => "Post $i", 'audience' => 'members']);
        }
        $admin = $this->member('National admin');
        RoleAssignment::create(['user_id' => $admin->id, 'role' => 'national_admin', 'org_unit_id' => OrgUnit::whereNull('parent_id')->value('id')]);
        Sanctum::actingAs($admin);

        $first = $this->getJson('/api/v1/admin/moderation?status=all')->assertOk()
            ->assertJsonCount(50, 'data')->assertJsonPath('meta.total', 120)->assertJsonPath('meta.has_more', true);
        $third = $this->getJson('/api/v1/admin/moderation?status=all&page=3')->assertOk()
            ->assertJsonCount(20, 'data')->assertJsonPath('meta.has_more', false);
        $this->assertSame('Post 120', $first->json('data.0.body'));
        $this->assertSame('Post 1', $third->json('data.19.body'));
    }

    public function test_authors_edit_the_text_of_their_own_posts_only(): void
    {
        $author = $this->member('Writer');
        $id = $this->createPost($author, ['body' => 'Seva camp at #Osmania'], ['photos' => [UploadedFile::fake()->image('a.jpg')]])->json('data.id');
        $photos = Post::find($id)->photos;

        $this->patchJson("/api/v1/posts/$id", ['body' => 'Seva camp at #Warangal today'])->assertOk()
            ->assertJsonPath('data.body', 'Seva camp at #Warangal today')
            ->assertJsonPath('data.photo_urls.0', fn ($u) => is_string($u));
        $post = Post::find($id);
        $this->assertNotNull($post->edited_at);
        $this->assertSame($photos, $post->photos);
        $this->assertSame(['warangal'], \Illuminate\Support\Facades\DB::table('post_tags')->where('post_id', $id)->pluck('tag')->all());
        // With photos the text can be cleared.
        $this->patchJson("/api/v1/posts/$id", ['body' => ''])->assertOk()->assertJsonPath('data.body', null);

        // A text-only post needs text.
        $textOnly = $this->createPost($author, ['body' => 'Hello'])->json('data.id');
        $this->patchJson("/api/v1/posts/$textOnly", ['body' => ''])->assertStatus(422);

        // Nobody else can edit it.
        Sanctum::actingAs($this->member('Someone else'));
        $this->patchJson("/api/v1/posts/$id", ['body' => 'Hacked'])->assertForbidden();
    }
}
