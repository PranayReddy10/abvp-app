<?php

namespace App\Http\Controllers\Api\V1\Admin;

use App\Http\Controllers\Controller;
use App\Models\Setting;
use App\Services\SignInSettings;
use App\Services\Sms\Msg91SmsSender;
use App\Services\Sms\SmsAlertSender;
use App\Services\Sms\TwoFactorSmsSender;
use App\Support\ApiException;
use App\Support\Mobile;
use Illuminate\Http\Request;

/** Settings → Sign-in: mobile-code sign-in on/off and how codes are sent. Super admins only. */
class SignInSettingsController extends Controller
{
    public function show()
    {
        $this->authorizeIn('settings.manage');
        $msg = SignInSettings::msg91();
        $key = $msg['auth_key'];

        return $this->ok([
            'otp_enabled' => SignInSettings::otpEnabled(),
            'verify_signup' => SignInSettings::verifySignupSetting(),
            'sms_driver' => SignInSettings::smsDriver(),
            'msg91' => [
                'template_id' => $msg['template_id'],
                'key_hint' => $key ? substr($key, 0, 4).'…'.substr($key, -4) : null,
                'has_key' => (bool) $key,
            ],
            'twofactor' => (function () {
                $tf = SignInSettings::twoFactor();
                $k = $tf['api_key'];

                return ['template' => $tf['template'], 'key_hint' => $k ? substr($k, 0, 4).'…'.substr($k, -4) : null, 'has_key' => (bool) $k];
            })(),
            'google_enabled' => SignInSettings::googleEnabled(),
            'google_web_client_id' => SignInSettings::googleWebClientId(),
            'google_ios_client_id' => SignInSettings::googleIosClientId(),
            'apple_on' => rescue(fn () => Setting::value('apple.enabled', '0') === '1', false, false),
            'apple_enabled' => SignInSettings::appleEnabled(),
            'whatsapp' => ['enabled' => SignInSettings::whatsapp()['enabled'], 'ready' => SignInSettings::whatsappReady()],
            'apple_bundle_id' => SignInSettings::appleBundleId(),
            'password_reset' => ['sms' => SignInSettings::smsReady(), 'email' => SignInSettings::mailReady()],
            'smsalert' => (function () {
                $sa = SignInSettings::smsAlert();
                $k = $sa['api_key'];

                return ['sender' => $sa['sender'], 'text' => $sa['text'], 'key_hint' => $k ? substr($k, 0, 4).'…'.substr($k, -4) : null, 'has_key' => (bool) $k];
            })(),
            'membership_needs_approval' => SignInSettings::membershipNeedsApproval(),
            'admin_two_step' => \App\Services\AdminTwoStep::enabled(),
            'forgot_enabled' => SignInSettings::forgotEnabled(),
            'verify_contacts' => SignInSettings::verifyContacts(),
            'welcome_email' => \App\Services\EmailUpdates::welcomeEnabled(),
            'mail_ready' => SignInSettings::mailReady(),
            'mail_provider' => \App\Services\MailSettings::configured() ? (string) (\App\Models\Setting::value('mail.host', '') ?: 'SMTP') : null,
            'two_step_channels' => ['sms' => SignInSettings::smsReady(), 'email' => SignInSettings::mailReady()],
            'admins_with_password' => \App\Models\User::whereNotNull('password')
                ->whereHas('roleAssignments')->count(),
        ]);
    }

