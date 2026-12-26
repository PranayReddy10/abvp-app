<?php

namespace App\Services;

use App\Models\DeviceToken;
use App\Models\Setting;
use Illuminate\Http\Client\Pool;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Log;
use Illuminate\Support\Str;
use Throwable;

/**
 * Push notifications through Firebase Cloud Messaging (HTTP v1). Every in-app notification is also
 * pushed to the person's phones, so it reaches them with the app closed. Needs the Firebase
 * service-account key, pasted once in Admin → Settings → Push notifications.
 */
class Push
{
    /** @return array{project_id: string, client_email: string, private_key: string}|null */
    public static function credentials(): ?array
    {
        $json = Setting::value('push.service_account_secret');
        $c = $json ? json_decode($json, true) : null;

        return is_array($c) && ! empty($c['project_id']) && ! empty($c['client_email']) && ! empty($c['private_key']) ? $c : null;
    }

    public static function enabled(): bool
    {
        return self::credentials() !== null;
    }

    /** Send after the response, so whoever triggered it never waits for Google. */
    public static function later(iterable $userIds, string $title, ?string $body, array $data = []): void
    {
        $ids = collect($userIds)->filter()->unique()->values()->all();
        if (! $ids || app()->runningUnitTests() || ! self::enabled()) {
            return;
        }
        app()->terminating(fn () => self::send($ids, $title, $body, $data));
    }

    /** @return array{sent: int, failed: int, removed: int, error: ?string} */
    public static function send(array $userIds, string $title, ?string $body, array $data = []): array
    {
        $out = ['sent' => 0, 'failed' => 0, 'removed' => 0, 'error' => null, 'reason' => null];
        $c = self::credentials();
        if (! $c) {
            return ['error' => 'Push is not set up: paste the Firebase service-account key in Settings.'] + $out;
        }
        $tokens = DeviceToken::whereIn('user_id', $userIds)->pluck('token')->unique()->values();
        if ($tokens->isEmpty()) {
            return $out;
        }
        try {
            $access = self::accessToken($c);
        } catch (Throwable $e) {
            Log::warning('push: no access token', ['e' => $e->getMessage()]);

            return ['error' => 'Google refused the service-account key: '.Str::limit($e->getMessage(), 140)] + $out;
        }
        $url = "https://fcm.googleapis.com/v1/projects/{$c['project_id']}/messages:send";
        $image = isset($data['image']) && is_string($data['image']) && str_starts_with($data['image'], 'https://') ? $data['image'] : null;
        $payloadData = collect($data + ['title' => $title])->map(fn ($v) => is_scalar($v) ? (string) $v : json_encode($v))->all();
        $dead = [];
        foreach ($tokens->chunk(50) as $chunk) {
            $chunk = $chunk->values();
            $responses = Http::pool(fn (Pool $pool) => $chunk->map(fn ($t) => $pool->withToken($access)->timeout(10)->post($url, ['message' => [
                'token' => $t,
                'notification' => ['title' => Str::limit($title, 110), 'body' => Str::limit((string) $body, 240)] + ($image ? ['image' => $image] : []),
                'data' => $payloadData,
                'android' => ['priority' => 'high', 'notification' => ['channel_id' => 'abvp_default', 'sound' => 'default'] + ($image ? ['image' => $image] : [])],
                // iPhone: mutable-content lets the app's notification extension add the picture.
                'apns' => ['payload' => ['aps' => ['sound' => 'default'] + ($image ? ['mutable-content' => 1] : [])]] + ($image ? ['fcm_options' => ['image' => $image]] : []),
            ]]))->all());
            foreach ($responses as $i => $r) {
                if ($r instanceof \Illuminate\Http\Client\Response && $r->successful()) {
                    $out['sent']++;

                    continue;
                }
                $out['failed']++;
                $status = $r instanceof \Illuminate\Http\Client\Response ? $r->status() : 0;
                $err = $r instanceof \Illuminate\Http\Client\Response ? (string) $r->json('error.status') : '';
                // Google's own words for the first failure, so admins can see why (Settings → Send test push).
                $out['reason'] ??= $r instanceof \Illuminate\Http\Client\Response
                    ? Str::limit(trim($err.' '.(string) $r->json('error.message')) ?: 'HTTP '.$status, 300)
                    : Str::limit($r instanceof Throwable ? $r->getMessage() : 'No answer from Google', 300);
                Log::warning('push: send failed', ['status' => $status, 'reason' => $out['reason']]);
                // The app was uninstalled or the token expired: forget it.
                if ($status === 404 || $err === 'UNREGISTERED' || ($status === 400 && str_contains((string) $r->body(), 'registration token'))) {
                    $dead[] = $chunk[$i];
                }
            }
        }
        if ($dead) {
            $out['removed'] = DeviceToken::whereIn('token', $dead)->delete();
        }
        DeviceToken::whereIn('token', $tokens->diff($dead))->update(['last_used_at' => now()]);

        return $out;
    }

    /** A Google OAuth token for FCM from the service account (signed JWT), kept 50 minutes. */
    private static function accessToken(array $c): string
    {
        return Cache::remember('push.access_token.'.md5($c['client_email']), 3000, function () use ($c) {
            $now = time();
            $b64 = fn ($v) => rtrim(strtr(base64_encode($v), '+/', '-_'), '=');
            $head = $b64(json_encode(['alg' => 'RS256', 'typ' => 'JWT']));
            $claims = $b64(json_encode([
                'iss' => $c['client_email'], 'scope' => 'https://www.googleapis.com/auth/firebase.messaging',
                'aud' => 'https://oauth2.googleapis.com/token', 'iat' => $now, 'exp' => $now + 3600,
            ]));
            $key = openssl_pkey_get_private($c['private_key']);
            if (! $key || ! openssl_sign("$head.$claims", $sig, $key, OPENSSL_ALGO_SHA256)) {
                throw new \RuntimeException('The private key in the service-account file could not be read.');
            }
            $r = Http::asForm()->timeout(10)->post('https://oauth2.googleapis.com/token', [
                'grant_type' => 'urn:ietf:params:oauth:grant-type:jwt-bearer',
                'assertion' => "$head.$claims.".$b64($sig),
            ]);
            if (! $r->successful() || ! $r->json('access_token')) {
                throw new \RuntimeException((string) ($r->json('error_description') ?? $r->json('error') ?? 'status '.$r->status()));
            }

            return $r->json('access_token');
        });
    }
}
