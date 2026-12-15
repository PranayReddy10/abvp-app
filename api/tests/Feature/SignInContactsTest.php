<?php

namespace Tests\Feature;

use App\Models\OrgUnit;
use App\Models\Post;
use App\Models\RoleAssignment;
use App\Models\Setting;
use App\Models\User;
use Database\Seeders\DatabaseSeeder;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Laravel\Sanctum\Sanctum;
use Tests\TestCase;

class SignInContactsTest extends TestCase
{
    use RefreshDatabase;

    protected function setUp(): void
    {
        parent::setUp();
        $this->seed(DatabaseSeeder::class);
        config(['mail.default' => 'array']);
    }

    private function sent(): array
    {
        return app('mailer')->getSymfonyTransport()->messages()->all();
    }

    private function admin(): User
    {
        $a = User::create(['mobile' => '+919876500999', 'name' => 'Admin']);
        $a->forceFill(['password' => 'Admin@2026'])->save();
        RoleAssignment::create(['user_id' => $a->id, 'role' => 'super_admin', 'org_unit_id' => OrgUnit::where('type', 'national')->value('id')]);

        return $a;
    }

    public function test_sign_in_with_a_code_sent_to_the_email(): void
    {
        $u = User::create(['mobile' => '+919876511111', 'name' => 'Asha', 'email' => 'asha@example.com']);
        $this->getJson('/api/v1/auth/options')->assertJsonPath('data.email_code', true)->assertJsonPath('data.forgot', true);

        $this->postJson('/api/v1/auth/send-otp', ['mobile' => 'Asha@Example.com'])->assertOk()
            ->assertJsonPath('data.via', 'email')->assertJsonPath('data.email', 'as••@example.com');
        $this->assertCount(1, $this->sent());

        $r = $this->postJson('/api/v1/auth/verify-otp', ['mobile' => 'asha@example.com', 'code' => '123456'])->assertOk();
        $this->assertNotEmpty($r->json('data.token'));
        $this->assertSame($u->id, $r->json('data.user.id'));
        $this->assertNotNull($u->fresh()->email_verified_at);

        // An unknown email or mobile: "no account", so sign-up opens with it filled in. Nothing is sent or made.
        $count = User::count();
        $this->postJson('/api/v1/auth/send-otp', ['mobile' => 'nobody@example.com'])->assertStatus(404)->assertJsonPath('error.code', 'ACCOUNT_NOT_FOUND');
        $this->postJson('/api/v1/auth/password', ['login' => 'nobody@example.com', 'password' => 'whatever1'])->assertStatus(404)->assertJsonPath('error.code', 'ACCOUNT_NOT_FOUND');
        $this->postJson('/api/v1/auth/password', ['login' => '9876500077', 'password' => 'whatever1'])->assertStatus(404)->assertJsonPath('error.code', 'ACCOUNT_NOT_FOUND');
        $this->assertCount(1, $this->sent());
        $this->postJson('/api/v1/auth/verify-otp', ['mobile' => 'nobody@example.com', 'code' => '123456'])->assertStatus(422);
        $this->assertSame($count, User::count());

        // Password sign-in also takes the email.
        $u->forceFill(['password' => 'Asha@2026'])->save();
        $this->postJson('/api/v1/auth/password', ['login' => 'asha@example.com', 'password' => 'Asha@2026'])->assertOk();
    }

    public function test_forgot_password_can_be_switched_off(): void
    {
        User::create(['mobile' => '+919876522222', 'name' => 'Ravi']);
        Sanctum::actingAs($this->admin());
        $this->getJson('/api/v1/admin/settings/sign-in')->assertJsonPath('data.forgot_enabled', true)
            ->assertJsonPath('data.verify_contacts', false)->assertJsonPath('data.welcome_email', true);
        $this->putJson('/api/v1/admin/settings/sign-in', ['forgot_enabled' => false, 'welcome_email' => false])->assertOk();
        $this->assertSame('0', Setting::value('email.welcome'));

        $this->getJson('/api/v1/auth/options')->assertJsonPath('data.forgot', false);
        $this->postJson('/api/v1/auth/forgot-password', ['login' => '9876522222'])->assertStatus(403)->assertJsonPath('error.code', 'RESET_OFF');
    }