    public function update(Request $request)
    {
        $this->authorizeIn('settings.manage');
        $data = $request->validate([
            'otp_enabled' => ['sometimes', 'boolean'],
            'verify_signup' => ['sometimes', 'boolean'],
            'sms_driver' => ['sometimes', 'in:'.implode(',', SignInSettings::DRIVERS)],
            'msg91_key' => ['nullable', 'string', 'max:120'],
            'msg91_template' => ['nullable', 'string', 'max:60'],
            'twofactor_key' => ['nullable', 'string', 'max:120'],
            'twofactor_template' => ['sometimes', 'nullable', 'string', 'max:60'],
            'smsalert_key' => ['nullable', 'string', 'max:120'],
            'smsalert_sender' => ['sometimes', 'nullable', 'string', 'max:11'],
            'smsalert_text' => ['sometimes', 'nullable', 'string', 'max:300'],
            'membership_needs_approval' => ['sometimes', 'boolean'],
            'google_web_client_id' => ['sometimes', 'nullable', 'string', 'regex:/^[0-9]+-[a-z0-9]+\.apps\.googleusercontent\.com$/'],
            'google_ios_client_id' => ['sometimes', 'nullable', 'string', 'regex:/^[0-9]+-[a-z0-9]+\.apps\.googleusercontent\.com$/'],
            'apple_on' => ['sometimes', 'boolean'],
            'admin_two_step' => ['sometimes', 'boolean'],
            'forgot_enabled' => ['sometimes', 'boolean'],
            'verify_contacts' => ['sometimes', 'boolean'],
            'welcome_email' => ['sometimes', 'boolean'],
            // The iPhone app's bundle ID, e.g. org.abvpconnect.app
            'apple_bundle_id' => ['sometimes', 'nullable', 'string', 'max:155', 'regex:/^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$/'],
        ], [
            'apple_bundle_id.regex' => 'A bundle ID looks like org.abvpconnect.app.',
            'google_web_client_id.regex' => 'A client ID looks like 1234567890-abc123.apps.googleusercontent.com.',
            'google_ios_client_id.regex' => 'A client ID looks like 1234567890-abc123.apps.googleusercontent.com.',
        ]);
        $user = $request->user();
        $values = [];

        if (array_key_exists('otp_enabled', $data)) {
            // Turning codes off must not lock out the person doing it.
            if (! $data['otp_enabled'] && $user->password === null) {
                throw new ApiException('PASSWORD_FIRST', 'Set your own password under My account before switching off sign-in with a code, or you could lock yourself out.', 422);
            }
            $values['auth.otp_enabled'] = $data['otp_enabled'] ? '1' : '0';
        }
        foreach (['forgot_enabled' => 'auth.forgot_enabled', 'verify_contacts' => 'auth.verify_contacts', 'welcome_email' => 'email.welcome'] as $field => $key) {
            if (array_key_exists($field, $data)) {
                $values[$key] = $data[$field] ? '1' : '0';
            }
        }
        if (array_key_exists('verify_signup', $data)) {
            $values['auth.verify_signup'] = $data['verify_signup'] ? '1' : '0';
        }
        if (array_key_exists('sms_driver', $data)) {
            if ($data['sms_driver'] === 'msg91') {
                $key = ($data['msg91_key'] ?? null) ?: SignInSettings::msg91()['auth_key'];
                $template = ($data['msg91_template'] ?? null) ?: SignInSettings::msg91()['template_id'];
                if (! $key || ! $template) {
                    throw new ApiException('MSG91_INCOMPLETE', 'Enter the MSG91 auth key and the DLT-approved OTP template ID.', 422);
                }
            }
            if ($data['sms_driver'] === 'twofactor') {
                $tf = SignInSettings::twoFactor();
                $tpl = array_key_exists('twofactor_template', $data) ? trim((string) $data['twofactor_template']) : $tf['template'];
                if (! (($data['twofactor_key'] ?? null) ?: $tf['api_key']) || ! $tpl) {
                    throw new ApiException('TWOFACTOR_INCOMPLETE', 'Enter the 2Factor API key and the OTP SMS template name. Without a template 2Factor sends a voice call instead of an SMS.', 422);
                }
            }
            if ($data['sms_driver'] === 'smsalert') {
                $sa = SignInSettings::smsAlert();
                $pick = fn ($f, $k) => array_key_exists($f, $data) ? trim((string) $data[$f]) : $sa[$k];
                $text = $pick('smsalert_text', 'text');
                if (! (($data['smsalert_key'] ?? null) ?: $sa['api_key'])) {
                    throw new ApiException('SMSALERT_INCOMPLETE', 'Enter the SMS Alert API key.', 422);
                }
                if ($text && ! str_contains($text, '{otp}')) {
                    throw new ApiException('SMSALERT_TEXT', 'Put {otp} in the message where the code goes.', 422);
                }
            }
            $values['sms.driver'] = $data['sms_driver'];
        }
        if (! empty($data['msg91_key'])) {
            $values['sms.msg91_key_secret'] = trim($data['msg91_key']);
        }
        if (! empty($data['msg91_template'])) {
            $values['sms.msg91_template'] = trim($data['msg91_template']);
        }
        if (! empty($data['twofactor_key'])) {
            $values['sms.twofactor_key_secret'] = trim($data['twofactor_key']);
        }
        if (array_key_exists('twofactor_template', $data)) {
            $values['sms.twofactor_template'] = trim((string) $data['twofactor_template']) ?: null;
        }
        if (! empty($data['smsalert_key'])) {
            $values['sms.smsalert_key_secret'] = trim($data['smsalert_key']);
        }
        foreach (['smsalert_sender' => 'sms.smsalert_sender', 'smsalert_text' => 'sms.smsalert_text'] as $f => $k) {
            if (array_key_exists($f, $data)) {
                $values[$k] = trim((string) $data[$f]) ?: null;
            }
        }
        foreach (['google_web_client_id' => 'google.web_client_id', 'google_ios_client_id' => 'google.ios_client_id'] as $f => $k) {
            if (array_key_exists($f, $data)) {
                $values[$k] = trim((string) $data[$f]) ?: null;
            }
        }
        if (array_key_exists('apple_bundle_id', $data)) {
            $values['apple.bundle_id'] = trim((string) $data['apple_bundle_id']) ?: null;
        }
        if (array_key_exists('apple_on', $data)) {
            if ($data['apple_on'] && ! (($values['apple.bundle_id'] ?? null) ?: (array_key_exists('apple_bundle_id', $data) ? null : SignInSettings::appleBundleId()))) {
                throw new ApiException('APPLE_BUNDLE_ID', 'Enter the iPhone app\'s bundle ID before switching on Sign in with Apple.', 422);
            }
            $values['apple.enabled'] = $data['apple_on'] ? '1' : '0';
        }
        if (array_key_exists('admin_two_step', $data)) {
            if ($data['admin_two_step'] && ! SignInSettings::smsReady() && ! SignInSettings::mailReady()) {
                throw new ApiException('TWO_STEP_NO_CHANNEL', 'Set up SMS (MSG91, 2Factor or SMS Alert) or Email (SMTP) first, so the code can reach admins.', 422);
            }
            $values['security.admin_two_step'] = $data['admin_two_step'] ? '1' : '0';
        }
        if (array_key_exists('membership_needs_approval', $data)) {
            $values['membership.needs_approval'] = $data['membership_needs_approval'] ? '1' : '0';
        }

        Setting::putMany($values, $user->id);

        return $this->show();
    }

