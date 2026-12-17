<?php

namespace App\Http\Controllers\Api\V1\Admin;

use App\Http\Controllers\Controller;
use App\Services\AdminTwoStep;
use App\Services\MailSettings;
use App\Services\MediaStorage;
use App\Services\Push;
use App\Services\SignInSettings;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Storage;
use Illuminate\Support\Str;

/**
 * Settings → Health check: run on demand (a button), never on a schedule. Each check says
 * ok / warn / bad and what to do. Nothing is sent to members: SMS and email are checked by
 * their settings and a connection to the mail server, not by sending a message.
 */
class HealthController extends Controller
{
    public function __invoke()
    {
        $this->authorizeIn('settings.manage');
        $started = microtime(true);

        $checks = [
            $this->run('database', 'Database', fn () => $this->database()),
            $this->run('migrations', 'Database updates', fn () => $this->migrations()),
            $this->run('storage', 'Photo storage', fn () => $this->storage()),
            $this->run('disk', 'Server disk space', fn () => $this->disk()),
            $this->run('cache', 'Cache', fn () => $this->cache()),
            $this->run('sms', 'SMS codes', fn () => $this->sms()),
            $this->run('email', 'Email (SMTP)', fn () => $this->email()),
            $this->run('push', 'Push notifications', fn () => Push::enabled() ? ['ok', 'Set up.'] : ['warn', 'Not set up – Settings → Status & notifications.']),
            $this->run('sign_in', 'Sign-in options', fn () => $this->signIn()),
            $this->run('debug', 'Debug mode', fn () => config('app.debug') ? ['bad', 'APP_DEBUG is true. Set APP_DEBUG=false in api/.env, then php artisan optimize.'] : ['ok', 'Off.']),
            $this->run('https', 'Secure address (HTTPS)', fn () => str_starts_with((string) config('app.url'), 'https://') ? ['ok', config('app.url')] : ['warn', 'APP_URL is not https://.']),
        ];

        return $this->ok([
            'checked_at' => now()->toIso8601String(),
            'took_ms' => (int) round((microtime(true) - $started) * 1000),
            'summary' => collect($checks)->countBy('status')->all() + ['ok' => 0, 'warn' => 0, 'bad' => 0],
            'checks' => $checks,
            'server' => ['php' => PHP_VERSION, 'laravel' => app()->version()],
        ]);
    }

    /** @param callable(): array{0: string, 1: string} $fn */
    private function run(string $key, string $label, callable $fn): array
    {
        try {
            [$status, $detail] = $fn();
        } catch (\Throwable $e) {
            [$status, $detail] = ['bad', Str::limit($e->getMessage(), 200)];
        }

        return ['key' => $key, 'label' => $label, 'status' => $status, 'detail' => $detail];
    }

    private function database(): array
    {
        $t = microtime(true);
        DB::select('select 1');

        return ['ok', 'Connected ('.DB::connection()->getDriverName().', '.round((microtime(true) - $t) * 1000).' ms).'];
    }

    private function migrations(): array
    {
        $migrator = app('migrator');
        if (! $migrator->repositoryExists()) {
            return ['bad', 'Not set up. Run: cd api && php artisan migrate --force'];
        }
        $files = array_keys($migrator->getMigrationFiles([database_path('migrations')]));
        $pending = array_diff($files, $migrator->getRepository()->getRan());

        return $pending === []
            ? ['ok', 'All '.count($files).' updates applied.']
            : ['bad', count($pending).' waiting. Run: cd api && php artisan migrate --force && php artisan optimize'];
    }

    private function storage(): array
    {
        $disk = config('abvp.media_disk');
        if ($problem = MediaStorage::problem()) {
            return ['bad', $problem];
        }
        $path = 'health/'.Str::uuid().'.txt';
        Storage::disk($disk)->put($path, 'ok', ['visibility' => 'private']);
        $ok = Storage::disk($disk)->get($path) === 'ok';
        Storage::disk($disk)->delete($path);

        return $ok
            ? ['ok', ($disk === 'spaces' ? 'DigitalOcean Spaces' : 'This server').': saving and reading files works.']
            : ['bad', 'A test file could not be read back.'];
    }

