<?php

namespace App\Services\Sms;

use App\Services\SignInSettings;
use Illuminate\Support\Facades\Http;
use RuntimeException;

/**
 * Sends OTPs through SMS Alert (smsalert.co.in): GET /api/push.json?apikey&sender&mobileno&text.
 * The text must match a DLT-approved template word for word; {otp} is replaced with the code.
 */
class SmsAlertSender implements SmsSender
{
    public function __construct(private ?string $key = null, private ?string $sender = null, private ?string $text = null) {}

    public function sendOtp(string $mobile, string $code): void
    {
        $saved = SignInSettings::smsAlert();
        $key = $this->key ?? $saved['api_key'];
        $sender = $this->sender ?? $saved['sender'];
        $text = $this->text ?? $saved['text'];

        if (! $key || ! $sender || ! $text || ! str_contains($text, '{otp}')) {
            throw new RuntimeException('SMS Alert needs the API key, sender ID and the approved message with {otp}.');
        }

        $response = Http::timeout(10)->get('https://www.smsalert.co.in/api/push.json', [
            'apikey' => $key,
            'sender' => $sender,
            // Indian numbers, 10 digits.
            'mobileno' => substr(preg_replace('/\D/', '', $mobile), -10),
            'text' => str_replace('{otp}', $code, $text),
        ]);

        if ($response->json('status') !== 'success') {
            $why = $response->json('description');
            throw new RuntimeException(is_string($why) && $why !== '' ? $why : 'SMS Alert refused the message (HTTP '.$response->status().').');
        }
    }
}
