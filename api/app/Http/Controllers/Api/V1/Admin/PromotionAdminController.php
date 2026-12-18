<?php

namespace App\Http\Controllers\Api\V1\Admin;

use App\Http\Controllers\Api\V1\PromotionController;
use App\Http\Controllers\Controller;
use App\Models\Ad;
use App\Models\Setting;
use App\Services\Promotions;
use Illuminate\Http\Request;
use Illuminate\Validation\Rule;

/** Admin → Promotions: check paid promotions before they go live, set prices and Cashfree keys. */
class PromotionAdminController extends Controller
{
    public function index(Request $request)
    {
        $this->authorizeIn('settings.manage');
        $filter = $request->input('status', 'in_review');
        $q = Ad::whereNotNull('owner_id')->with('owner.profile', 'post.author.profile', 'subject.profile')->orderByDesc('id');
        match ($filter) {
            'in_review' => $q->where('review_status', 'in_review'),
            'live' => $q->where('review_status', 'approved'),
            'rejected' => $q->where('review_status', 'rejected'),
            'unpaid' => $q->where('review_status', 'unpaid'),
            default => null,
        };
        $s = Promotions::settings();

        return $this->ok([
            'settings' => $s,
            'counts' => [
                'in_review' => Ad::where('review_status', 'in_review')->count(),
                'live' => Ad::whereNotNull('owner_id')->where('review_status', 'approved')->count(),
                'refund_failed' => Ad::where('payment_status', 'refund_failed')->count(),
                'earned_rupees' => round(Ad::whereNotNull('owner_id')->where('payment_status', 'paid')->sum('amount') / 100, 2),
            ],
            'promotions' => $q->limit(200)->get()->map(fn (Ad $a) => PromotionController::row($a) + [
                'owner' => [
                    'name' => $a->owner?->profile?->full_name ?: $a->owner?->name,
                    'member_id' => $a->owner?->profile?->member_id,
                    'username' => $a->owner?->profile?->username,
                ],
                'cf_order_id' => $a->cf_order_id,
            ])->values(),
        ]);
    }

    public function approve(Request $request, Ad $ad)
    {
        $this->authorizeIn('settings.manage');

        return $this->ok(PromotionController::row(Promotions::approve($this->paid($ad), $request->user())));
    }

    public function reject(Request $request, Ad $ad)
    {
        $this->authorizeIn('settings.manage');
        $d = $request->validate(['reason' => ['required', 'string', 'min:5', 'max:300']]);

        return $this->ok(PromotionController::row(Promotions::reject($this->paid($ad), $request->user(), $d['reason'])));
    }

    public function retryRefund(Ad $ad)
    {
        $this->authorizeIn('settings.manage');

        return $this->ok(PromotionController::row(Promotions::retryRefund($this->paid($ad))));
    }

    /** Pause or resume an approved promotion (e.g. while looking into a complaint). */
    public function pause(Request $request, Ad $ad)
    {
        $this->authorizeIn('settings.manage');
        $d = $request->validate(['paused' => ['required', 'boolean']]);
        $ad = $this->paid($ad);
        if ($ad->review_status === 'approved') {
            $ad->forceFill(['is_active' => ! $d['paused']])->save();
        }

        return $this->ok(PromotionController::row($ad));
    }

    public function settings(Request $request)
    {
        $this->authorizeIn('settings.manage');
        $rules = [
            'enabled' => ['required', 'boolean'],
            'ios_button' => ['required', 'boolean'],
            'cf_mode' => ['required', Rule::in(['sandbox', 'production'])],
            'cf_app_id' => ['nullable', 'string', 'max:100'],
            'cf_secret' => ['nullable', 'string', 'max:200'],
            'remove_secret' => ['nullable', 'boolean'],
        ];
        foreach (array_keys(Promotions::KINDS) as $k) {
            $rules["kinds.$k.enabled"] = ['required', 'boolean'];
            $rules["kinds.$k.cpm"] = ['required', 'integer', 'min:0', 'max:100000'];
            $rules["kinds.$k.min_per_day"] = ['required', 'integer', 'min:1', 'max:100000'];
        }
        $d = $request->validate($rules);
        $values = [
            'promo.enabled' => $d['enabled'] ? '1' : '0',
            'promo.ios_button' => $d['ios_button'] ? '1' : '0',
            'promo.cf_mode' => $d['cf_mode'],
            'promo.cf_app_id' => $d['cf_app_id'] ?? null,
        ];
        foreach (array_keys(Promotions::KINDS) as $k) {
            $values["promo.$k.enabled"] = $d['kinds'][$k]['enabled'] ? '1' : '0';
            $values["promo.$k.cpm"] = (string) ($k === 'tag' ? 0 : $d['kinds'][$k]['cpm']);
            $values["promo.$k.min_day"] = (string) $d['kinds'][$k]['min_per_day'];
        }
        // The secret is never sent back; leave it as it is unless a new one is typed or it is removed.
        if (! empty($d['cf_secret'])) {
            $values['promo.cf_secret'] = $d['cf_secret'];
        } elseif (! empty($d['remove_secret'])) {
            $values['promo.cf_secret'] = null;
        }
        Setting::putMany($values, $request->user()->id);

        return $this->ok(Promotions::settings());
    }

    private function paid(Ad $ad): Ad
    {
        abort_if($ad->owner_id === null, 404);

        return $ad;
    }
}