    private function disk(): array
    {
        $free = @disk_free_space(storage_path());
        if ($free === false) {
            return ['warn', 'Could not read free space.'];
        }
        $gb = round($free / 1073741824, 1);

        return [$gb < 1 ? 'bad' : ($gb < 3 ? 'warn' : 'ok'), $gb.' GB free.'];
    }

    private function cache(): array
    {
        $k = 'health:'.Str::random(8);
        Cache::put($k, 1, 30);
        $ok = Cache::pull($k) === 1;

        return $ok ? ['ok', 'Working ('.config('cache.default').').'] : ['bad', 'Values are not kept.'];
    }

    private function sms(): array
    {
        if (! SignInSettings::otpEnabled()) {
            return ['warn', 'Sign-in with a code is switched off.'];
        }
        if (SignInSettings::whatsappReady()) {
            return ['ok', 'Codes go on WhatsApp'.(SignInSettings::smsDriver() !== 'log' ? ', with SMS as the fallback.' : '. Use “Send test” in Settings → Sign-in to check delivery.')];
        }

        return match (SignInSettings::smsDriver()) {
            'msg91' => SignInSettings::msg91()['auth_key'] && SignInSettings::msg91()['template_id'] ? ['ok', 'MSG91 set up. Use “Send test” to check delivery.'] : ['bad', 'MSG91 key or template missing.'],
            'twofactor' => SignInSettings::twoFactor()['api_key'] && SignInSettings::twoFactor()['template'] ? ['ok', '2Factor set up. Use “Send test” to check delivery.'] : ['bad', '2Factor key or OTP template missing.'],
            'smsalert' => SignInSettings::smsAlert()['api_key'] ? ['ok', 'SMS Alert set up. Use “Send test” to check delivery.'] : ['bad', 'SMS Alert API key missing.'],
            default => ['bad', 'Codes only go to the server log – nobody receives an SMS. Choose MSG91, 2Factor or SMS Alert.'],
        };
    }

    private function email(): array
    {
        if (! MailSettings::configured()) {
            return in_array(config('mail.default'), ['log', 'array', null], true)
                ? ['warn', 'Not set up – forgot-password codes go by SMS only.']
                : ['ok', 'Set in the server .env ('.config('mail.default').').'];
        }
        $m = MailSettings::saved();
        $host = ($m['encryption'] === 'ssl' ? 'ssl://' : '').$m['host'];
        $t = microtime(true);
        $fp = @fsockopen($host, $m['port'], $errno, $errstr, 6);
        if (! $fp) {
            return ['bad', "Cannot reach {$m['host']}:{$m['port']} ({$errstr}). Check the server and port."];
        }
        $greeting = (string) fgets($fp, 512);
        fclose($fp);

        return str_starts_with($greeting, '220')
            ? ['ok', "{$m['host']} answers (".round((microtime(true) - $t) * 1000).' ms). Use “Send test” to check the login.']
            : ['warn', "{$m['host']} answered unexpectedly: ".Str::limit(trim($greeting), 80)];
    }

    private function signIn(): array
    {
        $ways = array_filter([
            SignInSettings::otpEnabled() ? 'SMS code' : null,
            'password',
            SignInSettings::googleEnabled() ? 'Google' : null,
            SignInSettings::appleEnabled() ? 'Apple (iPhone)' : null,
        ]);
        $two = AdminTwoStep::enabled();
        $note = implode(', ', $ways).'. Two-step for admins: '.($two ? 'on' : 'off').'.';
        if ($two && ! SignInSettings::smsReady() && ! SignInSettings::mailReady()) {
            return ['bad', $note.' No SMS or email set up, so admins get no code.'];
        }

        return [$two ? 'ok' : 'warn', $note];
    }
}
