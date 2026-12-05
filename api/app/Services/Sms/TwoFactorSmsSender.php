<?php

namespace App\Services\Sms;

use App\Services\SignInSettings;
use Illuminate\Support\Facades\Http;
use RuntimeException;

/**
 * Sends OTPs through 2Factor.in (custom OTP): GET /API/V1/{key}/SMS/{mobile}/{otp}/{template}.
 * The template name is required: without an approved OTP SMS template 2Factor delivers the
 * code as a voice call, so we never send without one.
 */
class TwoFactorSmsSender implements SmsSender
{
    public function __construct(private ?string $key = null, private ?string $template = null) {}

    public function sendOtp(string $mobile, string $code): void
    {
        $saved = SignInSettings::twoFactor();
        $key = $this->key ?? $saved['api_key'];
        $template = $this->template ?? $saved['template'];

        if (! $key || ! $template) {
            throw new RuntimeException('2Factor needs the API key and the OTP SMS template name (without a template it calls instead of texting).');
        }
        $digits = preg_replace('/\D/', '', $mobile);
        $url = 'https://2factor.in/API/V1/'.rawurlencode($key).'/SMS/'.$digits.'/'.$code
            .'/'.rawurlencode($template);

        $response = Http::timeout(10)->get($url);
        if ($response->json('Status') !== 'Success') {
            throw new RuntimeException((string) ($response->json('Details') ?: '2Factor refused the message (HTTP '.$response->status().').'));
        }
    }
}
