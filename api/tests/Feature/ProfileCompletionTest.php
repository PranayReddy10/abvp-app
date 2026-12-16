<?php

namespace Tests\Feature;

use App\Models\User;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Laravel\Sanctum\Sanctum;
use Tests\TestCase;

class ProfileCompletionTest extends TestCase
{
    use RefreshDatabase;

    public function test_percent_grows_as_the_profile_is_filled(): void
    {
        $u = User::create(['mobile' => '+919848000111', 'name' => 'Asha Rao', 'status' => 'active']);
        $p = $u->profile()->create(['full_name' => 'Asha Rao']);
        Sanctum::actingAs($u);

        $first = $this->getJson('/api/v1/auth/me')->assertOk()->json('data.completion');
        $this->assertLessThan(50, $first['percent']);
        $this->assertContains('photo', array_column($first['todo'], 'key'));
        $this->assertContains('bio', array_column($first['todo'], 'key'));

        $p->forceFill(['bio' => 'Student karyakarta from Hyderabad', 'date_of_birth' => '2004-05-01', 'instagram' => 'asha.rao'])->save();
        $after = $this->getJson('/api/v1/auth/me')->json('data.completion');
        $this->assertSame($first['percent'] + 30, $after['percent']);
        $this->assertNotContains('bio', array_column($after['todo'], 'key'));
        $this->assertNotContains('socials', array_column($after['todo'], 'key'));
    }
}
