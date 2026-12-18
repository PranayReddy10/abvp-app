<?php

namespace App\Http\Controllers\Api\V1;

use App\Http\Controllers\Controller;
use App\Models\Ad;
use App\Models\MemberProfile;
use App\Models\OrgUnit;
use App\Models\Post;
use App\Models\User;
use App\Services\Promotions;
use App\Support\ApiException;
use App\Support\MediaUrl;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\Storage;
use Illuminate\Support\Str;
use Illuminate\Validation\Rule;

/** Members buy promotions on ads.abvpconnect.org: boosts, profile tags, birthday wishes, business ads. */
class PromotionController extends Controller
{
    public function options(Request $request)
    {
        $user = $request->user();
        $set = Promotions::settings();
        $profile = $user->profile;
        $posts = Post::where('user_id', $user->id)->whereNull('hidden_at')->whereNull('repost_of_id')
            ->orderByDesc('id')->limit(30)->get()
            ->map(fn (Post $p) => [
                'id' => $p->id,
                'body' => Str::limit((string) $p->body, 120),
                'thumb' => $p->thumbUrls()[0] ?? null,
                'is_video' => ! empty($p->videos),
                'at' => $p->created_at?->toIso8601String(),
            ])->values();

        return $this->ok([
            'enabled' => $set['enabled'],
            'payments_ready' => $set['cashfree']['app_id'] && $set['cashfree']['has_secret'],
            'mode' => $set['cashfree']['mode'],
            'max_days' => $set['max_days'],
            'kinds' => array_values(array_filter($set['kinds'], fn ($k) => $k['enabled'])),
            'ctas' => Ad::CTAS,
            'states' => OrgUnit::where('type', 'state')->where('is_active', true)->orderBy('name')->pluck('name'),
            'me' => [
                'name' => $profile?->full_name ?: $user->name,
                'username' => $profile?->username,
                'member_id' => $profile?->member_id,
                'photo_url' => $profile?->photo_path ? MediaUrl::make('media.photo', ['profile' => $profile->id], $profile->photo_path, 30) : null,
                'has_mobile' => (bool) $user->mobile,
            ],
            'posts' => $posts,
        ]);
    }

    public function quote(Request $request)
    {
        $d = $request->validate([
            'kind' => ['required', Rule::in(array_keys(Promotions::KINDS))],
            'per_day' => ['required', 'integer', 'min:1', 'max:100000'],
            'days' => ['required', 'integer', 'min:1', 'max:'.Promotions::MAX_DAYS],
        ]);

        return $this->ok(Promotions::quote($d['kind'], $d['per_day'], $d['days']));
    }

    public function index(Request $request)
    {
        $ads = Ad::where('owner_id', $request->user()->id)->with('post.author.profile', 'subject.profile')->orderByDesc('id')->limit(100)->get();

        return $this->ok($ads->map(fn (Ad $a) => $this->row($a))->values());
    }

    public function show(Request $request, Ad $ad)
    {
        $this->own($request, $ad);

        return $this->ok($this->row($ad));
    }

