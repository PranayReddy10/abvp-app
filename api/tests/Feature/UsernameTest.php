<?php

namespace Tests\Feature;

use App\Models\MemberProfile;
use App\Models\OrgUnit;
use App\Models\User;
use App\Support\Username;
use Database\Seeders\DatabaseSeeder;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Laravel\Sanctum\Sanctum;
use Tests\TestCase;

class UsernameTest extends TestCase
{
    use RefreshDatabase;

    protected function setUp(): void
    {
        parent::setUp();
        $this->seed(DatabaseSeeder::class);
    }

    private function member(string $name, string $mobile): User
    {
        $u = User::create(['mobile' => $mobile, 'status' => 'active']);
        $p = new MemberProfile(['full_name' => $name, 'org_unit_id' => OrgUnit::where('name', 'Osmania University')->value('id'), 'bio' => 'Karyakarta', 'public_profile' => true]);
        $p->user_id = $u->id;
        $p->member_id = 'ABVP-U-'.substr($mobile, -4);
        $p->membership_status = 'approved';
        $p->save();

        return $u;
    }

    public function test_everyone_gets_a_username_from_their_name_and_it_finds_the_profile(): void
    {
        $a = $this->member('Sumanth Neriya', '+919822200001');
        $b = $this->member('Sumanth Neriya', '+919822200002');
        $this->assertSame('sumanth.neriya', $a->profile->username);
        $this->assertSame('sumanth.neriya2', $b->profile->username);

        // Both the @username and the ABVP member number open the same profile.
        $this->getJson('/api/v1/public/members/@sumanth.neriya')->assertOk()->assertJsonPath('data.member_id', 'ABVP-U-0001')->assertJsonPath('data.username', 'sumanth.neriya');
        $this->getJson('/api/v1/public/members/ABVP-U-0001')->assertOk()->assertJsonPath('data.username', 'sumanth.neriya');
        $this->getJson('/api/v1/share/members/ABVP-U-0002')->assertJsonPath('data.url', 'https://abvpconnect.org/@sumanth.neriya2');
        Sanctum::actingAs($b);
        $this->getJson('/api/v1/members/@sumanth.neriya')->assertOk()->assertJsonPath('data.member_id', 'ABVP-U-0001');
    }

    public function test_members_change_their_username_with_rules(): void
    {
        $a = $this->member('Anusha', '+919822200011');
        $this->member('Ravi', '+919822200012');
        Sanctum::actingAs($a);

        $this->getJson('/api/v1/me/username-check?u=ravi')->assertJsonPath('data.available', false);
        $this->getJson('/api/v1/me/username-check?u=@Anusha.ABVP')->assertJsonPath('data.available', true)->assertJsonPath('data.username', 'anusha.abvp');
        foreach (['ab', '.anusha', 'anusha.', 'anu..sha', '12345', 'admin', 'anusha!'] as $bad) {
            $this->patchJson('/api/v1/me/profile', ['username' => $bad])->assertStatus(422);
        }
        $this->patchJson('/api/v1/me/profile', ['username' => 'ravi'])->assertStatus(422)->assertJsonPath('error.code', 'USERNAME_TAKEN');

        $this->patchJson('/api/v1/me/profile', ['username' => '@Anusha.ABVP'])->assertOk();
        $this->assertSame('anusha.abvp', $a->profile->fresh()->username);
        $this->getJson('/api/v1/me/profile')->assertJsonPath('data.username', 'anusha.abvp')->assertJsonPath('data.member_id', 'ABVP-U-0011');
        // Not again within 14 days (shared links would break too often).
        $this->patchJson('/api/v1/me/profile', ['username' => 'anusha_2'])->assertStatus(422)->assertJsonPath('error.code', 'USERNAME_RECENT');
        // Saving other details with the same username is fine.
        $this->patchJson('/api/v1/me/profile', ['username' => 'anusha.abvp', 'bio' => 'Hello'])->assertOk();
        $this->assertTrue(Username::valid('anusha_2'));
    }
}
