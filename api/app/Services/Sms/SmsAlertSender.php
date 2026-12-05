<?php

namespace App\Services\Sms;

use App\Services\SignInSettings;
use Illuminate\Support\Facades\Http;
use RuntimeException;

/**
 * Sends OTPs through SMS Alert (smsalert.co.in): POST /api/push.json as JSON {apikey, sender,
 * mobileno, text}, as in their official PHP SDK. Sender ID and message are optional: without a
 * sender SMS Alert's demo sender CVDEMO is used, without a message DEFAULT_TEXT. With DLT
 * registration they must match the approved header and template.
 */
class SmsAlertSender implements SmsSender
{
    public const DEFAULT_SENDER = 'CVDEMO';

    public const DEFAULT_TEXT = '{otp} is your ABVP Connect verification code. Do not share it with anyone.';

    public function __construct(private ?string $key = null, private ?string $sender = null, private ?string $text = null) {}

    public function sendOtp(string $mobile, string $code): void
    {
        $saved = SignInSettings::smsAlert();
        $key = $this->key ?? $saved['api_key'];
        $sender = $this->sender ?? $saved['sender'];
        $text = $this->text ?? $saved['text'];
        if (! $text || ! str_contains($text, '{otp}')) {
            $text = self::DEFAULT_TEXT;
        }

        if (! $key) {
            throw new RuntimeException('SMS Alert needs the API key.');
        }

        $response = Http::timeout(10)->asJson()->post('https://www.smsalert.co.in/api/push.json', [
            'apikey' => $key,
            'sender' => $sender ?: self::DEFAULT_SENDER,
            // Indian numbers, 10 digits (as in SMS Alert's samples).
            'mobileno' => substr(preg_replace('/\D/', '', $mobile), -10),
            'text' => str_replace('{otp}', $code, $text),
        ]);

        if ($response->json('status') !== 'success') {
            $why = $response->json('description');
            throw new RuntimeException(is_string($why) && $why !== '' ? $why : 'SMS Alert refused the message (HTTP '.$response->status().').');
        }
    }
}
