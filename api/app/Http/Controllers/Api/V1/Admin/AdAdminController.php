<?php

namespace App\Http\Controllers\Api\V1\Admin;

use App\Http\Controllers\Api\V1\AdController;
use App\Http\Controllers\Controller;
use App\Models\Ad;
use App\Models\Setting;
use App\Support\ApiException;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Storage;
use Illuminate\Support\Str;

/** Admin → Ads: sponsored posts, how often they appear, and Google AdMob. */
class AdAdminController extends Controller
{
    private function row(Ad $ad): array
    {
        return $ad->present() + [
            'is_active' => $ad->is_active,
            'live' => $ad->isLive(),
            'status' => $ad->status(),
            'starts_at' => $ad->starts_at?->toIso8601String(),
            'ends_at' => $ad->ends_at?->toIso8601String(),
            'max_views' => $ad->max_views,
            'completed_at' => $ad->completed_at?->toIso8601String(),
            'impressions' => $ad->impressions,
            'clicks' => $ad->clicks,
            'created_at' => $ad->created_at?->toIso8601String(),
        ];
    }

    public function index()
    {
        $this->authorizeIn('settings.manage');

        return $this->ok([
            'settings' => AdController::settings(),
            'ctas' => [...Ad::CTAS, ...Ad::APP_CTAS],
            'ads' => Ad::whereNull('owner_id')->orderByDesc('id')->get()->map(fn ($a) => $this->row($a))->values(),
        ]);
    }

    public function settings(Request $request)
    {
        $this->authorizeIn('settings.manage');
        $unit = ['nullable', 'string', 'max:80', 'regex:/^ca-app-pub-\d{16}\/\d{10}$/'];
        $d = $request->validate([
            'enabled' => ['required', 'boolean'],
            'feed_every' => ['required', 'integer', 'min:2', 'max:30'],
            'reels_every' => ['required', 'integer', 'min:2', 'max:30'],
            'per_person_daily' => ['nullable', 'integer', 'min:1', 'max:20'],
            'google_every' => ['nullable', 'integer', 'min:0', 'max:10'],
            'admob.enabled' => ['required', 'boolean'],
            'admob.android_feed' => $unit,
            'admob.android_reels' => $unit,
            'admob.ios_feed' => $unit,
            'admob.ios_reels' => $unit,
        ], [
            'admob.*.regex' => 'An AdMob ad unit ID looks like ca-app-pub-1234567890123456/1234567890.',
        ]);
        Setting::putMany([
            'ads.enabled' => $d['enabled'] ? '1' : '0',
            'ads.feed_every' => (string) $d['feed_every'],
            'ads.reels_every' => (string) $d['reels_every'],
            'ads.per_person_daily' => (string) ($d['per_person_daily'] ?? AdController::settings()['per_person_daily']),
            'ads.google_every' => (string) ($d['google_every'] ?? AdController::settings()['google_every']),
            'ads.admob_enabled' => $d['admob']['enabled'] ? '1' : '0',
            'ads.admob_android_feed' => $d['admob']['android_feed'] ?? null,
            'ads.admob_android_reels' => $d['admob']['android_reels'] ?? null,
            'ads.admob_ios_feed' => $d['admob']['ios_feed'] ?? null,
            'ads.admob_ios_reels' => $d['admob']['ios_reels'] ?? null,
        ], $request->user()->id);

        return $this->ok(AdController::settings());
    }

    /** Views, people, taps and money across all ads for the last 7, 30 or 90 days. */
    public function insights(Request $request)
    {
        $days = in_array((int) $request->query('days'), [1, 7, 30, 90], true) ? (int) $request->query('days') : 7;

        return $this->ok(\App\Services\AdStats::overview($days));
    }

    /** One ad or promotion, day by day. */
    public function adInsights(Request $request, Ad $ad)
    {
        $days = in_array((int) $request->query('days'), [7, 30, 90], true) ? (int) $request->query('days') : 30;

        return $this->ok(\App\Services\AdStats::forAd($ad, $days));
    }

