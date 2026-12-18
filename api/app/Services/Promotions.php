<?php

namespace App\Services;

use App\Models\Ad;
use App\Models\AppNotification;
use App\Models\Setting;
use App\Models\User;
use App\Support\ApiException;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Str;

/**
 * Paid promotions bought on ads.abvpconnect.org. A promotion is an Ad row with an owner; it is paid
 * through Cashfree, checked by an admin, and then shown in the feed and reels like any sponsored post.
 * Money is kept in paise.
 */
class Promotions
{
    /** kind => [label, what it is, default ₹ per 1,000 views, default minimum ₹ a day]. A tag is priced per day. */
    public const KINDS = [
        'post' => ['Boost a post or reel', 'Show one of your posts or reels to more people.', 50, 50],
        'profile' => ['Boost your profile', 'Show your profile with a View profile button.', 50, 50],
        'tag' => ['Profile tag', 'A highlighted tag on your profile, like “🎓 State topper 2026”.', 0, 20],
        'birthday' => ['Birthday wishes', 'Wish someone a happy birthday in front of everyone.', 40, 49],
        'link' => ['Promote a link', 'Your website, YouTube channel or Instagram page.', 60, 50],
        'business' => ['Business promotion', 'Your shop, institute or service.', 80, 100],
        'app' => ['App promotion', 'Get people to install your app.', 80, 100],
        'event' => ['Event or registration', 'Get people to register for an event in their prant.', 50, 50],
    ];

    /** Kinds made of the customer's own picture, text and button. */
    public const CARD_KINDS = ['link', 'business', 'app', 'event', 'birthday'];

    public const MAX_DAYS = 30;

    public static function settings(): array
    {
        $s = Setting::allValues();
        $kinds = [];
        foreach (self::KINDS as $k => [$label, $about, $cpm, $min]) {
            $kinds[$k] = [
                'key' => $k,
                'label' => $label,
                'about' => $about,
                'enabled' => ($s["promo.$k.enabled"] ?? '1') === '1',
                'cpm' => max(0, (int) ($s["promo.$k.cpm"] ?? $cpm)),           // ₹ per 1,000 views
                'min_per_day' => max(1, (int) ($s["promo.$k.min_day"] ?? $min)), // ₹ a day
            ];
        }

        return [
            'enabled' => ($s['promo.enabled'] ?? '0') === '1',
            'ios_button' => ($s['promo.ios_button'] ?? '0') === '1',
            'max_days' => self::MAX_DAYS,
            'kinds' => $kinds,
            'cashfree' => [
                'mode' => ($s['promo.cf_mode'] ?? 'sandbox') === 'production' ? 'production' : 'sandbox',
                'app_id' => $s['promo.cf_app_id'] ?? null,
                'has_secret' => ! empty($s['promo.cf_secret']),
            ],
        ];
    }

    /** What a budget buys. Amounts in rupees in, paise out. */
    public static function quote(string $kind, int $perDay, int $days): array
    {
        $k = self::settings()['kinds'][$kind] ?? throw new ApiException('UNKNOWN_KIND', 'Choose what you want to promote.');
        if (! $k['enabled']) {
            throw new ApiException('KIND_OFF', $k['label'].' is not available right now.');
        }
        if ($perDay < $k['min_per_day']) {
            throw new ApiException('BUDGET_TOO_LOW', 'The minimum for '.$k['label'].' is ₹'.$k['min_per_day'].' a day.');
        }
        if ($days < 1 || $days > self::MAX_DAYS) {
            throw new ApiException('BAD_DAYS', 'Choose between 1 and '.self::MAX_DAYS.' days.');
        }
        $total = $perDay * $days * 100;
        $views = $k['cpm'] > 0 ? intdiv($perDay * 1000, $k['cpm']) : null; // a day

        return [
            'kind' => $kind,
            'per_day' => $perDay,
            'days' => $days,
            'amount' => $total,
            'amount_rupees' => $perDay * $days,
            'cpm' => $k['cpm'] * 100,
            'views_per_day' => $views,
            'views_total' => $views !== null ? $views * $days : null,
        ];
    }

    // ---------------------------------------------------------------- Cashfree

    private static function cf(): array
    {
        $s = Setting::allValues();
        $id = $s['promo.cf_app_id'] ?? null;
        $secret = $s['promo.cf_secret'] ?? null;
        if (! $id || ! $secret) {
            throw new ApiException('PAYMENTS_OFF', 'Payments are not set up yet. Please try again later.', 503);
        }
        $prod = ($s['promo.cf_mode'] ?? 'sandbox') === 'production';

        return [$prod ? 'https://api.cashfree.com/pg' : 'https://sandbox.cashfree.com/pg', $id, $secret, $prod ? 'production' : 'sandbox'];
    }

