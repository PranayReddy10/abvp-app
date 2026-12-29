<?php

namespace App\Console\Commands;

use App\Models\Post;
use App\Support\VideoCover;
use Illuminate\Console\Command;

/** Cover pictures for videos uploaded before covers existed. Safe to run again. */
class MakeVideoCovers extends Command
{
    protected $signature = 'abvp:video-covers {--limit=500 : At most this many posts}';

    protected $description = 'Make cover pictures for uploaded post videos that have none (needs ffmpeg)';

    public function handle(): int
    {
        if (! VideoCover::available()) {
            $this->error('ffmpeg is not installed. On the server run: apt install -y ffmpeg');

            return self::FAILURE;
        }
        $made = 0;
        $failed = 0;
        Post::where('videos', 'like', '%"path"%')->orderByDesc('id')->limit((int) $this->option('limit'))
            ->each(function (Post $post) use (&$made, &$failed) {
                $videos = $post->videos ?? [];
                $changed = false;
                foreach ($videos as $i => $v) {
                    if (empty($v['path']) || ! empty($v['cover'])) {
                        continue;
                    }
                    if ($cover = VideoCover::forStored($v['path'])) {
                        $videos[$i]['cover'] = $cover;
                        $changed = true;
                        $made++;
                    } else {
                        $failed++;
                    }
                }
                if ($changed) {
                    $post->forceFill(['videos' => $videos])->saveQuietly();
                }
            });
        $this->info("Made $made covers".($failed ? ", $failed could not be read" : '').'.');

        return self::SUCCESS;
    }
}
