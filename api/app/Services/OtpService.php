<?php

namespace App\Services;

use App\Models\OtpCode;
use App\Services\Sms\SmsSender;
use App\Support\ApiException;
use Illuminate\Support\Facades\Hash;

class OtpService
{
    public function __construct(private SmsSender $sms) {}

    /** $force: also when sign-in with a code is switched off (used for "Forgot password"). */
    public function send(string $mobile, bool $force = false): void
    {
        $force || $this->ensureEnabled();
        $code = $this->store($mobile);

        try {
            $this->sms->sendOtp($mobile, $code);
        } catch (\Throwable $e) {
            report($e);
            throw new ApiException('SMS_FAILED', (SignInSettings::otpChannel() === 'whatsapp' ? 'The WhatsApp message' : 'The SMS').' could not be sent just now. Try again in a minute, or sign in with your password.', 503);
        }
    }

    /** "Forgot password" by email: the code belongs to the account's mobile, but is emailed. */
    public function sendByEmail(string $mobile, string $email, string $name, string $purpose = 'reset your password'): void
    {
        $code = $this->store($mobile);
        try {
            \Illuminate\Support\Facades\Mail::send(
                ['html' => 'emails.code', 'text' => 'emails.code_text'],
                ['name' => $name, 'code' => $code, 'purpose' => $purpose, 'minutes' => (int) config('abvp.otp.ttl_minutes')],
                fn ($m) => $m->to($email)->subject("{$code} is your ABVP Connect code"),
            );
        } catch (\Throwable $e) {
            report($e);
            throw new ApiException('EMAIL_FAILED', 'The email could not be sent just now. Try again in a minute.', 503);
        }
    }

    private function store(string $mobile): string
    {
        $code = $this->generate();
        OtpCode::where('mobile', $mobile)->whereNull('consumed_at')->update(['consumed_at' => now()]);
        OtpCode::create([
            'mobile' => $mobile,
            'code_hash' => Hash::make($code),
            'expires_at' => now()->addMinutes(config('abvp.otp.ttl_minutes')),
        ]);

        return $code;
    }

    /** Consumes the code on success; throws with a clear reason otherwise. */
    public function verify(string $mobile, string $code, bool $force = false): void
    {
        $force || $this->ensureEnabled();
        $otp = OtpCode::where('mobile', $mobile)
            ->whereNull('consumed_at')
            ->latest('id')
            ->first();

        if (! $otp || $otp->expires_at->isPast()) {
            throw new ApiException('OTP_EXPIRED', 'This code has expired. Request a new one.');
        }

        if ($otp->attempts >= config('abvp.otp.max_attempts')) {
            throw new ApiException('OTP_TOO_MANY_ATTEMPTS', 'Too many wrong attempts. Request a new code.', 429);
        }

        if (! Hash::check($code, $otp->code_hash)) {
            $otp->increment('attempts');
            throw new ApiException('OTP_INVALID', 'That code is not correct. Check the SMS and try again.');
        }

        $otp->update(['consumed_at' => now()]);
    }

    private function ensureEnabled(): void
    {
        if (! SignInSettings::otpEnabled()) {
            throw new ApiException('OTP_DISABLED', 'Sign-in with a code on your mobile is switched off for now. Use your password or Google.', 403);
        }
    }

    private function generate(): string
    {
        $fixed = config('abvp.otp.fixed_code');

        if ($fixed && app()->environment(['local', 'testing'])) {
            return (string) $fixed;
        }

        $length = config('abvp.otp.length');

        return str_pad((string) random_int(0, 10 ** $length - 1), $length, '0', STR_PAD_LEFT);
    }
}
