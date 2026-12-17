<?php

namespace Tests\Feature;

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
}
