<?php

namespace Tests\Feature;

use App\Models\OrgUnit;
use App\Models\RoleAssignment;
use App\Models\User;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Laravel\Sanctum\Sanctum;
use Tests\TestCase;

class JourneyTest extends TestCase
{
    use RefreshDatabase;

    public function test_anyone_saves_their_abvp_journey_and_profiles_show_a_summary(): void
    {
        $u = User::create(['mobile' => '+919848000222', 'name' => 'Ravi Kumar', 'status' => 'active']);
        $u->profile()->create(['full_name' => 'Ravi Kumar']);
        Sanctum::actingAs($u);

        $this->putJson('/api/v1/me/journey', ['status' => 'nope'])->assertStatus(422);
        $this->putJson('/api/v1/me/journey', [
            'status' => 'former',
            'roles' => [['title' => 'Unit Pramukh', 'from' => 2012, 'to' => 2010]],
        ])->assertStatus(422);

        $r = $this->putJson('/api/v1/me/journey', [
            'status' => 'former',
            'joined_year' => 2008,
            'joined_place' => ' Osmania University ',
            'roles' => [
                ['title' => 'Unit Pramukh', 'level' => 'unit', 'from' => 2009, 'to' => 2011],
                ['title' => 'Prant Sah Mantri', 'level' => 'prant', 'place' => 'Telangana', 'from' => 2014, 'to' => 2016],
            ],
            'now_doing' => 'job',
            'now_details' => 'Software engineer',
            'now_city' => 'Bengaluru',
            'can_help' => ['mentor', 'speak', 'mentor'],
        ])->assertOk();

        $j = $r->json('data.journey');
        $this->assertSame('Osmania University', $j['joined_place']);
        $this->assertSame('Prant Sah Mantri', $j['roles'][0]['title']);
        $this->assertSame(['mentor', 'speak'], $j['can_help']);
        $this->assertSame('Former karyakarta · joined 2008 · Prant Sah Mantri (2014–2016)', $r->json('data.journey_summary'));

        $this->getJson('/api/v1/auth/me')->assertOk()->assertJsonPath('data.profile.journey.now_city', 'Bengaluru');

        $this->putJson('/api/v1/me/journey', ['clear' => true])->assertOk()->assertJsonPath('data.journey', null);
    }

    public function test_admin_member_list_shows_the_journey_and_filters_by_it(): void
    {
        $this->seed(\Database\Seeders\DatabaseSeeder::class);
        $admin = User::create(['mobile' => '+919848000333', 'name' => 'Admin', 'status' => 'active']);
        RoleAssignment::create(['user_id' => $admin->id, 'role' => 'super_admin', 'org_unit_id' => OrgUnit::where('type', 'national')->value('id')]);

        $former = User::create(['mobile' => '+919848000444', 'name' => 'Old Karyakarta', 'status' => 'active']);
        $former->profile()->create(['full_name' => 'Old Karyakarta'])->forceFill(['journey' => [
            'status' => 'former', 'joined_year' => 2001, 'roles' => [['title' => 'Vibhag Pramukh', 'level' => 'vibhag', 'place' => null, 'from' => 2004, 'to' => 2006]],
            'now_details' => 'Advocate', 'now_city' => 'Warangal', 'can_help' => ['mentor'],
        ]])->save();
        $active = User::create(['mobile' => '+919848000555', 'name' => 'New Karyakarta', 'status' => 'active']);
        $active->profile()->create(['full_name' => 'New Karyakarta'])->forceFill(['journey' => ['status' => 'active', 'joined_year' => 2024, 'roles' => []]])->save();
        $none = User::create(['mobile' => '+919848000666', 'name' => 'No Journey', 'status' => 'active']);
        $none->profile()->create(['full_name' => 'No Journey']);

        Sanctum::actingAs($admin);
        $rows = collect($this->getJson('/api/v1/admin/accounts?per_page=50')->assertOk()->json('data'))->keyBy('user_id');
        $this->assertSame('Former karyakarta · joined 2001 · Vibhag Pramukh (2004–2006)', $rows[$former->id]['journey']['summary']);
        $this->assertSame('Advocate · Warangal', $rows[$former->id]['journey']['now']);
        $this->assertNull($rows[$none->id]['journey']);

        $ids = fn ($status) => collect($this->getJson("/api/v1/admin/accounts?status={$status}&per_page=50")->assertOk()->json('data'))->pluck('user_id')->sort()->values()->all();
        $this->assertSame([$former->id, $active->id], $ids('journey'));
        $this->assertSame([$former->id], $ids('former'));
    }

    public function test_admin_can_switch_the_journey_off(): void
    {
        $u = User::create(['mobile' => '+919848000223', 'name' => 'Ravi', 'status' => 'active']);
        $u->profile()->create(['full_name' => 'Ravi', 'journey' => ['status' => 'current', 'joined_year' => 2010]]);
        Sanctum::actingAs($u);
        $this->getJson('/api/v1/site')->assertJsonPath('data.features.journey', true);
        $this->getJson('/api/v1/admin/settings/features')->assertForbidden();

        \App\Models\Setting::putMany(['features.journey' => '0']);
        $this->getJson('/api/v1/site')->assertJsonPath('data.features.journey', false);
        $this->putJson('/api/v1/me/journey', ['status' => 'current'])->assertForbidden();
        $this->getJson('/api/v1/me')->assertJsonPath('data.profile.journey', null)
            ->assertJsonPath('data.profile.journey_summary', null);
    }
}
