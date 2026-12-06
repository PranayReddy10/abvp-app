<?php

namespace App\Services;

use App\Models\Setting;
use App\Models\User;
use App\Support\Mobile;

/**
 * Settings → Sign-in → Two-step sign-in for admins. When on, anyone holding an admin role who
 * signs in to the admin panel with a password, Google or Apple also types a 6-digit code sent
 * by SMS or email. Sign-in with an SMS code already proves the phone, so it needs no second code.
 */
class AdminTwoStep
{
    /** Ways of signing in that are only "something you know / an account": they need the code. */
    public const NEEDS_CODE = ['password', 'google', 'apple'];

    /** Token ability that admin routes require while two-step is on. */
    public const ABILITY = 'admin';

    public static function enabled(): bool
    {
        return rescue(fn () => Setting::value('security.admin_two_step', '0') === '1', false, false);
    }

    public static function appliesTo(User $user): bool
    {
        return self::enabled() && $user->roleAssignments()->exists();
    }

    /** @return string[] sms and/or email, the ways a code can reach this person now */
    public static function channels(User $user): array
    {
        return array_values(array_filter([
            SignInSettings::smsReady() && $user->mobile ? 'sms' : null,
            SignInSettings::mailReady() && $user->email ? 'email' : null,
        ]));
    }

    /** Sends the code; returns where it went (masked). */
    public static function send(User $user, string $via): string
    {
        $otp = app(OtpService::class);
        if ($via === 'email') {
            $otp->sendByEmail($user->mobile, $user->email, $user->name ?: 'Karyakarta', 'sign in to the ABVP Connect admin panel');

            return self::maskEmail($user->email);
        }
        $otp->send($user->mobile, force: true);

        return Mobile::mask($user->mobile);
    }

    public static function maskEmail(string $email): string
    {
        [$name, $domain] = array_pad(explode('@', $email, 2), 2, '');

        return mb_substr($name, 0, 2).str_repeat('•', max(1, mb_strlen($name) - 2)).'@'.$domain;
    }
}
