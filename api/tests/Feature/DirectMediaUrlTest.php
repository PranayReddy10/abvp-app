<?php

namespace Tests\Feature;

use App\Services\MediaStorage;
use App\Support\MediaUrl;
use Illuminate\Support\Facades\Storage;
use Tests\TestCase;

class DirectMediaUrlTest extends TestCase
{
    public function test_spaces_files_get_a_direct_stable_link_and_server_files_keep_the_server_link(): void
    {
        config(['filesystems.disks.spaces' => MediaStorage::diskConfig('blr1', 'bkt', 'KEY', 'SECRET'), 'abvp.media_disk' => 'spaces']);
        Storage::fake('local');

        $a = MediaUrl::make('media.photo', ['profile' => 1], 'photos/a.jpg', 60);
        $this->assertStringStartsWith('https://bkt.blr1.digitaloceanspaces.com/photos/a.jpg?', $a);
        $this->assertSame($a, MediaUrl::make('media.photo', ['profile' => 1], 'photos/a.jpg', 60));

        Storage::disk('local')->put('photos/old.jpg', 'x');
        $this->assertStringContainsString('/media/', MediaUrl::make('media.photo', ['profile' => 1], 'photos/old.jpg', 60));

        config(['abvp.media_disk' => 'local']);
        $this->assertStringNotContainsString('digitaloceanspaces', MediaUrl::make('media.photo', ['profile' => 1], 'photos/a.jpg', 60));
    }
}