    /** Sends a real test code through MSG91 or 2Factor (with the saved or just-typed key) to check delivery. */
    public function testSms(Request $request)
    {
        $this->authorizeIn('settings.manage');
        $request->validate(['mobile' => ['required', 'string', 'max:20'], 'driver' => ['nullable', 'in:msg91,twofactor,smsalert'], 'smsalert_key' => ['nullable', 'string', 'max:120'], 'smsalert_sender' => ['nullable', 'string', 'max:11'], 'smsalert_text' => ['nullable', 'string', 'max:300'], 'msg91_key' => ['nullable', 'string', 'max:120'], 'msg91_template' => ['nullable', 'string', 'max:60'], 'twofactor_key' => ['nullable', 'string', 'max:120'], 'twofactor_template' => ['nullable', 'string', 'max:60']]);
        $mobile = Mobile::normalize($request->input('mobile')) ?? throw new ApiException('INVALID_MOBILE', 'Enter a valid 10-digit Indian mobile number.');
        if ($request->input('driver') === 'smsalert') {
            $saved = SignInSettings::smsAlert();
            $key = $request->input('smsalert_key') ?: $saved['api_key'];
            $sender = $request->input('smsalert_sender') ?: $saved['sender'];
            $text = $request->input('smsalert_text') ?: $saved['text'];
            if (! $key) {
                throw new ApiException('SMSALERT_INCOMPLETE', 'Enter the SMS Alert API key.', 422);
            }
            if ($text && ! str_contains($text, '{otp}')) {
                throw new ApiException('SMSALERT_TEXT', 'Put {otp} in the message where the code goes.', 422);
            }
            try {
                (new SmsAlertSender($key, $sender, $text))->sendOtp($mobile, (string) random_int(100000, 999999));
            } catch (\Throwable $e) {
                throw new ApiException('SMS_TEST_FAILED', 'SMS Alert did not accept the message: '.str($e->getMessage())->limit(160), 422);
            }

            return $this->ok(['message' => 'Test SMS sent to '.Mobile::mask($mobile).'. If it does not arrive in a minute, check the SMS Alert dashboard (delivery report) – without DLT registration some operators block SMS.']);
        }
        if ($request->input('driver') === 'twofactor') {
            $saved = SignInSettings::twoFactor();
            $key = $request->input('twofactor_key') ?: $saved['api_key'];
            $tpl = $request->input('twofactor_template') ?: $saved['template'];
            if (! $key || ! $tpl) {
                throw new ApiException('TWOFACTOR_INCOMPLETE', 'Enter the 2Factor API key and the OTP SMS template name. Without a template 2Factor sends a voice call instead of an SMS.', 422);
            }
            try {
                (new TwoFactorSmsSender($key, $tpl))->sendOtp($mobile, (string) random_int(100000, 999999));
            } catch (\Throwable $e) {
                throw new ApiException('SMS_TEST_FAILED', '2Factor did not accept the message: '.str($e->getMessage())->limit(160), 422);
            }

            return $this->ok(['message' => 'Test SMS sent to '.Mobile::mask($mobile).'. If it does not arrive in a minute, check the template and DLT approval in 2Factor.']);
        }
        $saved = SignInSettings::msg91();
        $key = $request->input('msg91_key') ?: $saved['auth_key'];
        $template = $request->input('msg91_template') ?: $saved['template_id'];
        if (! $key || ! $template) {
            throw new ApiException('MSG91_INCOMPLETE', 'Enter the MSG91 auth key and the DLT-approved OTP template ID.', 422);
        }
        try {
            (new Msg91SmsSender($key, $template))->sendOtp($mobile, (string) random_int(100000, 999999));
        } catch (\Throwable $e) {
            throw new ApiException('SMS_TEST_FAILED', 'MSG91 did not accept the message: '.str($e->getMessage())->limit(160), 422);
        }

        return $this->ok(['message' => 'Test SMS sent to '.Mobile::mask($mobile).'. If it does not arrive in a minute, check the template and DLT approval in MSG91.']);
    }
}
