<?php

namespace App\Http\Controllers\Api\V1\Admin;

use App\Http\Controllers\Controller;
use App\Models\Setting;
use App\Services\SignInSettings;
use App\Services\Sms\WhatsAppOtpSender;
use App\Support\ApiException;
use App\Support\Mobile;
use Illuminate\Http\Request;
use Illuminate\Support\Str;

/** Settings → Sign-in & members → WhatsApp codes (Meta WhatsApp Cloud API). */
class WhatsAppSettingsController extends Controller
{
    public function show()
    {
        $this->authorizeIn('settings.manage');

        return $this->ok($this->state());
    }

    public function update(Request $request)
    {
        $this->authorizeIn('settings.manage');
        $d = $request->validate([
            'enabled' => ['required', 'boolean'],
            'phone_number_id' => ['nullable', 'regex:/^\d{6,25}$/'],
            'token' => ['nullable', 'string', 'min:20', 'max:600'],
            'remove_token' => ['nullable', 'boolean'],
            'template' => ['nullable', 'regex:/^[a-z0-9_]{1,512}$/'],
            'language' => ['nullable', 'regex:/^[a-z]{2,3}(_[A-Z]{2})?$/'],
            'waba_id' => ['nullable', 'regex:/^\d{6,25}$/'],
            'app_secret' => ['nullable', 'regex:/^[a-f0-9]{32}$/'],
            'remove_app_secret' => ['nullable', 'boolean'],
        ], [
            'waba_id.regex' => 'The WhatsApp Business Account ID is the long number from WhatsApp Manager (digits only).',
            'app_secret.regex' => 'The app secret is the 32-letter code under App settings → Basic in your Meta app.',
            'phone_number_id.regex' => 'The phone number ID is the long number from Meta (digits only), not the phone number itself.',
            'template.regex' => 'Template names use small letters, digits and _ only, exactly as in Meta.',
            'language.regex' => 'Use the template language code from Meta, for example en or en_US.',
        ]);

        $values = [
            'whatsapp.phone_number_id' => trim((string) ($d['phone_number_id'] ?? '')) ?: null,
            'whatsapp.template' => trim((string) ($d['template'] ?? '')) ?: null,
            'whatsapp.language' => trim((string) ($d['language'] ?? '')) ?: 'en',
        ];
        if ($request->has('waba_id')) {
            $values['whatsapp.waba_id'] = trim((string) ($d['waba_id'] ?? '')) ?: null;
        }
        if (! empty($d['app_secret'])) {
            $values['whatsapp.app_secret_secret'] = $d['app_secret'];
        } elseif (! empty($d['remove_app_secret'])) {
            $values['whatsapp.app_secret_secret'] = null;
        }
        // The webhook's verify token: made once, shown to the admin to paste in the Meta app.
        if (! SignInSettings::whatsapp()['webhook_token']) {
            $values['whatsapp.webhook_token_secret'] = Str::random(32);
        }
        if (! empty($d['token'])) {
            $values['whatsapp.token_secret'] = trim($d['token']);
        } elseif (! empty($d['remove_token'])) {
            $values['whatsapp.token_secret'] = null;
        }
        $hasToken = array_key_exists('whatsapp.token_secret', $values) ? (bool) $values['whatsapp.token_secret'] : (bool) SignInSettings::whatsapp()['token'];
        if ($d['enabled'] && (! $values['whatsapp.phone_number_id'] || ! $values['whatsapp.template'] || ! $hasToken)) {
            throw new ApiException('WHATSAPP_INCOMPLETE', 'Fill in the phone number ID, access token and template name before switching WhatsApp codes on.', 422);
        }
        $values['whatsapp.enabled'] = $d['enabled'] ? '1' : '0';
        Setting::putMany($values);

        return $this->ok($this->state());
    }

    /** Sends a real code (123456) to the number given, with the saved or typed details. */
    public function test(Request $request)
    {
        $this->authorizeIn('settings.manage');
        $d = $request->validate([
            'mobile' => ['required', 'string', 'max:20'],
            'phone_number_id' => ['nullable', 'regex:/^\d{6,25}$/'],
            'token' => ['nullable', 'string', 'min:20', 'max:600'],
            'template' => ['nullable', 'regex:/^[a-z0-9_]{1,512}$/'],
            'language' => ['nullable', 'regex:/^[a-z]{2,3}(_[A-Z]{2})?$/'],
        ]);
        $mobile = Mobile::normalize($d['mobile']) ?? throw new ApiException('BAD_MOBILE', 'Type a 10-digit mobile number.', 422);
        $saved = SignInSettings::whatsapp();
        $cfg = [
            'phone_number_id' => ($d['phone_number_id'] ?? null) ?: $saved['phone_number_id'],
            'token' => ($d['token'] ?? null) ?: $saved['token'],
            'template' => ($d['template'] ?? null) ?: $saved['template'],
            'language' => ($d['language'] ?? null) ?: $saved['language'],
        ];
        try {
            WhatsAppOtpSender::send($mobile, '123456', $cfg);
        } catch (\Throwable $e) {
            throw new ApiException('WHATSAPP_FAILED', str($e->getMessage())->limit(300)->toString(), 422);
        }

        return $this->ok(['message' => 'Sent. Code 123456 should arrive on WhatsApp at '.Mobile::mask($mobile).' in a few seconds.']);
    }

    private function state(): array
    {
        $w = SignInSettings::whatsapp();

        return [
            'enabled' => $w['enabled'],
            'ready' => SignInSettings::whatsappReady(),
            'phone_number_id' => $w['phone_number_id'],
            'token_set' => (bool) $w['token'],
            'template' => $w['template'],
            'language' => $w['language'],
            'sms_fallback' => SignInSettings::smsDriver() !== 'log',
            // WhatsApp messages (announcements)
            'waba_id' => $w['waba_id'],
            'messaging_ready' => SignInSettings::whatsappMessagingReady(),
            'app_secret_set' => (bool) $w['app_secret'],
            'webhook_url' => url('/api/v1/webhooks/whatsapp'),
            'webhook_token' => $w['webhook_token'],
        ];
    }
}