    public function test_verifying_mobile_and_email_in_the_profile(): void
    {
        $u = User::create(['mobile' => '+919876533333', 'name' => 'Kavya', 'email' => 'kavya@example.com']);
        Sanctum::actingAs($u);
        $this->getJson('/api/v1/auth/me')->assertJsonPath('data.verify_contacts', false)->assertJsonPath('data.email_verified', false);
        $this->postJson('/api/v1/me/verify/send', ['type' => 'email'])->assertStatus(403);

        Setting::putMany(['auth.verify_contacts' => '1']);
        $this->postJson('/api/v1/me/verify/send', ['type' => 'email'])->assertOk()->assertJsonPath('data.to', 'ka•••@example.com');
        $this->assertCount(1, $this->sent());
        $this->postJson('/api/v1/me/verify/confirm', ['type' => 'email', 'code' => '000000'])->assertStatus(422);
        $this->postJson('/api/v1/me/verify/confirm', ['type' => 'email', 'code' => '123456'])->assertOk();
        $this->getJson('/api/v1/auth/me')->assertJsonPath('data.email_verified', true)->assertJsonPath('data.mobile_verified', false);
        $this->postJson('/api/v1/me/verify/send', ['type' => 'email'])->assertStatus(409);

        $this->postJson('/api/v1/me/verify/send', ['type' => 'mobile'])->assertOk();
        $this->postJson('/api/v1/me/verify/confirm', ['type' => 'mobile', 'code' => '123456'])->assertOk();
        $this->assertNotNull($u->fresh()->mobile_verified_at);

        // A new email must be verified again; one Google already proved is verified at once.
        $u->fresh()->update(['email' => 'kavya.new@example.com']);
        $this->assertNull($u->fresh()->email_verified_at);
        $u->fresh()->forceFill(['google_email' => 'kavya.g@gmail.com', 'email' => 'kavya.g@gmail.com'])->save();
        $this->assertNotNull($u->fresh()->email_verified_at);
    }

    public function test_admins_see_what_a_repost_is_of(): void
    {
        $a = User::create(['mobile' => '+919876544444', 'name' => 'Original Author']);
        $b = User::create(['mobile' => '+919876555555', 'name' => 'Reposter']);
        $orig = Post::create(['user_id' => $a->id, 'body' => 'Original words', 'audience' => 'everyone']);
        Post::create(['user_id' => $b->id, 'repost_of_id' => $orig->id, 'audience' => 'everyone']);
        Sanctum::actingAs($this->admin());
        $rows = collect($this->getJson('/api/v1/admin/moderation?status=all')->assertOk()->json('data'));
        $repost = $rows->firstWhere('author.user_id', $b->id);
        $this->assertSame($orig->id, $repost['repost_of']['id']);
        $this->assertSame('Original words', $repost['repost_of']['body']);
        $this->assertSame('Original Author', $repost['repost_of']['author']['name']);
        $this->assertNull($rows->firstWhere('id', $orig->id)['repost_of']);
    }

    public function test_admins_see_comments_likes_and_views(): void
    {
        $a = User::create(['mobile' => '+919876566661', 'name' => 'Author']);
        $c = User::create(['mobile' => '+919876566662', 'name' => 'Commenter']);
        $post = Post::create(['user_id' => $a->id, 'body' => 'Hello', 'audience' => 'everyone']);
        $comment = \App\Models\PostComment::create(['post_id' => $post->id, 'user_id' => $c->id, 'body' => 'Nice work']);
        $post->forceFill(['comments_count' => 1, 'likes_count' => 1, 'views_count' => 7])->save();
        \Illuminate\Support\Facades\DB::table('post_likes')->insert(['post_id' => $post->id, 'user_id' => $c->id, 'created_at' => now()]);

        Sanctum::actingAs($c);
        $this->getJson("/api/v1/admin/moderation/posts/{$post->id}/comments")->assertStatus(403);

        Sanctum::actingAs($this->admin());
        $row = collect($this->getJson('/api/v1/admin/moderation?status=all')->json('data'))->firstWhere('id', $post->id);
        $this->assertSame(7, $row['views']);
        $this->getJson("/api/v1/admin/moderation/posts/{$post->id}/comments")->assertOk()
            ->assertJsonPath('data.0.body', 'Nice work')->assertJsonPath('data.0.author.name', 'Commenter');
        $this->getJson("/api/v1/admin/moderation/posts/{$post->id}/likes")->assertOk()->assertJsonPath('data.0.name', 'Commenter');
        $this->deleteJson("/api/v1/admin/moderation/comments/{$comment->id}", ['reason' => 'Off topic'])->assertOk();
        $this->assertSame(0, $post->fresh()->comments_count);
        $this->assertDatabaseMissing('post_comments', ['id' => $comment->id]);
    }

