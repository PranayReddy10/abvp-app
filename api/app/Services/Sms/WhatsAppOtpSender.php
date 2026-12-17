<?php

namespace App\Services\Sms;

use App\Services\SignInSettings;
use Illuminate\Support\Facades\Http;
use RuntimeException;

/**
 * Sends sign-in codes on WhatsApp through Meta's WhatsApp Cloud API, with an approved
 * "Authentication" template that has a Copy code button. If WhatsApp fails and an SMS
 * service is set up, the code goes by SMS instead.
 */
class WhatsAppOtpSender implements SmsSender
{
    public function __construct(private ?SmsSender $fallback = null) {}

    public function sendOtp(string $mobile, string $code): void
    {
        try {
            self::send($mobile, $code);
        } catch (\Throwable $e) {
            if (! $this->fallback) {
                throw $e;
            }
            report($e);
            $this->fallback->sendOtp($mobile, $code);
        }
    }

    /** One template message: the code in the body and in the Copy code button. */
    public static function send(string $mobile, string $code, ?array $cfg = null): void
    {
        $c = $cfg ?? SignInSettings::whatsapp();
        if (! $c['phone_number_id'] || ! $c['token'] || ! $c['template']) {
            throw new RuntimeException('WhatsApp needs the phone number ID, the access token and the template name.');
        }
        $to = preg_replace('/\D/', '', $mobile);
        if (strlen($to) === 10) {
            $to = '91'.$to;
        }

        $response = Http::timeout(10)->withToken($c['token'])->acceptJson()
            ->post('https://graph.facebook.com/'.SignInSettings::WHATSAPP_API_VERSION.'/'.rawurlencode($c['phone_number_id']).'/messages', [
                'messaging_product' => 'whatsapp',
                'recipient_type' => 'individual',
                'to' => $to,
                'type' => 'template',
                'template' => [
                    'name' => $c['template'],
                    'language' => ['code' => $c['language'] ?: 'en'],
                    'components' => [
                        ['type' => 'body', 'parameters' => [['type' => 'text', 'text' => $code]]],
                        ['type' => 'button', 'sub_type' => 'url', 'index' => '0', 'parameters' => [['type' => 'text', 'text' => $code]]],
                    ],
                ],
            ]);

        if (! $response->successful() || ! $response->json('messages.0.id')) {
            $err = $response->json('error.error_data.details') ?: $response->json('error.message') ?: 'HTTP '.$response->status();
            throw new RuntimeException('WhatsApp refused the message: '.$err);
        }
    }
}
