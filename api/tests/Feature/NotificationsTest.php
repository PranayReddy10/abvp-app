<?php

namespace Tests\Feature;

use App\Models\AppNotification;
use App\Models\User;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Laravel\Sanctum\Sanctum;
use Tests\TestCase;

class NotificationsTest extends TestCase
{
    use RefreshDatabase;

    public function test_notification_data_is_always_an_object(): void
    {
        $u = User::create(['mobile' => '+919811177788', 'name' => 'Asha']);
        AppNotification::sendMany([$u->id], 'event_registration_decided', 'Confirmed', null, []);
        AppNotification::sendMany([$u->id], 'post_comment', 'Reply', null, ['post_id' => 5]);
        Sanctum::actingAs($u);

        $raw = $this->getJson('/api/v1/notifications')->assertOk()->getContent();
        $this->assertStringContainsString('"data":{}', $raw);
        $this->assertStringContainsString('"data":{"post_id":5}', $raw);
    }

    public function test_people_delete_one_clear_read_or_clear_all_of_their_own_notifications(): void
    {
        $u = User::create(['mobile' => '+919811177789', 'name' => 'Ravi']);
        $other = User::create(['mobile' => '+919811177790', 'name' => 'Sita']);
        AppNotification::sendMany([$u->id], 'broadcast', 'One', null, []);
        AppNotification::sendMany([$u->id], 'broadcast', 'Two', null, []);
        AppNotification::sendMany([$u->id], 'broadcast', 'Three', null, []);
        AppNotification::sendMany([$other->id], 'broadcast', 'Not mine', null, []);
        $theirs = AppNotification::where('user_id', $other->id)->value('id');
        Sanctum::actingAs($u);

        // Someone else's notification can't be deleted.
        $this->deleteJson("/api/v1/notifications/$theirs")->assertOk();
        $this->assertDatabaseHas('app_notifications', ['id' => $theirs]);

        $one = AppNotification::where('user_id', $u->id)->where('title', 'One')->value('id');
        $this->deleteJson("/api/v1/notifications/$one")->assertOk();
        $this->assertDatabaseMissing('app_notifications', ['id' => $one]);

        // Clear read: only the ones already seen go.
        AppNotification::where('user_id', $u->id)->where('title', 'Two')->update(['read_at' => now()]);
        $this->deleteJson('/api/v1/notifications?only=read')->assertOk()->assertJsonPath('data.deleted', 1);
        $this->assertSame(['Three'], AppNotification::where('user_id', $u->id)->pluck('title')->all());

        // Clear all.
        $this->deleteJson('/api/v1/notifications')->assertOk();
        $this->assertSame(0, AppNotification::where('user_id', $u->id)->count());
        $this->assertSame(1, AppNotification::where('user_id', $other->id)->count());
    }
}