    private static function cfHttp()
    {
        [$base, $id, $secret] = self::cf();

        return Http::baseUrl($base)->timeout(15)->acceptJson()->withHeaders([
            'x-client-id' => $id, 'x-client-secret' => $secret, 'x-api-version' => '2023-08-01',
        ]);
    }

    /** Starts a Cashfree checkout for an unpaid promotion. */
    public static function checkout(Ad $ad, User $user): array
    {
        if ($ad->payment_status !== 'unpaid') {
            throw new ApiException('ALREADY_PAID', 'This promotion is already paid.');
        }
        $phone = substr(preg_replace('/\D/', '', (string) $user->mobile), -10);
        if (strlen($phone) !== 10) {
            throw new ApiException('MOBILE_NEEDED', 'Add your mobile number in Edit profile first; the payment page needs it.');
        }
        [, , , $mode] = self::cf();
        $orderId = 'PROMO-'.$ad->id.'-'.Str::upper(Str::random(6));
        $res = self::cfHttp()->post('/orders', [
            'order_id' => $orderId,
            'order_amount' => round($ad->amount / 100, 2),
            'order_currency' => 'INR',
            'customer_details' => [
                'customer_id' => 'u'.$user->id,
                'customer_phone' => $phone,
                'customer_name' => Str::limit((string) ($user->profile?->full_name ?: $user->name ?: 'ABVP Connect member'), 60, ''),
                'customer_email' => $user->email ?: null,
            ],
            'order_meta' => [
                'return_url' => rtrim((string) config('abvp.ads_url'), '/').'/promotions/'.$ad->id.'?order_id={order_id}',
                'notify_url' => rtrim((string) config('app.url'), '/').'/api/v1/webhooks/cashfree',
            ],
            'order_note' => Str::limit(self::KINDS[$ad->kind][0].' #'.$ad->id, 100, ''),
        ]);
        if (! $res->successful() || ! $res->json('payment_session_id')) {
            report(new \RuntimeException('Cashfree order failed: '.$res->status().' '.Str::limit($res->body(), 300)));
            throw new ApiException('PAYMENT_START_FAILED', 'Could not open the payment page. Please try again.', 502);
        }
        $ad->forceFill(['cf_order_id' => $orderId])->save();

        return ['payment_session_id' => $res->json('payment_session_id'), 'order_id' => $orderId, 'mode' => $mode];
    }

    /** Asks Cashfree whether the order is paid and records it. */
    public static function verify(Ad $ad): Ad
    {
        if ($ad->payment_status === 'unpaid' && $ad->cf_order_id) {
            $res = self::cfHttp()->get('/orders/'.$ad->cf_order_id);
            if ($res->successful() && $res->json('order_status') === 'PAID') {
                self::markPaid($ad->cf_order_id, null);
            }
        }

        return $ad->fresh();
    }

    /** Checks a webhook really came from Cashfree: base64(HMAC-SHA256(timestamp + body, secret)). */
    public static function webhookValid(string $body, ?string $timestamp, ?string $signature): bool
    {
        $secret = Setting::allValues()['promo.cf_secret'] ?? null;
        if (! $secret || ! $timestamp || ! $signature) {
            return false;
        }

        return hash_equals(base64_encode(hash_hmac('sha256', $timestamp.$body, $secret, true)), $signature);
    }

    /** Payment received: the promotion goes to the admins for review. Safe to call twice. */
    public static function markPaid(string $orderId, ?string $paymentId): ?Ad
    {
        return DB::transaction(function () use ($orderId, $paymentId) {
            $ad = Ad::where('cf_order_id', $orderId)->lockForUpdate()->first();
            if (! $ad || $ad->payment_status !== 'unpaid') {
                return $ad;
            }
            $ad->forceFill([
                'payment_status' => 'paid', 'paid_at' => now(), 'cf_payment_id' => $paymentId,
                'review_status' => 'in_review',
            ])->save();
            if ($ad->owner_id) {
                AppNotification::sendMany([$ad->owner_id], 'promotion', 'Payment received', 'Your promotion is being checked and will go live once approved.', ['promotion_id' => $ad->id]);
            }

            return $ad;
        });
    }

