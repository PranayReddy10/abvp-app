<?php

namespace Tests\Feature;

use App\Models\EmailCampaign;
use App\Models\MemberProfile;
use App\Models\OrgUnit;
use App\Models\RoleAssignment;
use App\Models\Setting;
use App\Models\User;
use App\Services\EmailUpdates;
use Database\Seeders\DatabaseSeeder;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Laravel\Sanctum\Sanctum;
use Tests\TestCase;

class EmailUpdatesTest extends TestCase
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

    private function member(string $mobile, ?string $email, bool $updates = false, string $status = 'approved'): User
    {
        $u = User::create(['mobile' => $mobile, 'name' => 'M '.$mobile, 'email' => $email]);
        $u->forceFill(['email_updates' => $updates, 'welcome_emailed_at' => now()])->save();
        $p = $u->profile()->create(['full_name' => 'Member '.substr($mobile, -4), 'org_unit_id' => OrgUnit::query()->value('id')]);
        $p->forceFill(['membership_status' => $status, 'approved_at' => $status === 'approved' ? now() : null])->save();

        return $u;
    }

    private function admin(): User
    {
        $u = User::create(['mobile' => '+919811100001', 'name' => 'Admin', 'email' => 'admin@example.com']);
        $u->forceFill(['email_updates' => false])->save();
        RoleAssignment::create(['user_id' => $u->id, 'role' => 'super_admin', 'org_unit_id' => OrgUnit::query()->value('id')]);

        return $u;
    }

    public function test_new_sign_ups_get_email_updates_on_until_they_switch_it_off(): void
    {
        $u = User::create(['mobile' => '+919800000009', 'name' => 'New', 'email' => 'new@example.com']);
        $this->assertTrue($u->email_updates);
        $this->assertTrue($u->fresh()->email_updates);

        Sanctum::actingAs($u);
        $this->getJson('/api/v1/auth/me')->assertJsonPath('data.email_updates', true);
        $this->putJson('/api/v1/me/email-updates', ['on' => false])->assertOk()->assertJsonPath('data.email_updates', false);
        $this->assertFalse($u->fresh()->email_updates);
    }

    public function test_a_member_switches_email_updates_on_and_off(): void
    {
        $noMail = $this->member('+919800000001', null);
        Sanctum::actingAs($noMail);
        $this->putJson('/api/v1/me/email-updates', ['on' => true])->assertStatus(422)->assertJsonPath('error.code', 'EMAIL_REQUIRED');

        $u = $this->member('+919800000002', 'a@example.com');
        Sanctum::actingAs($u);
        $this->getJson('/api/v1/auth/me')->assertJsonPath('data.email_updates', false);
        $this->putJson('/api/v1/me/email-updates', ['on' => true])->assertOk()->assertJsonPath('data.email_updates', true);
        $this->getJson('/api/v1/auth/me')->assertJsonPath('data.email_updates', true);
    }

    public function test_the_signed_unsubscribe_link_works_without_signing_in(): void
    {
        $u = $this->member('+919800000003', 'b@example.com', true);
        $url = EmailUpdates::unsubscribeUrl($u);

        $this->get($url.'x')->assertStatus(403); // a changed link does nothing
        $this->assertTrue($u->fresh()->email_updates);

        $this->get($url)->assertOk()->assertSee('unsubscribed', false)->assertSee('Subscribe again')->assertHeader('Content-Security-Policy', "default-src 'none'; style-src 'unsafe-inline'; img-src https://abvpconnect.org; form-action 'self' https://api.abvpconnect.org; base-uri 'none'; frame-ancestors 'none'");
        $this->assertFalse($u->fresh()->email_updates);

        $this->post(EmailUpdates::resubscribeUrl($u))->assertOk()->assertSee('subscribed again', false);
        $this->assertTrue($u->fresh()->email_updates);

        // One-click unsubscribe from a mail app.
        $this->post($url, ['List-Unsubscribe' => 'One-Click'])->assertOk();
        $this->assertFalse($u->fresh()->email_updates);
    }

    public function test_the_sunday_digest_sends_top_posts_and_circulars_from_the_members_prant_once_a_week(): void
    {
        $unit = OrgUnit::where('type', '!=', 'national')->where('type', '!=', 'state')->firstOrFail();
        $prant = $unit->ancestorOfType('state');
        $this->assertNotNull($prant);
        $mk = function (string $mobile, ?string $email, bool $updates) use ($unit) {
            $u = $this->member($mobile, $email, $updates);
            $u->profile->update(['org_unit_id' => $unit->id]);

            return $u->fresh();
        };
        $a = $mk('+919800000101', 'a@example.com', true);
        $off = $mk('+919800000102', 'off@example.com', false);
        $author = $mk('+919800000103', null, false);

        $post = \App\Models\Post::forceCreate(['user_id' => $author->id, 'body' => 'Seva camp at the hostel', 'audience' => 'members', 'likes_count' => 9]);
        $private = \App\Models\Post::forceCreate(['user_id' => $author->id, 'body' => 'District only', 'audience' => 'area']);

        // Saturday: not yet.
        $this->travelTo(\Illuminate\Support\Carbon::parse('2027-01-09 12:00', 'Asia/Kolkata'));
        $post->forceFill(['created_at' => now()->subDays(2)])->save();
        $private->forceFill(['created_at' => now()->subDays(2)])->save();
        \App\Models\Circular::create(['title' => 'Membership drive 2027', 'body' => 'Every unit to enrol.', 'org_unit_id' => $prant->id, 'issued_by' => $author->id, 'published_at' => now()->subDay()]);
        $this->artisan('abvp:send-member-emails')->assertSuccessful();
        $this->assertCount(0, $this->sent());

        // Sunday 10 AM India time: once, only to members with updates on.
        $this->travelTo(\Illuminate\Support\Carbon::parse('2027-01-10 10:00', 'Asia/Kolkata'));
        $this->artisan('abvp:send-member-emails')->assertSuccessful();
        $this->artisan('abvp:send-member-emails')->assertSuccessful();
        $sent = $this->sent();
        $this->assertCount(1, $sent);
        $m = $sent[0]->getOriginalMessage();
        $this->assertSame('a@example.com', $m->getTo()[0]->getAddress());
        $this->assertStringContainsString($prant->name, $m->getSubject());
        $html = $m->getHtmlBody();
        $this->assertStringContainsString('Seva camp at the hostel', $html);
        $this->assertStringContainsString('Membership drive 2027', $html);
        $this->assertStringNotContainsString('District only', $html);
        $this->assertStringContainsString('/community/post/'.$post->id, $html);
        $this->assertNotNull($m->getHeaders()->get('List-Unsubscribe'));
        $this->assertSame(\App\Services\WeeklyDigest::week(), $a->fresh()->digest_week);

        // Switched off in admin: nothing the next Sunday.
        Setting::putMany(['email.digest' => '0']);
        $this->travelTo(\Illuminate\Support\Carbon::parse('2027-01-17 10:00', 'Asia/Kolkata'));
        $this->artisan('abvp:send-member-emails')->assertSuccessful();
        $this->assertCount(1, $this->sent());
    }

    public function test_newly_approved_members_get_one_welcome_email(): void
    {
        $old = $this->member('+919800000004', 'old@example.com'); // marked as already welcomed
        $new = $this->member('+919800000005', 'new@example.com');
        $new->forceFill(['welcome_emailed_at' => null])->save();
        $pending = $this->member('+919800000006', 'p@example.com', false, 'submitted');
        $pending->forceFill(['welcome_emailed_at' => null])->save();

        $this->artisan('abvp:send-member-emails')->assertSuccessful();
        $this->artisan('abvp:send-member-emails')->assertSuccessful();

        $sent = $this->sent();
        $this->assertCount(1, $sent);
        $m = $sent[0]->getOriginalMessage();
        $this->assertSame('new@example.com', $m->getTo()[0]->getAddress());
        $this->assertStringContainsString('Welcome', $m->getSubject());
        $this->assertStringContainsString('<html', (string) $m->getHtmlBody());
        $html = (string) $m->getHtmlBody();
        $p = $new->fresh()->profile;
        $this->assertStringContainsString((string) $p->member_id, $html);
        $this->assertStringContainsString('@'.$p->username, $html);
        $this->assertStringContainsString('https://abvpconnect.org/@'.$p->username, $html);
        $this->assertStringNotContainsStringIgnoringCase('approved', $html);
        $this->assertStringNotContainsString('{{', $html);
        $this->assertTrue($m->getHeaders()->has('List-Unsubscribe'));
        $this->assertSame('List-Unsubscribe=One-Click', $m->getHeaders()->get('List-Unsubscribe-Post')->getBodyAsString());

        // Switched off in admin: nobody new is welcomed.
        Setting::putMany(['email.welcome' => '0']);
        $pending->profile->forceFill(['membership_status' => 'approved'])->save();
        $this->artisan('abvp:send-member-emails')->assertSuccessful();
        $this->assertCount(1, $this->sent());
    }

    public function test_announcements_go_only_to_members_who_opted_in(): void
    {
        $in1 = $this->member('+919800000011', 'in1@example.com', true);
        $in2 = $this->member('+919800000012', 'in2@example.com', true);
        $this->member('+919800000013', 'out@example.com', false);
        $this->member('+919800000014', null, false);
        Sanctum::actingAs($this->admin());

        $this->getJson('/api/v1/admin/email-campaigns')->assertOk()->assertJsonPath('data.opted_in', 2)->assertJsonPath('data.mail_ready', true);
        $this->postJson('/api/v1/admin/email-campaigns/preview', ['group' => 'everyone'])->assertOk()->assertJsonPath('data.opted_in', 2);

        $body = ['subject' => 'Adhiveshan registrations open', 'body' => "Registrations are open.\n\nRead more at https://abvpconnect.org", 'button_label' => 'Register', 'button_url' => 'https://abvpconnect.org/events', 'group' => 'everyone'];
        $this->postJson('/api/v1/admin/email-campaigns/test', $body)->assertOk();
        $this->assertSame('admin@example.com', $this->sent()[0]->getOriginalMessage()->getTo()[0]->getAddress());

        $id = $this->postJson('/api/v1/admin/email-campaigns', $body)->assertCreated()->assertJsonPath('data.recipients', 2)->json('data.id');

        // One opts out before the batch runs: they are skipped.
        $in2->forceFill(['email_updates' => false])->save();
        $this->artisan('abvp:send-member-emails')->assertSuccessful();

        $c = EmailCampaign::find($id);
        $this->assertSame('sent', $c->status);
        $this->assertSame(1, $c->sent);
        $this->assertSame(1, $c->skipped);
        $to = collect($this->sent())->map(fn ($m) => $m->getOriginalMessage()->getTo()[0]->getAddress());
        $this->assertSame(['admin@example.com', 'in1@example.com'], $to->all());
        $html = (string) $this->sent()[1]->getOriginalMessage()->getHtmlBody();
        $this->assertStringContainsString('Registrations are open.', $html);
        $this->assertStringContainsString('href="https://abvpconnect.org/events"', $html);
        $this->assertStringContainsString('email/unsubscribe/'.$in1->id, $html);
    }

    public function test_nothing_is_sent_when_nobody_opted_in_and_a_campaign_can_be_cancelled(): void
    {
        $u = $this->member('+919800000021', 'x@example.com', false);
        Sanctum::actingAs($this->admin());
        $body = ['subject' => 'Hello there', 'body' => 'A short update for everyone.', 'group' => 'everyone'];
        $this->postJson('/api/v1/admin/email-campaigns', $body)->assertStatus(422)->assertJsonPath('error.code', 'NO_RECIPIENTS');

        $u->forceFill(['email_updates' => true])->save();
        $id = $this->postJson('/api/v1/admin/email-campaigns', $body)->assertCreated()->json('data.id');
        $this->postJson("/api/v1/admin/email-campaigns/{$id}/cancel")->assertOk()->assertJsonPath('data.status', 'cancelled');
        $this->artisan('abvp:send-member-emails')->assertSuccessful();
        $this->assertCount(0, $this->sent());
    }

    public function test_only_admins_can_send(): void
    {
        Sanctum::actingAs($this->member('+919800000031', 'y@example.com', true));
        $this->getJson('/api/v1/admin/email-campaigns')->assertStatus(403);
    }

    public function test_an_admin_emails_picked_members_and_typed_addresses(): void
    {
        $a = $this->member('+919800000021', 'asha@example.com');
        $noMail = $this->member('+919800000022', null);
        $admin = $this->admin();
        Sanctum::actingAs($admin);

        $people = $this->getJson('/api/v1/admin/direct-emails/people?q=Member')->assertOk()->json('data');
        $this->assertContains($a->id, array_column($people, 'user_id'));
        $this->assertNotContains($noMail->id, array_column($people, 'user_id'));
        $this->assertStringContainsString('•', $people[0]['email']);

        $this->postJson('/api/v1/admin/direct-emails', ['subject' => 'Hi', 'body' => 'Hello'])->assertStatus(422);
        $this->postJson('/api/v1/admin/direct-emails', ['emails' => ['not-an-email'], 'subject' => 'Hi there', 'body' => 'Hello'])->assertStatus(422);

        $this->postJson('/api/v1/admin/direct-emails', [
            'user_ids' => [$a->id], 'emails' => ['guest@example.org', 'ASHA@example.com'],
            'subject' => 'Your stay details', 'body' => "Please come to Hall B.\n\nThanks",
        ])->assertOk()->assertJsonPath('data.sent', 2);

        $sent = $this->sent();
        $this->assertCount(2, $sent);
        $to = array_map(fn ($m) => $m->getOriginalMessage()->getTo()[0]->getAddress(), $sent);
        sort($to);
        $this->assertSame(['asha@example.com', 'guest@example.org'], $to);
        $m = $sent[0]->getOriginalMessage();
        $this->assertSame('Your stay details', $m->getSubject());
        $this->assertSame('admin@example.com', $m->getReplyTo()[0]->getAddress());
        $this->assertStringContainsString('Hall B', (string) $m->getHtmlBody());
        $this->assertStringContainsString('sent to you by Admin', (string) $m->getHtmlBody());

        $this->getJson('/api/v1/admin/direct-emails')->assertOk()->assertJsonCount(2, 'data.history');

        Sanctum::actingAs($a);
        $this->postJson('/api/v1/admin/direct-emails', ['emails' => ['x@example.org'], 'subject' => 'Hi there', 'body' => 'Hello'])->assertStatus(403);
    }
}
