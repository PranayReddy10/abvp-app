<?php

namespace App\Services;

use App\Models\Setting;

/**
 * How people sign in, as set by a super admin in the admin panel (Settings → Sign-in).
 * Values saved there win over .env (SMS_DRIVER, MSG91_*), which stays the fallback.
 */
class SignInSettings
{
    public const DRIVERS = ['msg91', 'twofactor', 'smsalert', 'log'];

    public static function otpEnabled(): bool
    {
        return rescue(fn () => Setting::value('auth.otp_enabled', '1') !== '0', true, false);
    }

    /** Settings → Sign-in: "Forgot password" on the sign-in screens (on unless switched off). */
    public static function forgotEnabled(): bool
    {
        return rescue(fn () => Setting::value('auth.forgot_enabled', '1') !== '0', true, false);
    }

    /** Settings → Sign-in: members verify their mobile and email in Edit profile with a code (off unless switched on). */
    public static function verifyContacts(): bool
    {
        return rescue(fn () => Setting::value('auth.verify_contacts', '0') === '1', false, false);
    }

    /** Admin switch: new accounts confirm their mobile with an SMS code (Settings → Sign-in). */
    public static function verifySignupSetting(): bool
    {
        return rescue(fn () => Setting::value('auth.verify_signup', '0') === '1', false, false);
    }

    /**
     * Does sign-up need an SMS code? Always when sign-in by code is on; otherwise when the
     * "verify mobile at sign-up" switch is on and SMS can actually be sent.
     */
    public static function signupNeedsCode(): bool
    {
        return self::otpEnabled() || (self::verifySignupSetting() && self::smsReady());
    }

    public static function smsDriver(): string
    {
        $saved = rescue(fn () => Setting::value('sms.driver'), null, false);

        $env = config('abvp.sms.driver');

        return in_array($saved, self::DRIVERS, true) ? $saved : (in_array($env, ['msg91', 'twofactor', 'smsalert'], true) ? $env : 'log');
    }

    /** @return array{api_key: ?string, sender: ?string, text: ?string} */
    public static function smsAlert(): array
    {
        $s = rescue(fn () => Setting::allValues(), [], false);

        return [
            'api_key' => ($s['sms.smsalert_key_secret'] ?? null) ?: config('abvp.sms.smsalert.api_key'),
            'sender' => ($s['sms.smsalert_sender'] ?? null) ?: config('abvp.sms.smsalert.sender'),
            'text' => ($s['sms.smsalert_text'] ?? null) ?: config('abvp.sms.smsalert.text'),
        ];
    }

    /** @return array{api_key: ?string, template: ?string} */
    public static function twoFactor(): array
    {
        $s = rescue(fn () => Setting::allValues(), [], false);

        return [
            'api_key' => ($s['sms.twofactor_key_secret'] ?? null) ?: config('abvp.sms.twofactor.api_key'),
            'template' => ($s['sms.twofactor_template'] ?? null) ?: config('abvp.sms.twofactor.template'),
        ];
    }

    /** @return array{auth_key: ?string, template_id: ?string} */
    public static function msg91(): array
    {
        $s = rescue(fn () => Setting::allValues(), [], false);

        return [
            'auth_key' => ($s['sms.msg91_key_secret'] ?? null) ?: config('abvp.sms.msg91.auth_key'),
            'template_id' => ($s['sms.msg91_template'] ?? null) ?: config('abvp.sms.msg91.otp_template_id'),
        ];
    }

    /** Settings → Membership: when off (the default), an application is approved as soon as it is sent. */
    public static function membershipNeedsApproval(): bool
    {
        return rescue(fn () => Setting::value('membership.needs_approval', '0') === '1', false, false);
    }

    /** Settings → Sign-in → Google: the Web client ID (website, admin panel and Android app). */
    public static function googleWebClientId(): ?string
    {
        $saved = rescue(fn () => Setting::value('google.web_client_id'), null, false);
        if ($saved) {
            return $saved;
        }
        // .env fallback: the first ID in GOOGLE_CLIENT_IDS is the web client.
        $env = array_values(array_filter(array_map('trim', explode(',', (string) config('services.google.client_ids')))));

        return $env[0] ?? null;
    }