    /** Multipart: the promotion's details, with an optional photo or video. Saved unpaid. */
    public function store(Request $request)
    {
        $user = $request->user();
        if (! Promotions::settings()['enabled']) {
            throw new ApiException('PROMOTIONS_OFF', 'Promotions are not open yet.', 403);
        }
        $kind = (string) $request->input('kind');
        $card = in_array($kind, Promotions::CARD_KINDS, true);
        $d = $request->validate([
            'kind' => ['required', Rule::in(array_keys(Promotions::KINDS))],
            'per_day' => ['required', 'integer', 'min:1', 'max:100000'],
            'days' => ['required', 'integer', 'min:1', 'max:'.Promotions::MAX_DAYS],
            'starts_on' => [$kind === 'birthday' ? 'required' : 'nullable', 'date', 'after_or_equal:today', 'before:'.now()->addDays(90)->toDateString()],
            'placement' => ['nullable', Rule::in(Ad::PLACEMENTS)],
            'audience_states' => ['nullable', 'array', 'max:40'],
            'audience_states.*' => ['string', Rule::exists('org_units', 'name')->where('type', 'state')->where('is_active', true)],
            'post_id' => [$kind === 'post' ? 'required' : 'prohibited', 'integer'],
            'tag_text' => [$kind === 'tag' ? 'required' : 'prohibited', 'string', 'min:2', 'max:30'],
            'person' => ['nullable', 'string', 'max:60'], // birthday: member ID or @username
            'advertiser' => [in_array($kind, ['link', 'business', 'app', 'event', 'birthday'], true) ? 'required' : 'nullable', 'string', 'min:2', 'max:80'],
            'body' => [$card ? 'required' : 'nullable', 'string', 'max:500'],
            'link_url' => [in_array($kind, ['link', 'business', 'app', 'event'], true) ? 'required' : 'nullable', 'url:https', 'max:500'],
            'cta_label' => ['nullable', Rule::in(Ad::CTAS)],
            'media' => [$card ? 'nullable' : 'prohibited', 'file', 'mimes:jpg,jpeg,png,webp,mp4,mov,webm', 'max:51200'],
        ], [
            'link_url.url' => 'Enter a full link starting with https://',
            'media.max' => 'The photo or video can be up to 50 MB.',
            'audience_states.*.exists' => 'Choose states from the list.',
        ]);
        $q = Promotions::quote($kind, (int) $d['per_day'], (int) $d['days']);

        $ad = new Ad;
        $ad->forceFill([
            'owner_id' => $user->id,
            'kind' => $kind,
            'created_by' => $user->id,
            'placement' => $d['placement'] ?? 'both',
            'is_active' => false,
            'review_status' => 'unpaid',
            'payment_status' => 'unpaid',
            'daily_budget' => $q['per_day'] * 100,
            'days' => $q['days'],
            'cpm' => $q['cpm'],
            'amount' => $q['amount'],
            'daily_cap' => $q['views_per_day'],
            'max_views' => $q['views_total'],
            'audience_states' => ! empty($d['audience_states']) ? array_values(array_unique($d['audience_states'])) : null,
            'starts_at' => ! empty($d['starts_on']) ? \Illuminate\Support\Carbon::parse($d['starts_on'], 'Asia/Kolkata')->startOfDay()->utc() : null,
            'advertiser' => $d['advertiser'] ?? ($user->profile?->full_name ?: $user->name ?: 'ABVP Connect member'),
            'body' => $d['body'] ?? null,
            'link_url' => $d['link_url'] ?? null,
            'cta_label' => $d['cta_label'] ?? ($card ? 'Learn more' : null),
        ]);

        if ($kind === 'post') {
            $post = Post::where('id', $d['post_id'])->where('user_id', $user->id)->whereNull('hidden_at')->first()
                ?? throw new ApiException('POST_NOT_YOURS', 'Choose one of your own published posts.');
            $ad->post_id = $post->id;
            $ad->placement = ! empty($post->videos) ? 'both' : 'feed';
        }
        if (in_array($kind, ['profile', 'tag'], true)) {
            $ad->subject_user_id = $user->id;
            if ($kind === 'tag') {
                $ad->tag_text = trim($d['tag_text']);
                $ad->placement = 'feed';
            }
        }
        if ($kind === 'birthday' && ! empty($d['person'])) {
            $ref = ltrim(trim($d['person']), '@');
            $profile = MemberProfile::where('member_id', strtoupper($ref))->orWhere('username', strtolower($ref))->first()
                ?? throw new ApiException('PERSON_NOT_FOUND', 'No member has this member ID or username.');
            $ad->subject_user_id = $profile->user_id;
        }
        if ($request->file('media')) {
            $file = $request->file('media');
            $video = str_starts_with((string) $file->getMimeType(), 'video/');
            $ad->media_path = $file->storeAs('ads/'.now()->format('Y-m'), Str::random(24).'.'.$file->extension(),
                ['disk' => config('abvp.media_disk'), 'visibility' => 'private']);
            $ad->media_type = $video ? 'video' : 'image';
        } else {
            $ad->media_type = 'none';
        }
        $ad->save();

        return $this->ok($this->row($ad->fresh()), 201);
    }