    public function store(Request $request)
    {
        $this->authorizeIn('settings.manage');
        $ad = new Ad(['created_by' => $request->user()->id]);
        $this->fill($ad, $request, true);

        return $this->ok($this->row($ad), 201);
    }

    /** POST with multipart (a new photo or video may come along). */
    public function update(Request $request, Ad $ad)
    {
        $this->authorizeIn('settings.manage');
        $this->fill($ad, $request, false);

        return $this->ok($this->row($ad));
    }

    /** "Mark completed" stops the ad for good; completed = false shows it again. */
    public function complete(Request $request, Ad $ad)
    {
        $this->authorizeIn('settings.manage');
        $d = $request->validate(['completed' => ['required', 'boolean']]);
        $ad->completed_at = $d['completed'] ? now() : null;
        $ad->save();

        return $this->ok($this->row($ad));
    }

    public function destroy(Ad $ad)
    {
        $this->authorizeIn('settings.manage');
        if ($ad->media_path) {
            Storage::disk(config('abvp.media_disk'))->delete($ad->media_path);
        }
        $ad->delete();

        return $this->ok(null);
    }

    private function fill(Ad $ad, Request $request, bool $creating): void
    {
        $d = $request->validate([
            'advertiser' => ['required', 'string', 'max:120'],
            'body' => ['nullable', 'string', 'max:2000'],
            'link_url' => ['nullable', 'url:http,https', 'max:500'],
            'cta_label' => ['nullable', 'string', 'max:40'],
            'placement' => ['required', 'in:'.implode(',', Ad::PLACEMENTS)],
            'is_active' => ['required', 'boolean'],
            'starts_at' => ['nullable', 'date'],
            'ends_at' => ['nullable', 'date', 'after:starts_at'],
            'max_views' => ['nullable', 'integer', 'min:1', 'max:1000000000'],
            'media' => ['nullable', 'file', 'mimes:jpg,jpeg,png,webp,mp4,mov,webm', 'max:51200'],
            'remove_media' => ['nullable', 'boolean'],
        ], [
            'media.max' => 'The photo or video can be up to 50 MB.',
            'link_url.url' => 'Use a full link starting with https://',
        ]);
        $file = $request->file('media');
        $hasMedia = $file || ($ad->media_path && ! ($d['remove_media'] ?? false));
        if (! $hasMedia && trim((string) ($d['body'] ?? '')) === '') {
            throw new ApiException('AD_EMPTY', 'Add a photo, a video or some text.', 422);
        }
        if (($d['placement'] === 'reels') && ! ($file ? str_starts_with((string) $file->getMimeType(), 'video/') : $ad->media_type === 'video')) {
            throw new ApiException('AD_REELS_VIDEO', 'Ads shown only in reels need a video.', 422);
        }

        $ad->fill([
            'advertiser' => $d['advertiser'],
            'body' => $d['body'] ?? null,
            'link_url' => $d['link_url'] ?? null,
            'cta_label' => ($d['link_url'] ?? null) ? (($d['cta_label'] ?? null) ?: 'Learn more') : null,
            'placement' => $d['placement'],
            'is_active' => $d['is_active'],
            'starts_at' => $d['starts_at'] ?? null,
            'ends_at' => $d['ends_at'] ?? null,
            'max_views' => $d['max_views'] ?? null,
        ]);

        $disk = Storage::disk(config('abvp.media_disk'));
        $old = $ad->media_path;
        if ($file) {
            $video = str_starts_with((string) $file->getMimeType(), 'video/');
            $ad->media_path = $file->storeAs('ads/'.now()->format('Y-m'), Str::random(24).'.'.$file->extension(),
                ['disk' => config('abvp.media_disk'), 'visibility' => 'private']);
            $ad->media_type = $video ? 'video' : 'image';
        } elseif ($d['remove_media'] ?? false) {
            $ad->media_path = null;
            $ad->media_type = 'none';
        }
        $ad->save();
        if ($old && $old !== $ad->media_path) {
            $disk->delete($old);
        }
    }
}