    /** The iOS client ID (only for the iPhone app). */
    public static function googleIosClientId(): ?string
    {
        return rescue(fn () => Setting::value('google.ios_client_id'), null, false) ?: null;
    }

    /** Every OAuth client ID a Google ID token may be issued to. */
    public static function googleClientIds(): array
    {
        $env = array_filter(array_map('trim', explode(',', (string) config('services.google.client_ids'))));

        return array_values(array_unique(array_filter([...$env, self::googleWebClientId(), self::googleIosClientId()])));
    }

    public static function googleEnabled(): bool
    {
        return self::googleClientIds() !== [];
    }

    /** Codes really reach phones (MSG91 or 2Factor), so "Forgot password" can send one by SMS. */
    /** A code can be sent to a mobile number: by SMS, or on WhatsApp when that is switched on. */
    public static function smsReady(): bool
    {
        return self::smsDriver() !== 'log' || self::whatsappReady() || app()->environment(['local', 'testing']);
    }

    public const WHATSAPP_API_VERSION = 'v21.0';

    /** @return array{enabled: bool, phone_number_id: ?string, token: ?string, template: ?string, language: string, waba_id: ?string, app_secret: ?string, webhook_token: ?string} */
    public static function whatsapp(): array
    {
        $s = rescue(fn () => Setting::allValues(), [], false);

        return [
            'enabled' => ($s['whatsapp.enabled'] ?? '0') === '1',
            'phone_number_id' => ($s['whatsapp.phone_number_id'] ?? null) ?: null,
            'token' => ($s['whatsapp.token_secret'] ?? null) ?: null,
            'template' => ($s['whatsapp.template'] ?? null) ?: null,
            'language' => ($s['whatsapp.language'] ?? null) ?: 'en',
            // For WhatsApp messages (announcements): the account whose templates are listed,
            // and the webhook that brings back delivered / read / failed.
            'waba_id' => ($s['whatsapp.waba_id'] ?? null) ?: null,
            'app_secret' => ($s['whatsapp.app_secret_secret'] ?? null) ?: null,
            'webhook_token' => ($s['whatsapp.webhook_token_secret'] ?? null) ?: null,
        ];
    }

    /** WhatsApp messages can be sent: the number, token and business account ID are filled in (codes need not be on). */
    public static function whatsappMessagingReady(): bool
    {
        $w = self::whatsapp();

        return $w['phone_number_id'] && $w['token'] && $w['waba_id'];
    }

    /** Settings → Sign-in → WhatsApp: switched on and filled in, so codes go on WhatsApp. */
    public static function whatsappReady(): bool
    {
        $w = self::whatsapp();

        return $w['enabled'] && $w['phone_number_id'] && $w['token'] && $w['template'];
    }

    /** Where a code for a mobile number goes: 'whatsapp' or 'sms'. */
    public static function otpChannel(): string
    {
        return self::whatsappReady() ? 'whatsapp' : 'sms';
    }

    /** Email is set up (Settings → Email, or MAIL_MAILER in .env), so a reset code can be emailed. */
    public static function mailReady(): bool
    {
        return MailSettings::configured() || ! in_array(config('mail.default'), ['log', 'array', null], true) || app()->environment('testing');
    }

    /** Settings → Sign-in → Apple: shown on iPhones only, when switched on. */
    public static function appleEnabled(): bool
    {
        return rescue(fn () => Setting::value('apple.enabled', '0') === '1', false, false) && self::appleClientIds() !== [];
    }

    /** The iPhone app's bundle ID (the "aud" Apple puts in its sign-in token). */
    public static function appleBundleId(): ?string
    {
        return rescue(fn () => Setting::value('apple.bundle_id'), null, false) ?: (config('services.apple.bundle_id') ?: null);
    }

    /** @return string[] */
    public static function appleClientIds(): array
    {
        return array_values(array_filter([self::appleBundleId()]));
    }
}