    public function test_undo_a_repost(): void
    {
        $a = User::create(['mobile' => '+919876577771', 'name' => 'Author']);
        $b = User::create(['mobile' => '+919876577772', 'name' => 'Reposter']);
        $orig = Post::create(['user_id' => $a->id, 'body' => 'Original', 'audience' => 'everyone']);
        $rp = Post::create(['user_id' => $b->id, 'repost_of_id' => $orig->id, 'audience' => 'everyone']);
        $orig->forceFill(['reposts_count' => 1])->save();
        Sanctum::actingAs($b);
        // From the original, or from the repost card itself.
        $this->deleteJson("/api/v1/posts/{$rp->id}/repost")->assertOk()->assertJsonPath('data.post_id', $orig->id)->assertJsonPath('data.reposts', 0);
        $this->assertDatabaseMissing('posts', ['id' => $rp->id]);
        $this->deleteJson("/api/v1/posts/{$orig->id}/repost")->assertStatus(404);
        $this->assertNotNull($orig->fresh());
    }

    public function test_instagram_and_facebook_on_the_profile(): void
    {
        $u = User::create(['mobile' => '+919876577773', 'name' => 'Social']);
        $u->profile()->create(['full_name' => 'Social Member', 'org_unit_id' => OrgUnit::query()->value('id')]);
        Sanctum::actingAs($u);
        $this->patchJson('/api/v1/me/profile', ['instagram' => 'https://www.instagram.com/Abvp.Official/?hl=en', 'facebook' => 'https://www.facebook.com/profile.php?id=100012345678'])->assertOk();
        $p = $u->profile->fresh();
        $this->assertSame('abvp.official', $p->instagram);
        $this->assertSame('100012345678', $p->facebook);
        $this->getJson('/api/v1/me/profile')->assertJsonPath('data.socials.instagram.url', 'https://www.instagram.com/abvp.official/')
            ->assertJsonPath('data.socials.facebook.url', 'https://www.facebook.com/profile.php?id=100012345678');
        $this->patchJson('/api/v1/me/profile', ['instagram' => '@ravi_kumar', 'facebook' => 'fb.com/ravi.kumar'])->assertOk();
        $this->assertSame('ravi_kumar', $p->fresh()->instagram);
        $this->assertSame('ravi.kumar', $p->fresh()->facebook);
        $this->patchJson('/api/v1/me/profile', ['instagram' => 'not a valid name!'])->assertStatus(422);
        $this->patchJson('/api/v1/me/profile', ['instagram' => '', 'facebook' => null])->assertOk();
        $this->assertNull($p->fresh()->instagram);
        $this->assertNull($p->fresh()->facebook);
    }

    private function memberNamed(string $mobile, string $name, string $username): User
    {
        $u = User::create(['mobile' => $mobile, 'name' => $name]);
        $u->profile()->create(['full_name' => $name, 'org_unit_id' => OrgUnit::query()->value('id')])
            ->forceFill(['username' => $username, 'membership_status' => \App\Models\MemberProfile::STATUS_APPROVED])->save();

        return $u->fresh();
    }