    public static function approve(Ad $ad, User $admin): Ad
    {
        if ($ad->review_status !== 'in_review') {
            throw new ApiException('NOT_IN_REVIEW', 'Only paid promotions waiting for review can be approved.');
        }
        $start = $ad->starts_at && $ad->starts_at->isFuture() ? $ad->starts_at : now();
        $ad->forceFill([
            'review_status' => 'approved', 'reviewed_by' => $admin->id, 'reviewed_at' => now(), 'review_note' => null,
            'is_active' => true, 'starts_at' => $start, 'ends_at' => $start->copy()->addDays((int) $ad->days),
        ])->save();
        if ($ad->owner_id) {
            AppNotification::sendMany([$ad->owner_id], 'promotion', 'Your promotion is approved', $start->isFuture() ? 'It starts on '.$start->timezone('Asia/Kolkata')->format('j M').'.' : 'It is live now.', ['promotion_id' => $ad->id]);
        }

        return $ad;
    }

    /** Not approved: the full amount goes back to the customer through Cashfree. */
    public static function reject(Ad $ad, User $admin, string $reason): Ad
    {
        if (! in_array($ad->review_status, ['in_review', 'approved'], true)) {
            throw new ApiException('NOT_IN_REVIEW', 'This promotion cannot be rejected now.');
        }
        $ad->forceFill([
            'review_status' => 'rejected', 'review_note' => $reason, 'reviewed_by' => $admin->id, 'reviewed_at' => now(),
            'is_active' => false,
        ])->save();
        self::refund($ad, $reason);
        if ($ad->owner_id) {
            AppNotification::sendMany([$ad->owner_id], 'promotion', 'Your promotion was not approved', $reason.($ad->payment_status === 'refunded' ? ' Your money is being refunded.' : ''), ['promotion_id' => $ad->id]);
        }

        return $ad->fresh();
    }

    private static function refund(Ad $ad, string $note): void
    {
        if ($ad->payment_status !== 'paid' || ! $ad->cf_order_id) {
            return;
        }
        $refundId = 'R-'.$ad->id.'-'.Str::upper(Str::random(4));
        $ok = rescue(fn () => self::cfHttp()->post('/orders/'.$ad->cf_order_id.'/refunds', [
            'refund_amount' => round($ad->amount / 100, 2),
            'refund_id' => $refundId,
            'refund_note' => Str::limit('Promotion not approved: '.$note, 100, ''),
        ])->successful(), false);
        $ad->forceFill($ok
            ? ['payment_status' => 'refunded', 'refund_id' => $refundId, 'refunded_at' => now()]
            : ['payment_status' => 'refund_failed'])->save();
    }

    /** Admin pressed "Try refund again". */
    public static function retryRefund(Ad $ad): Ad
    {
        if ($ad->payment_status === 'refund_failed') {
            $ad->forceFill(['payment_status' => 'paid'])->save();
            self::refund($ad, (string) $ad->review_note);
        }

        return $ad->fresh();
    }

    /** A view: counts toward today's share and ends the promotion once its views are used. */
    public static function countView(Ad $ad): void
    {
        $today = now('Asia/Kolkata')->toDateString();
        DB::transaction(function () use ($ad, $today) {
            $a = Ad::whereKey($ad->id)->lockForUpdate()->first();
            $dayCount = $a->day_date?->toDateString() === $today ? $a->day_impressions + 1 : 1;
            $a->forceFill(['impressions' => $a->impressions + 1, 'day_impressions' => $dayCount, 'day_date' => $today])->save();
        });
    }

    /** Shown to the viewer right now? Daily share and audience. */
    public static function servesTo(Ad $ad, ?string $viewerState): bool
    {
        if ($ad->owner_id === null) {
            return true;
        }
        if ($ad->review_status !== 'approved' || $ad->kind === 'tag') {
            return false;
        }
        if ($ad->audience_states && ! in_array($viewerState, $ad->audience_states, true)) {
            return false;
        }
        $today = now('Asia/Kolkata')->toDateString();
        if ($ad->daily_cap && $ad->day_date?->toDateString() === $today && $ad->day_impressions >= $ad->daily_cap) {
            return false;
        }

        return true;
    }

    /** The paid profile tag showing on this person's profile right now, if any. */
    public static function activeTag(?int $userId): ?string
    {
        if (! $userId) {
            return null;
        }

        return Ad::live()->where('kind', 'tag')->where('subject_user_id', $userId)->orderByDesc('id')->value('tag_text');
    }
}
