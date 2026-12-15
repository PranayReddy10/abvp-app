<?php

namespace App\Http\Controllers\Api\V1;

use App\Http\Controllers\Controller;
use App\Services\OtpService;
use App\Services\SignInSettings;
use App\Support\ApiException;
use App\Support\Mobile;
use Illuminate\Http\Request;

/**
 * Edit profile → "Verify" next to the mobile number and the email: a 6-digit code by SMS or email,
 * typed right there. Only while Settings → Sign-in → "Verify mobile and email in the profile" is on.
 */
class ContactVerifyController extends Controller
{
    public function __construct(private OtpService $otp) {}

    public function send(Request $request)
    {
        $type = $request->validate(['type' => ['required', 'in:mobile,email']])['type'];
        $user = $this->ready($request);

        if ($type === 'mobile') {
            if ($user->mobile_verified_at) {
                throw new ApiException('ALREADY_VERIFIED', 'Your mobile number is already verified.', 409);
            }
            if (! SignInSettings::smsReady()) {
                throw new ApiException('SMS_UNAVAILABLE', 'SMS codes are not set up yet. Try again later.', 503);
            }
            $this->otp->send($user->mobile, force: true);

            return $this->ok(['type' => 'mobile', 'to' => Mobile::mask($user->mobile), 'resend_after' => 30]);
        }

        if (! $user->email) {
            throw new ApiException('EMAIL_REQUIRED', 'Add your email address first, then verify it.', 422);
        }
        if ($user->email_verified_at) {
            throw new ApiException('ALREADY_VERIFIED', 'Your email is already verified.', 409);
        }
        if (! SignInSettings::mailReady()) {
            throw new ApiException('EMAIL_UNAVAILABLE', 'Email codes are not set up yet. Try again later.', 503);
        }
        $this->otp->sendByEmail($user->mobile, $user->email, $user->profile?->full_name ?: ($user->name ?: 'friend'), 'verify your email');

        return $this->ok(['type' => 'email', 'to' => AuthController::maskEmail($user->email), 'resend_after' => 30]);
    }

    public function confirm(Request $request)
    {
        $data = $request->validate([
            'type' => ['required', 'in:mobile,email'],
            'code' => ['required', 'digits:'.config('abvp.otp.length')],
        ]);
        $user = $this->ready($request);
        if ($data['type'] === 'email' && ! $user->email) {
            throw new ApiException('EMAIL_REQUIRED', 'Add your email address first, then verify it.', 422);
        }
        $this->otp->verify($user->mobile, $data['code'], force: true);
        $user->forceFill([$data['type'] === 'mobile' ? 'mobile_verified_at' : 'email_verified_at' => now()])->save();

        return $this->ok(['type' => $data['type'], 'verified' => true]);
    }

    private function ready(Request $request)
    {
        if (! SignInSettings::verifyContacts()) {
            throw new ApiException('VERIFY_OFF', 'Verifying contact details is switched off.', 403);
        }
        $user = $request->user();
        if (! $user->mobile) {
            throw new ApiException('MOBILE_REQUIRED', 'Add your mobile number first.', 422);
        }

        return $user;
    }
}
