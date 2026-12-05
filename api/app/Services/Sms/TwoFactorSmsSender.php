<?php

namespace App\Services\Sms;

use App\Services\SignInSettings;
use Illuminate\Support\Facades\Http;
use RuntimeException;

/**
 * Sends OTPs through 2Factor.in (custom OTP): GET /API/V1/{key}/SMS/{mobile}/{otp}/{template}.
 * The template name is optional; with none 2Factor uses its default DLT-approved OTP template.
 */
class TwoFactorSmsSender implements SmsSender
{
    public function __construct(private ?string $key = null, private ?string $template = null) {}

    public function sendOtp(string $mobile, string $code): void
    {
        $saved = SignInSettings::twoFactor();
        $key = $this->key ?? $saved['api_key'];
        $template = $this->template ?? $saved['template'];

        if (! $key) {
            throw new RuntimeException('2Factor is not configured.');
        }
        $digits = preg_replace('/\D/', '', $mobile);
        $url = 'https://2factor.in/API/V1/'.rawurlencode($key).'/SMS/'.$digits.'/'.$code
            .($template ? '/'.rawurlencode($template) : '');

        $response = Http::timeout(10)->get($url);
        if ($response->json('Status') !== 'Success') {
            throw new RuntimeException((string) ($response->json('Details') ?: '2Factor refused the message (HTTP '.$response->status().').'));
        }
    }
}
