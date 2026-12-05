<?php

namespace Tests\Unit;

use App\Http\Controllers\Api\V1\DirectoryController;
use App\Models\User;
use Tests\TestCase;

/** "Active now" means seen or signed in within the last 10 minutes. */
class ActivityTest extends TestCase
{
    public function test_active_now_is_the_last_ten_minutes(): void
    {
        $u = new User;
        $this->assertSame(['last_active_at' => null, 'active_now' => false], DirectoryController::activity($u));

        $u->last_login_at = now()->subDays(20);
        $u->last_seen_at = now()->subMinutes(9);
        $a = DirectoryController::activity($u);
        $this->assertTrue($a['active_now']);
        $this->assertSame($u->last_seen_at->toIso8601String(), $a['last_active_at']);

        $u->last_seen_at = now()->subMinutes(11);
        $this->assertFalse(DirectoryController::activity($u)['active_now']);
    }
}
