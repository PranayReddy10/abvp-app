<?php

namespace App\Http\Middleware;

use App\Services\Security;
use Closure;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Cache;
use Symfony\Component\HttpFoundation\Response;

/**
 * Every API request: refuse blocked IP addresses, count signed-in people as active today,
 * and add security headers to the response.
 */
class SecurityGate
{
    public function handle(Request $request, Closure $next): Response
    {
        if (Security::isBlocked($request->ip())) {
            return response()->json([
                'success' => false,
                'error' => ['code' => 'ACCESS_BLOCKED', 'message' => 'Access from your network is blocked. Contact the help desk if this is a mistake.'],
                'meta' => ['request_id' => $request->attributes->get('request_id')],
            ], 403);
        }

        $response = $next($request);

        // Active today / last seen (cheap: at most one write per person per day, last seen every 5 minutes).
        $user = $request->user();
        if ($user) {
            Security::markActive($user->id);
            [$build, $version] = Security::appVersion($request);
            Security::markPlatform($user->id, Security::platform($request), $build, $version);
            if (Cache::add('seen:'.$user->id, 1, 300)) {
                rescue(fn () => $user->forceFill(['last_seen_at' => now(), 'last_ip' => $request->ip()])->saveQuietly(), null, false);
            }
        }

        $response->headers->set('X-Content-Type-Options', 'nosniff');
        $response->headers->set('X-Frame-Options', 'DENY');
        $response->headers->set('Referrer-Policy', 'strict-origin-when-cross-origin');
        $response->headers->set('Permissions-Policy', 'camera=(), microphone=(), geolocation=()');
        // API answers are data, never a page: nothing in them may run or be framed.
        // The few HTML pages the API serves (the email unsubscribe page) set their own, still strict, policy.
        if (! $response->headers->has('Content-Security-Policy')) {
            $response->headers->set('Content-Security-Policy', "default-src 'none'; frame-ancestors 'none'");
        }
        if ($request->isSecure()) {
            $response->headers->set('Strict-Transport-Security', 'max-age=31536000; includeSubDomains');
        }

        return $response;
    }
}
