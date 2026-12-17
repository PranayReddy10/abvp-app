<?php

namespace App\Services;

use App\Models\EmailCampaign;
use App\Models\Setting;
use App\Models\User;
use Illuminate\Support\Facades\Mail;
use Illuminate\Support\Facades\URL;
use Illuminate\Support\Str;

/**
 * Member emails: the one-time welcome email and announcements to members who switched on
 * "Email me updates". Every email has a one-click unsubscribe link and List-Unsubscribe headers.
 */
class EmailUpdates
{
    public static function welcomeEnabled(): bool
    {
        return rescue(fn () => Setting::value('email.welcome', '1') !== '0', true, false);
    }

    public static function unsubscribeUrl(User $user): string
    {
        return URL::signedRoute('email.unsubscribe', ['user' => $user->id]);
    }

    public static function resubscribeUrl(User $user): string
    {
        return URL::signedRoute('email.resubscribe', ['user' => $user->id]);
    }

    /** Plain text from the admin → HTML paragraphs (escaped, links clickable) and a text copy. */
    public static function paragraphs(string $body): array
    {
        $blocks = preg_split("/\R{2,}/", trim(str_replace("\r", '', $body))) ?: [];

        return array_map(function (string $b) {
            $html = nl2br(e(trim($b)), false);

            return preg_replace('~(https?://[^\s<]+)~', '<a href="$1" style="color:#C2410C;">$1</a>', $html);
        }, array_values(array_filter($blocks, fn ($b) => trim($b) !== '')));
    }

    public static function name(User $user): string
    {
        return Str::of($user->profile?->full_name ?: $user->name ?: 'Karyakarta')->trim()->limit(40, '')->toString();
    }

    public function sendCampaign(EmailCampaign $c, User $user, ?string $to = null): void
    {
        $this->send($to ?? $user->email, $c->subject, [
            'name' => self::name($user),
            'heading' => null,
            'body' => $c->body,
            'buttonLabel' => $c->button_label,
            'buttonUrl' => $c->button_url,
            'reason' => 'You get this email because “Email me updates” is on in your ABVP Connect settings. You can switch it off any time.',
        ], $user);
    }

    /** Email → Send an email: one message from an admin to a picked member or a typed address. Replies go to the admin. */
    public function sendDirect(string $to, ?User $user, array $msg, User $admin): void
    {
        $from = self::name($admin);
        $data = [
            'subject' => $msg['subject'],
            'name' => $user ? self::name($user) : '',
            'heading' => null,
            'preview' => Str::limit(preg_replace('/\s+/', ' ', $msg['body']), 120),
            'paragraphs' => self::paragraphs($msg['body']),
            'plain' => $msg['body'],
            'buttonLabel' => $msg['button_label'] ?? null,
            'buttonUrl' => $msg['button_url'] ?? null,
            'reason' => 'This email was sent to you by '.$from.' through ABVP Connect.'.($admin->email ? ' You can reply to it directly.' : ''),
            'unsubscribeUrl' => null,
        ];
        Mail::send(['html' => 'emails.update', 'text' => 'emails.update_text'], $data, function ($m) use ($to, $msg, $admin, $from) {
            $m->to($to)->subject($msg['subject']);
            if ($admin->email) {
                $m->replyTo($admin->email, $from);
            }
        });
    }

    public function sendWelcome(User $user): void
    {
        $p = $user->profile;
        $name = self::name($user);
        $openUrl = 'https://abvpconnect.org'.($p && ($p->username || $p->member_id) ? $p->profilePath() : '');
        $apps = \App\Http\Controllers\Api\V1\Admin\AppLinksController::current();
        $subject = 'Welcome to ABVP Connect, '.$name.'! 🎉';
        $unsub = self::unsubscribeUrl($user);
        $data = [
            'subject' => $subject,
            'name' => $name,
            'initial' => mb_strtoupper(mb_substr($name, 0, 1)),
            'memberId' => $p?->member_id,
            'username' => $p?->username,
            'openUrl' => $openUrl,
            'profileLabel' => preg_replace('~^https://~', '', $openUrl),
            'android' => $apps['android'] ?? null,
            'ios' => $apps['ios'] ?? null,
            'features' => [
                ['icon' => '📰', 'bg' => '#FFE7D1', 'title' => 'Community feed', 'text' => 'See what units across Bharat are doing. Like, reply and share your own work with photos.'],
                ['icon' => '🎬', 'bg' => '#F1E4FF', 'title' => 'Reels', 'text' => 'Short videos from campaigns, events and campuses.'],
                ['icon' => '🪪', 'bg' => '#DFF3E8', 'title' => 'Your member QR', 'text' => 'Show your QR to connect, and find people from your college and district.'],
                ['icon' => '📅', 'bg' => '#E1ECFF', 'title' => 'Conference guide', 'text' => 'Sessions, stay, food, transport and live streams for our events.'],
            ],
            'reason' => 'You get this one-time email because you joined ABVP Connect.',
            'unsubscribeUrl' => $unsub,
        ];
        Mail::send(['html' => 'emails.welcome', 'text' => 'emails.welcome_text'], $data, function ($m) use ($user, $subject, $unsub) {
            $m->to($user->email)->subject($subject);
            $h = $m->getSymfonyMessage()->getHeaders();
            $h->addTextHeader('List-Unsubscribe', '<'.$unsub.'>');
            $h->addTextHeader('List-Unsubscribe-Post', 'List-Unsubscribe=One-Click');
        });
    }

    private function send(string $to, string $subject, array $d, User $user): void
    {
        $unsub = self::unsubscribeUrl($user);
        $data = $d + [
            'subject' => $subject,
            'preview' => Str::limit(preg_replace('/\s+/', ' ', $d['body']), 120),
            'paragraphs' => self::paragraphs($d['body']),
            'plain' => trim($d['body']),
            'unsubscribeUrl' => $unsub,
        ];
        Mail::send(['html' => 'emails.update', 'text' => 'emails.update_text'], $data, function ($m) use ($to, $subject, $unsub) {
            $m->to($to)->subject($subject);
            $h = $m->getSymfonyMessage()->getHeaders();
            $h->addTextHeader('List-Unsubscribe', '<'.$unsub.'>');
            $h->addTextHeader('List-Unsubscribe-Post', 'List-Unsubscribe=One-Click');
        });
    }
}
