<?php

namespace App\Providers;

use App\Services\AccessControl;
use App\Services\Sms\LogSmsSender;
use App\Services\Sms\Msg91SmsSender;
use App\Services\Sms\SmsSender;
use App\Support\Mobile;
use Illuminate\Cache\RateLimiting\Limit;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\RateLimiter;
use Illuminate\Support\ServiceProvider;

class AppServiceProvider extends ServiceProvider
{
    public function register(): void
    {
        $this->app->scoped(AccessControl::class);

        $sms = fn () => match (\App\Services\SignInSettings::smsDriver()) {
            'msg91' => new Msg91SmsSender,
            'twofactor' => new \App\Services\Sms\TwoFactorSmsSender,
            'smsalert' => new \App\Services\Sms\SmsAlertSender,
            default => new LogSmsSender,
        };
        // WhatsApp (Settings → Sign-in → WhatsApp) when switched on; SMS stays as the fallback.
        $this->app->bind(SmsSender::class, fn () => \App\Services\SignInSettings::whatsappReady()
            ? new \App\Services\Sms\WhatsAppOtpSender(\App\Services\SignInSettings::smsDriver() !== 'log' ? $sms() : null)
            : $sms());
    }

    public function boot(): void
    {
        // Photo storage chosen in the admin panel (server disk or DigitalOcean Spaces).
        \App\Services\MediaStorage::apply();
        // Email (SMTP) saved in Settings → Email.
        \App\Services\MailSettings::apply();
        // Roles and what they can do, as edited in Admins and roles → Roles & access.
        \App\Services\RoleCatalog::apply();

        // OTP: 3 per mobile per 10 minutes, 30 per IP per hour.
        RateLimiter::for('otp', function (Request $request) {
            $mobile = Mobile::normalize($request->input('mobile')) ?? 'invalid';

            return [
                Limit::perMinutes(10, $request->is('*/send-otp') ? 3 : 10)->by('otp:'.$mobile.':'.$request->path()),
                Limit::perHour(30)->by('otp-ip:'.$request->ip()),
            ];
        });

        // Password sign-in: 5 tries per account every 10 minutes, 20 per IP per hour.
        // Forgot password: 3 codes per number every 10 minutes, 20 per network per hour.
        RateLimiter::for('reset', fn (Request $request) => [
            Limit::perMinutes(10, 3)->by('reset:'.(Mobile::normalize((string) $request->input('login')) ?? strtolower(trim((string) $request->input('login'))))),
            Limit::perHour(20)->by('reset-ip:'.$request->ip()),
        ]);
        RateLimiter::for('reset-verify', fn (Request $request) => [
            Limit::perMinutes(10, 10)->by('resetv:'.(Mobile::normalize((string) $request->input('login')) ?? strtolower(trim((string) $request->input('login'))))),
            Limit::perHour(40)->by('resetv-ip:'.$request->ip()),
        ]);

        RateLimiter::for('password', fn (Request $request) => [
            Limit::perMinutes(10, 5)->by('pw:'.strtolower(trim((string) $request->input('login')))),
            Limit::perHour(20)->by('pw-ip:'.$request->ip()),
        ]);

        // Posting and replying: 10 every 10 minutes per member.
        RateLimiter::for('posts', fn (Request $request) => Limit::perMinutes(10, 10)->by('posts:'.$request->user()?->id));
        // Chat: a fast typist sends ~20 a minute; more than 40 is a bot or spam.
        RateLimiter::for('chat-send', fn (Request $request) => Limit::perMinute(40)->by('chat-send:'.$request->user()?->id));
        // Starting chats with lots of different people quickly is how spam works.
        RateLimiter::for('chat-start', fn (Request $request) => Limit::perMinutes(10, 20)->by('chat-start:'.$request->user()?->id));

        // Help without an account: a few tickets per phone network, and a steady chat pace.
        RateLimiter::for('guest-help', fn (Request $request) => Limit::perMinutes(10, 6)->by('guest-help:'.$request->ip()));
        RateLimiter::for('guest-help-reply', fn (Request $request) => Limit::perMinute(20)->by('guest-help-reply:'.$request->ip()));

        RateLimiter::for('api', fn (Request $request) => Limit::perMinute(120)->by($request->user()?->id ?: $request->ip()));
    }
}
