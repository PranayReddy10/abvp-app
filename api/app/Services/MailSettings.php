<?php

namespace App\Services;

use App\Models\Setting;
use Throwable;

/**
 * Settings → Email (SMTP), as saved by a super admin. When set, it replaces MAIL_* in .env,
 * so password-reset codes and other emails go out without editing the server.
 */
class MailSettings
{
    public const ENCRYPTIONS = ['tls', 'ssl', 'none'];

    /** @return array{host: ?string, port: int, username: ?string, password: ?string, encryption: string, from_address: ?string, from_name: ?string} */
    public static function saved(): array
    {
        try {
            $s = Setting::allValues();
        } catch (Throwable) {
            $s = [];
        }

        return [
            'host' => ($s['mail.host'] ?? null) ?: null,
            'port' => (int) (($s['mail.port'] ?? null) ?: 587),
            'username' => ($s['mail.username'] ?? null) ?: null,
            'password' => ($s['mail.password_secret'] ?? null) ?: null,
            'encryption' => in_array($s['mail.encryption'] ?? null, self::ENCRYPTIONS, true) ? $s['mail.encryption'] : 'tls',
            'from_address' => ($s['mail.from_address'] ?? null) ?: null,
            'from_name' => ($s['mail.from_name'] ?? null) ?: null,
        ];
    }

    public static function configured(): bool
    {
        $m = self::saved();

        return $m['host'] && $m['from_address'];
    }

    /** Point Laravel's mailer at the saved SMTP server. Runs on every request (settings are cached). */
    public static function apply(?array $m = null): void
    {
        $m ??= self::saved();
        if (! $m['host'] || ! $m['from_address']) {
            return;
        }
        config([
            'mail.default' => 'smtp',
            'mail.mailers.smtp.scheme' => $m['encryption'] === 'ssl' ? 'smtps' : 'smtp',
            'mail.mailers.smtp.host' => $m['host'],
            'mail.mailers.smtp.port' => $m['port'],
            'mail.mailers.smtp.username' => $m['username'],
            'mail.mailers.smtp.password' => $m['password'],
            'mail.mailers.smtp.timeout' => 15,
            'mail.from.address' => $m['from_address'],
            'mail.from.name' => $m['from_name'] ?: 'ABVP Connect',
        ]);
        // A mailer made earlier in this request keeps the old settings otherwise.
        if (app()->resolved('mail.manager')) {
            app('mail.manager')->purge('smtp');
        }
    }
}