    public function test_tag_people_in_a_post_and_they_approve(): void
    {
        Setting::putMany(['community.approval_required' => '0']);
        $a = $this->memberNamed('+919876577781', 'Author One', 'author.one');
        $b = $this->memberNamed('+919876577782', 'Tagged Two', 'tagged.two');
        $c = $this->memberNamed('+919876577783', 'Blocker Three', 'blocker.three');
        \Illuminate\Support\Facades\DB::table('user_blocks')->insert(['blocker_id' => $c->id, 'blocked_id' => $a->id, 'created_at' => now()]);

        Sanctum::actingAs($a);
        $this->getJson('/api/v1/people/suggest?q=tagg')->assertOk()->assertJsonPath('data.0.username', 'tagged.two');
        $this->getJson('/api/v1/people/suggest?q=blocker')->assertOk()->assertJsonCount(0, 'data');
        // A form upload sends them as one comma-separated field.
        $id = $this->postJson('/api/v1/posts', ['body' => 'Rally day', 'audience' => 'members', 'people' => '@tagged.two, blocker.three, author.one'])
            ->assertCreated()->assertJsonCount(0, 'data.people')->json('data.id');
        $this->assertDatabaseHas('post_people', ['post_id' => $id, 'user_id' => $b->id, 'status' => 'pending']);
        $this->assertDatabaseMissing('post_people', ['post_id' => $id, 'user_id' => $c->id]);
        $this->assertDatabaseMissing('post_people', ['post_id' => $id, 'user_id' => $a->id]);
        $this->assertDatabaseHas('app_notifications', ['user_id' => $b->id, 'type' => 'post_tag']);

        // Not shown anywhere until approved.
        $this->getJson('/api/v1/members/tagged.two/tagged')->assertOk()->assertJsonCount(0, 'data');

        Sanctum::actingAs($b);
        $this->getJson('/api/v1/me/tag-requests')->assertOk()->assertJsonPath('data.0.id', $id)->assertJsonPath('data.0.my_tag', 'pending');
        $this->postJson("/api/v1/posts/$id/tag")->assertOk();
        $this->getJson('/api/v1/me/tag-requests')->assertJsonCount(0, 'data');
        $this->getJson('/api/v1/members/tagged.two/tagged')->assertJsonPath('data.0.id', $id)
            ->assertJsonPath('data.0.people.0.username', 'tagged.two')->assertJsonPath('data.0.my_tag', 'approved');

        // Remove the tag later.
        $this->deleteJson("/api/v1/posts/$id/tag")->assertOk();
        $this->getJson('/api/v1/members/tagged.two/tagged')->assertJsonCount(0, 'data');
        $this->deleteJson("/api/v1/posts/$id/tag")->assertStatus(404);
    }

    public function test_tags_on_a_post_waiting_for_approval_notify_when_it_goes_live(): void
    {
        Setting::putMany(['community.approval_required' => '1']);
        $a = $this->memberNamed('+919876577791', 'Waiting Author', 'waiting.author');
        $b = $this->memberNamed('+919876577792', 'Waiting Tag', 'waiting.tag');
        Sanctum::actingAs($a);
        $id = $this->postJson('/api/v1/posts', ['body' => 'Needs approval', 'audience' => 'members', 'people' => ['waiting.tag']])->assertCreated()->json('data.id');
        $this->assertDatabaseMissing('app_notifications', ['user_id' => $b->id, 'type' => 'post_tag']);
        Sanctum::actingAs($this->admin());
        $this->postJson("/api/v1/admin/moderation/posts/$id", ['action' => 'approve'])->assertOk();
        $this->assertDatabaseHas('app_notifications', ['user_id' => $b->id, 'type' => 'post_tag']);
    }

    public function test_admin_boosts_a_post_to_the_top_of_for_you(): void
    {
        $a = $this->memberNamed('+919876577801', 'Boost Author', 'boost.author');
        $v = $this->memberNamed('+919876577802', 'Boost Viewer', 'boost.viewer');
        $old = Post::create(['user_id' => $a->id, 'body' => 'Older post to boost', 'audience' => 'members']);
        Post::create(['user_id' => $a->id, 'body' => 'Newer post', 'audience' => 'members']);
        $admin = $this->admin();

        Sanctum::actingAs($v);
        $this->assertNotSame($old->id, $this->getJson('/api/v1/feed')->json('data.0.id'));
        // Members cannot boost.
        $this->postJson("/api/v1/admin/moderation/posts/{$old->id}/boost", ['days' => 3])->assertForbidden();

        Sanctum::actingAs($admin);
        $this->postJson("/api/v1/admin/moderation/posts/{$old->id}/boost", ['days' => 3])->assertOk();
        $this->getJson('/api/v1/admin/moderation?status=boosted')->assertOk()->assertJsonPath('data.0.id', $old->id)->assertJsonPath('data.0.boost.active', true);

        Sanctum::actingAs($v);
        $feed = $this->getJson('/api/v1/feed')->assertOk();
        $feed->assertJsonPath('data.0.id', $old->id)->assertJsonPath('data.0.boosted', true);
        $this->assertSame(1, collect($feed->json('data'))->where('id', $old->id)->count(), 'shown once, not twice');
        // Only on the first page of For you.
        $this->assertNotSame($old->id, $this->getJson('/api/v1/feed?tab=following')->json('data.0.id'));
        $this->assertSame(1, $old->fresh()->boost_views);

        Sanctum::actingAs($admin);
        $this->deleteJson("/api/v1/admin/moderation/posts/{$old->id}/boost")->assertOk();
        Sanctum::actingAs($v);
        $this->getJson('/api/v1/feed')->assertJsonPath('data.0.boosted', false);
    }
}
