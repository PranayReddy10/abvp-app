<?php

namespace Tests\Feature;

use App\Models\Event;
use App\Models\EventRegistration;
use App\Models\EventTravel;
use App\Models\HelpRequest;
use App\Models\MemberProfile;
use App\Models\OrgUnit;
use App\Models\Post;
use App\Models\RoleAssignment;
use App\Models\User;
use Database\Seeders\DatabaseSeeder;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Laravel\Sanctum\Sanctum;
use Tests\TestCase;

class DeleteMyAccountTest extends TestCase
{
    use RefreshDatabase;

    protected function setUp(): void
    {
        parent::setUp();
        $this->seed(DatabaseSeeder::class);
    }

    private function person(?string $password = null): User
    {
        $u = User::create(['mobile' => '+919811'.random_int(100000, 999999), 'email' => 'x'.random_int(1, 99999).'@example.com']);
        if ($password) {
            $u->forceFill(['password' => $password])->save();
        }
        $p = new MemberProfile(['full_name' => 'Kiran Rao', 'org_unit_id' => OrgUnit::where('name', 'Telangana')->value('id')]);
        $p->user_id = $u->id;
        $p->member_id = 'D'.$u->id;
        $p->membership_status = 'approved';
        $p->save();

        return $u;
    }

    public function test_a_person_deletes_their_own_account_and_personal_data_goes(): void
    {
        $u = $this->person('StrongPass1');
        $e = Event::create(['title' => 'Adhiveshan', 'category' => 'conference', 'venue' => 'Hyderabad', 'starts_at' => now()->addDay(), 'ends_at' => now()->addDays(3),
            'org_unit_id' => OrgUnit::where('name', 'Telangana')->value('id'), 'organiser_id' => $u->id]);
        EventRegistration::create(['event_id' => $e->id, 'user_id' => $u->id, 'kind' => 'delegate', 'status' => 'registered', 'guest_name' => 'Kiran Rao', 'details' => ['mobile' => '9811000000']]);
        EventTravel::create(['event_id' => $e->id, 'user_id' => $u->id, 'mode' => 'train', 'arrival_point' => 'Secunderabad', 'arriving_at' => now()->addDay()]);
        HelpRequest::create(['event_id' => $e->id, 'raised_by' => $u->id, 'category' => 'food', 'message' => 'Where is lunch?', 'status' => 'open']);
        Post::create(['user_id' => $u->id, 'body' => 'Hello', 'audience' => 'members']);

        Sanctum::actingAs($u);
        $this->deleteJson('/api/v1/me', ['password' => 'wrong'])->assertStatus(422);
        $this->deleteJson('/api/v1/me', ['password' => 'StrongPass1'])->assertOk()->assertJsonPath('data.deleted', true);

        $u->refresh();
        $this->assertSame('deleted', $u->status);
        $this->assertNull($u->email);
        $this->assertStringStartsWith('deleted:', $u->mobile);
        $this->assertNull($u->profile);
        $this->assertSame(0, Post::where('user_id', $u->id)->count());
        $this->assertSame(0, EventTravel::where('user_id', $u->id)->count());
        $this->assertSame(0, HelpRequest::where('raised_by', $u->id)->count());
        $reg = EventRegistration::where('user_id', $u->id)->first();
        $this->assertSame('Deleted account', $reg->guest_name);
        $this->assertNull($reg->details);
        $this->assertSame(0, $u->tokens()->count());
    }

    public function test_without_a_password_the_person_types_delete_and_admins_cannot(): void
    {
        $u = $this->person();
        Sanctum::actingAs($u);
        $this->deleteJson('/api/v1/me', ['confirm' => 'yes'])->assertStatus(422);
        $this->deleteJson('/api/v1/me', ['confirm' => 'delete'])->assertOk();

        $admin = $this->person();
        RoleAssignment::create(['user_id' => $admin->id, 'role' => 'state_admin', 'org_unit_id' => OrgUnit::where('name', 'Telangana')->value('id')]);
        Sanctum::actingAs($admin);
        $this->deleteJson('/api/v1/me', ['confirm' => 'DELETE'])->assertStatus(403)->assertJsonPath('error.code', 'HAS_ADMIN_ROLE');
    }
}