    /** Only promotions that were never paid can be removed. */
    public function destroy(Request $request, Ad $ad)
    {
        $this->own($request, $ad);
        if ($ad->payment_status !== 'unpaid') {
            throw new ApiException('PAID', 'Paid promotions cannot be deleted. Ask the ABVP Connect team if you need help.');
        }
        if ($ad->media_path) {
            Storage::disk(config('abvp.media_disk'))->delete($ad->media_path);
        }
        $ad->delete();

        return $this->ok(['deleted' => true]);
    }

    public function pay(Request $request, Ad $ad)
    {
        $this->own($request, $ad);

        return $this->ok(Promotions::checkout($ad, $request->user()));
    }

    /** Called when the customer returns from the payment page. */
    public function verify(Request $request, Ad $ad)
    {
        $this->own($request, $ad);

        return $this->ok($this->row(Promotions::verify($ad)));
    }

    /** Cashfree tells us about payments here. Signed with the client secret. */
    public function webhook(Request $request)
    {
        $body = $request->getContent();
        if (! Promotions::webhookValid($body, $request->header('x-webhook-timestamp'), $request->header('x-webhook-signature'))) {
            return response()->json(['ok' => false], 401);
        }
        $data = json_decode($body, true) ?: [];
        $orderId = $data['data']['order']['order_id'] ?? null;
        if (($data['type'] ?? '') === 'PAYMENT_SUCCESS_WEBHOOK' && $orderId && ($data['data']['payment']['payment_status'] ?? '') === 'SUCCESS') {
            Promotions::markPaid((string) $orderId, (string) ($data['data']['payment']['cf_payment_id'] ?? '') ?: null);
        }

        return response()->json(['ok' => true]);
    }

    // ------------------------------------------------------------ sign-in handoff

    /** The app or website asks for a one-time code to open ads.abvpconnect.org already signed in. */
    public function handoff(Request $request)
    {
        $code = Str::random(48);
        Cache::put('handoff:'.hash('sha256', $code), $request->user()->id, now()->addMinutes(2));

        return $this->ok(['code' => $code, 'url' => rtrim((string) config('abvp.ads_url'), '/').'/auth#code='.$code]);
    }

    /** The ads portal swaps the code (usable once, for two minutes) for its own sign-in token. */
    public function exchange(Request $request)
    {
        $d = $request->validate(['code' => ['required', 'string', 'size:48']]);
        $userId = Cache::pull('handoff:'.hash('sha256', $d['code']));
        $user = $userId ? User::find($userId) : null;
        if (! $user || $user->status !== 'active') {
            throw new ApiException('CODE_EXPIRED', 'This sign-in link has expired. Open Promote again from the app or website.', 401);
        }

        return $this->ok(['token' => $user->createToken('ads-portal')->plainTextToken]);
    }

    // ------------------------------------------------------------ helpers

    private function own(Request $request, Ad $ad): void
    {
        if ($ad->owner_id !== $request->user()->id) {
            throw new ApiException('NOT_FOUND', 'Promotion not found.', 404);
        }
    }

    public static function row(Ad $a): array
    {
        $tz = 'Asia/Kolkata';

        return [
            'id' => $a->id,
            'kind' => $a->kind,
            'kind_label' => Promotions::KINDS[$a->kind][0] ?? $a->kind,
            'status' => $a->status(),
            'review_status' => $a->review_status,
            'review_note' => $a->review_note,
            'payment_status' => $a->payment_status,
            'preview' => $a->present(),
            'tag_text' => $a->tag_text,
            'per_day' => intdiv((int) $a->daily_budget, 100),
            'days' => $a->days,
            'amount_rupees' => round((int) $a->amount / 100, 2),
            'audience_states' => $a->audience_states,
            'views_total' => $a->max_views,
            'impressions' => $a->impressions,
            'clicks' => $a->clicks,
            'spent_rupees' => $a->cpm ? round(min((int) $a->amount, intdiv($a->impressions * (int) $a->cpm, 1000)) / 100, 2) : null,
            'starts_at' => $a->starts_at?->timezone($tz)->toIso8601String(),
            'ends_at' => $a->ends_at?->timezone($tz)->toIso8601String(),
            'paid_at' => $a->paid_at?->toIso8601String(),
            'refunded_at' => $a->refunded_at?->toIso8601String(),
            'created_at' => $a->created_at?->toIso8601String(),
        ];
    }
}
