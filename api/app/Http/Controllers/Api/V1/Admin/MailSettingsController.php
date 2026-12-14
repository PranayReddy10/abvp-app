<?php

namespace App\Http\Controllers\Api\V1\Admin;

use App\Http\Controllers\Controller;
use App\Models\Setting;
use App\Services\MailSettings;
use App\Support\ApiException;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Mail;

/** Settings → Email (SMTP): where password-reset codes and other emails are sent from. Super admins only. */
class MailSettingsController extends Controller
{
    public function show()
    {
        $this->authorizeIn('settings.manage');
        $m = MailSettings::saved();

        return $this->ok([
            'host' => $m['host'],
            'port' => $m['port'],
            'username' => $m['username'],
            'has_password' => (bool) $m['password'],
            'encryption' => $m['encryption'],
            'from_address' => $m['from_address'],
            'from_name' => $m['from_name'],
            'configured' => MailSettings::configured(),
            // Set in .env instead (MAIL_MAILER=smtp …).
            'from_env' => ! MailSettings::configured() && ! in_array(config('mail.default'), ['log', 'array', null], true),
        ]);
    }

    public function update(Request $request)
    {
        $this->authorizeIn('settings.manage');
        $data = $this->validated($request);
        if ($data['host'] && ! $data['from_address']) {
            throw new ApiException('MAIL_FROM', 'Enter the "From" email address.', 422);
        }
        $values = [
            'mail.host' => $data['host'],
            'mail.port' => (string) ($data['port'] ?? 587),
            'mail.username' => $data['username'],
            'mail.encryption' => $data['encryption'] ?? 'tls',
            'mail.from_address' => $data['from_address'],
            'mail.from_name' => $data['from_name'],
        ];
        // The password is kept unless a new one is typed; turning email off clears it.
        if (! empty($data['password'])) {
            $values['mail.password_secret'] = $data['password'];
        } elseif (! $data['host']) {
            $values['mail.password_secret'] = null;
        }
        Setting::putMany($values, $request->user()->id);

        return $this->show();
    }

    /** Sends a test email with the typed (or saved) settings, without saving them. */
    public function test(Request $request)
    {
        $this->authorizeIn('settings.manage');
        $data = $this->validated($request) + $request->validate(['to' => ['required', 'email', 'max:190']]);
        $saved = MailSettings::saved();
        $m = [
            'host' => $data['host'] ?: $saved['host'],
            'port' => $data['port'] ?? $saved['port'],
            'username' => $data['username'] ?? $saved['username'],
            'password' => ($data['password'] ?? null) ?: $saved['password'],
            'encryption' => $data['encryption'] ?? $saved['encryption'],
            'from_address' => $data['from_address'] ?: $saved['from_address'],
            'from_name' => $data['from_name'] ?? $saved['from_name'],
        ];
        if (! $m['host'] || ! $m['from_address']) {
            throw new ApiException('MAIL_INCOMPLETE', 'Enter the SMTP server and the "From" email address.', 422);
        }
        MailSettings::apply($m);
        try {
            Mail::send(['html' => 'emails.test', 'raw' => "This is a test email from ABVP Connect.\n\nEmail is set up: password-reset codes can now be sent by email."], [],
                fn ($msg) => $msg->to($data['to'])->subject('ABVP Connect test email'));
        } catch (\Throwable $e) {
            throw new ApiException('MAIL_TEST_FAILED', 'The email could not be sent: '.str($e->getMessage())->limit(200), 422);
        }

        return $this->ok(['message' => 'Test email sent to '.$data['to'].'. Check the inbox (and spam).']);
    }

    private function validated(Request $request): array
    {
        $data = $request->validate([
            'host' => ['nullable', 'string', 'max:190', 'regex:/^[A-Za-z0-9.-]+$/'],
            'port' => ['nullable', 'integer', 'between:1,65535'],
            'username' => ['nullable', 'string', 'max:190'],
            'password' => ['nullable', 'string', 'max:190'],
            'encryption' => ['nullable', 'in:'.implode(',', MailSettings::ENCRYPTIONS)],
            'from_address' => ['nullable', 'email', 'max:190'],
            'from_name' => ['nullable', 'string', 'max:100'],
        ], ['host.regex' => 'The SMTP server looks like smtp.hostinger.com.']);

        foreach (['host', 'username', 'from_address', 'from_name'] as $k) {
            $data[$k] = trim((string) ($data[$k] ?? '')) ?: null;
        }

        return $data;
    }
}
