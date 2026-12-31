<?php

namespace App\Services;

use App\Http\Controllers\Api\V1\PublicCommunityController;
use App\Models\Circular;
use App\Models\MemberProfile;
use App\Models\OrgUnit;
use App\Models\Setting;
use App\Models\User;
use Illuminate\Support\Carbon;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\Mail;
use Illuminate\Support\Str;

/**
 * Every Sunday from 9 AM (India time): the week's top posts and new circulars from the member's
 * prant, to members who have "Email me updates" on. Sent in batches by abvp:send-member-emails.
 */
class WeeklyDigest
{
    public const TZ = 'Asia/Kolkata';

    public static function enabled(): bool
    {
        return rescue(fn () => Setting::value('email.digest', '1') !== '0', true, false);
    }

    public static function week(?Carbon $at = null): string
    {
        return ($at ?? now())->copy()->setTimezone(self::TZ)->format('o-\WW');
    }

    /** Sunday, 9 AM to midnight India time. */
    public static function due(?Carbon $at = null): bool
    {
        $t = ($at ?? now())->copy()->setTimezone(self::TZ);

        return $t->isSunday() && $t->hour >= 9;
    }

    /** Members still to get this week's digest. */
    public static function pending()
    {
        $week = self::week();

        return User::query()->where('status', 'active')->where('email_updates', true)
            ->whereNotNull('email')->where('email', '!=', '')
            ->where(fn ($q) => $q->whereNull('digest_week')->orWhere('digest_week', '!=', $week))
            ->whereIn('id', MemberProfile::where('membership_status', MemberProfile::STATUS_APPROVED)->whereNotNull('org_unit_id')->select('user_id'));
    }

    public static function prantOf(User $user): ?OrgUnit
    {
        $unit = $user->profile?->orgUnit;
        if (! $unit) {
            return null;
        }

        return $unit->type === 'state' ? $unit : $unit->ancestorOfType('state');
    }

    /** The week's content for one prant, worked out once per prant per week. */
    public static function content(OrgUnit $prant): array
    {
        return Cache::remember('digest.'.self::week().'.'.$prant->id, 6 * 3600, function () use ($prant) {
            $since = now()->subDays(7);
            $posts = PublicCommunityController::publicPosts()->whereNull('repost_of_id')
                ->where('created_at', '>=', $since)
                ->whereHas('author.profile', fn ($p) => $p->whereIn('org_unit_id', OrgUnit::within($prant)->select('id')))
                ->with('author.profile')
                ->orderByRaw('(likes_count + 2 * comments_count + reposts_count) desc')->orderByDesc('id')
                ->limit(5)->get();
            $lineage = array_values(array_filter(explode('/', (string) $prant->path)));
            $circulars = Circular::whereIn('org_unit_id', $lineage ?: [$prant->id])->whereNull('vibhag_id')
                ->where('published_at', '>=', $since)->where('published_at', '<=', now())
                ->latest('published_at')->limit(5)->get();

            return [
                'prant' => $prant->name,
                'posts' => $posts->map(fn ($p) => [
                    'url' => 'https://abvpconnect.org/community/post/'.$p->id,
                    'image' => ! empty($p->photos) ? route('share.postImage', ['id' => $p->id]) : null,
                    'author' => $p->author?->profile?->full_name ?: 'A member',
                    'text' => Str::limit(trim(preg_replace('/\s+/', ' ', (string) $p->body)), 140),
                    'likes' => (int) $p->likes_count,
                    'comments' => (int) $p->comments_count,
                ])->all(),
                'circulars' => $circulars->map(fn ($c) => [
                    'title' => $c->title,
                    'date' => $c->published_at->copy()->setTimezone(self::TZ)->format('j M'),
                    'text' => Str::limit(trim(preg_replace('/\s+/', ' ', (string) $c->body)), 160),
                ])->all(),
            ];
        });
    }

    /** False when there was nothing to send (no posts or circulars this week). */
    public function send(User $user): bool
    {
        $prant = self::prantOf($user);
        if (! $prant) {
            return false;
        }
        $c = self::content($prant);
        if (! $c['posts'] && ! $c['circulars']) {
            return false;
        }
        $unsub = EmailUpdates::unsubscribeUrl($user);
        $subject = 'This week in '.$c['prant'].' – ABVP Connect';
        $data = $c + [
            'subject' => $subject,
            'name' => EmailUpdates::name($user),
            'preview' => count($c['posts']).' top posts and '.count($c['circulars']).' circulars from '.$c['prant'].' this week.',
            'unsubscribeUrl' => $unsub,
        ];
        Mail::send(['html' => 'emails.digest', 'text' => 'emails.digest_text'], $data, function ($m) use ($user, $subject, $unsub) {
            $m->to($user->email)->subject($subject);
            $h = $m->getSymfonyMessage()->getHeaders();
            $h->addTextHeader('List-Unsubscribe', '<'.$unsub.'>');
            $h->addTextHeader('List-Unsubscribe-Post', 'List-Unsubscribe=One-Click');
        });

        return true;
    }
}
