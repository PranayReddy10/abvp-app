<?php

namespace Tests\Feature;

use App\Models\OrgUnit;
use App\Models\RoleAssignment;
use App\Models\User;
use Database\Seeders\DatabaseSeeder;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Laravel\Sanctum\Sanctum;
use Tests\TestCase;

/** Settings → Thought for today: an admin's thought for a date, or null so the apps show their own. */
class ThoughtTest extends TestCase
{
    use RefreshDatabase;

    public function test_admin_sets_a_thought_for_a_date_and_everyone_sees_it_that_day(): void
    {
        $this->seed(DatabaseSeeder::class);
        $today = now('Asia/Kolkata')->toDateString();
        $tomorrow = now('Asia/Kolkata')->addDay()->toDateString();

        // Nothing set: null, so the app and website keep their own thought.
        $this->getJson('/api/v1/thought-for-today')->assertOk()->assertJsonPath('data', null);

        $a = User::create(['mobile' => '+919876500999', 'name' => 'Admin']);
        RoleAssignment::create(['user_id' => $a->id, 'role' => 'super_admin', 'org_unit_id' => OrgUnit::where('type', 'national')->value('id')]);
        Sanctum::actingAs($a);

        $id = $this->postJson('/api/v1/admin/thoughts', ['date' => $tomorrow, 'text' => 'Tomorrow', 'by' => ''])->assertOk()->json('data.id');
        $this->postJson('/api/v1/admin/thoughts', ['date' => $tomorrow, 'text' => 'Again'])->assertStatus(422);
        $this->getJson('/api/v1/thought-for-today')->assertJsonPath('data', null);

        $this->putJson("/api/v1/admin/thoughts/$id", ['date' => $today, 'text' => ' Arise, awake ', 'by' => 'Swami Vivekananda'])->assertOk();
        $this->getJson('/api/v1/thought-for-today')->assertOk()
            ->assertJsonPath('data.text', 'Arise, awake')
            ->assertJsonPath('data.by', 'Swami Vivekananda');
        $this->getJson('/api/v1/admin/thoughts')->assertOk()->assertJsonPath('data.items.0.date', $today);

        $this->deleteJson("/api/v1/admin/thoughts/$id")->assertOk();
        $this->getJson('/api/v1/thought-for-today')->assertJsonPath('data', null);

        Sanctum::actingAs(User::create(['mobile' => '+919876500111', 'name' => 'Member']));
        $this->postJson('/api/v1/admin/thoughts', ['date' => $today, 'text' => 'x'])->assertForbidden();
    }
}
