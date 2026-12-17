<?php

namespace App\Http\Controllers\Api\V1;

use App\Http\Controllers\Controller;
use App\Models\User;
use App\Services\EmailUpdates;
use App\Support\ApiException;
use Illuminate\Http\Request;

/** "Email me updates": the member's own switch, and the signed unsubscribe link in every email. */
class EmailUpdatesController extends Controller
{
    public function update(Request $request)
    {
        $data = $request->validate(['on' => ['required', 'boolean']]);
        $user = $request->user();
        if ($data['on'] && ! $user->email) {
            throw new ApiException('EMAIL_REQUIRED', 'Add your email address in Edit profile first.', 422);
        }
        $user->forceFill(['email_updates' => (bool) $data['on'], 'email_updates_at' => now()])->save();

        return $this->ok(['email_updates' => $user->email_updates, 'email' => $user->email]);
    }

    /** GET shows a page; POST is the one-click unsubscribe from mail apps (List-Unsubscribe-Post). */
    public function unsubscribe(Request $request, User $user)
    {
        $user->forceFill(['email_updates' => false, 'email_updates_at' => now()])->save();
        if ($request->isMethod('post')) {
            return response('Unsubscribed', 200);
        }

        return $this->page(['on' => false, 'email' => $this->mask($user->email), 'resubscribeUrl' => EmailUpdates::resubscribeUrl($user)]);
    }

    public function resubscribe(User $user)
    {
        if ($user->email) {
            $user->forceFill(['email_updates' => true, 'email_updates_at' => now()])->save();
        }

        return $this->page(['on' => true, 'email' => $this->mask($user->email), 'resubscribeUrl' => null]);
    }

    /** The page's own styles, the emblem from abvpconnect.org, and the subscribe-again form; nothing else. */
    private function page(array $data)
    {
        return response()->view('emails.unsubscribed', $data)->header('Content-Security-Policy',
            "default-src 'none'; style-src 'unsafe-inline'; img-src https://abvpconnect.org; form-action 'self' https://api.abvpconnect.org; base-uri 'none'; frame-ancestors 'none'");
    }

    private function mask(?string $email): string
    {
        if (! $email || ! str_contains($email, '@')) {
            return 'your email';
        }
        [$a, $d] = explode('@', $email, 2);

        return mb_substr($a, 0, 2).str_repeat('•', max(1, mb_strlen($a) - 2)).'@'.$d;
    }
}
