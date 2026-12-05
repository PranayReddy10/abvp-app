<?php

namespace App\Services;

use App\Support\ApiException;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\Http;
use Throwable;

/**
 * Checks a Sign in with Apple identity token: an RS256 JWT signed with one of Apple's public keys
 * (https://appleid.apple.com/auth/keys), issued by Apple to our iPhone app's bundle ID.
 */
class AppleIdToken
{
    public const ISSUER = 'https://appleid.apple.com';

    /** @return array{sub: string, email: string, private_email: bool} */
    public function verify(string $jwt): array
    {
        $clients = SignInSettings::appleClientIds();
        if (! SignInSettings::appleEnabled() || ! $clients) {
            throw new ApiException('APPLE_NOT_CONFIGURED', 'Sign in with Apple is not switched on. Use your mobile number or Google.', 503);
        }
        $bad = fn () => new ApiException('APPLE_TOKEN_INVALID', 'Sign in with Apple did not go through. Try again.', 401);

        $parts = explode('.', $jwt);
        if (count($parts) !== 3) {
            throw $bad();
        }
        [$h, $p, $sig] = $parts;
        $header = json_decode((string) self::b64($h), true);
        $claims = json_decode((string) self::b64($p), true);
        if (! is_array($header) || ! is_array($claims) || ($header['alg'] ?? null) !== 'RS256' || empty($header['kid'])) {
            throw $bad();
        }
        $pem = $this->key((string) $header['kid']);
        if (! $pem || openssl_verify("{$h}.{$p}", (string) self::b64($sig), $pem, OPENSSL_ALGO_SHA256) !== 1) {
            throw $bad();
        }
        $valid = ($claims['iss'] ?? null) === self::ISSUER
            && in_array($claims['aud'] ?? null, $clients, true)
            && (int) ($claims['exp'] ?? 0) > time()
            && ! empty($claims['sub']);
        if (! $valid) {
            throw $bad();
        }

        return [
            'sub' => (string) $claims['sub'],
            'email' => (string) ($claims['email'] ?? ''),
            'private_email' => in_array($claims['is_private_email'] ?? false, [true, 'true'], true),
        ];
    }

    /** Apple's public key with this id, as PEM. Keys are cached for a day; a new id refetches them. */
    private function key(string $kid): ?string
    {
        $find = fn (array $keys) => collect($keys)->firstWhere('kid', $kid);
        $keys = Cache::get('apple.jwks', []);
        if (! $find($keys)) {
            try {
                $keys = Http::timeout(8)->get(self::ISSUER.'/auth/keys')->json('keys') ?? [];
            } catch (Throwable) {
                throw new ApiException('APPLE_UNREACHABLE', 'Could not reach Apple. Try again, or use your mobile number.', 503);
            }
            Cache::put('apple.jwks', $keys, now()->addDay());
        }
        $jwk = $find($keys);

        return $jwk && ($jwk['kty'] ?? null) === 'RSA' ? self::pem((string) $jwk['n'], (string) $jwk['e']) : null;
    }

    /** An RSA public key (modulus and exponent, base64url) as a PEM "PUBLIC KEY". */
    public static function pem(string $n, string $e): string
    {
        $int = function (string $bytes) {
            if (ord($bytes[0]) > 0x7F) {
                $bytes = "\0".$bytes; // keep it positive
            }

            return "\x02".self::len(strlen($bytes)).$bytes;
        };
        $rsa = $int((string) self::b64($n)).$int((string) self::b64($e));
        $rsa = "\x30".self::len(strlen($rsa)).$rsa;
        $algo = "\x30\x0D\x06\x09\x2A\x86\x48\x86\xF7\x0D\x01\x01\x01\x05\x00"; // rsaEncryption, NULL
        $bits = "\x03".self::len(strlen($rsa) + 1)."\0".$rsa;
        $der = "\x30".self::len(strlen($algo.$bits)).$algo.$bits;

        return "-----BEGIN PUBLIC KEY-----\n".chunk_split(base64_encode($der), 64, "\n")."-----END PUBLIC KEY-----\n";
    }

    private static function len(int $n): string
    {
        if ($n < 0x80) {
            return chr($n);
        }
        $out = ltrim(pack('N', $n), "\0");

        return chr(0x80 | strlen($out)).$out;
    }

    private static function b64(string $s): string|false
    {
        return base64_decode(strtr($s, '-_', '+/').str_repeat('=', (4 - strlen($s) % 4) % 4), true);
    }
}
