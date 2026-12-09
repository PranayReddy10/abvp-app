<?php

namespace App\Http\Controllers\Api\V1\Admin;

use App\Http\Controllers\Controller;
use App\Models\User;
use App\Services\Security;
use App\Support\ApiException;
use Carbon\CarbonPeriod;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

/** Admin → Activity & security: who signs in, how many are active, IP addresses and blocking. */
class SecurityController extends Controller
{
    private const TZ = 'Asia/Kolkata';

    public function overview(Request $request)
    {
        $this->authorizeIn('security.view');
        $this->needTables();
        Security::prune();
        $days = min(max($request->integer('days', 14), 7), 90);

        $todayStart = now(self::TZ)->startOfDay()->utc();
        $today = now(self::TZ)->toDateString();
        $logins = DB::table('login_events')->where('created_at', '>=', $todayStart);

        $from = now(self::TZ)->subDays($days - 1)->startOfDay();
        $byDay = fn ($q, string $col) => $q->get([$col])->groupBy(fn ($r) => \Carbon\Carbon::parse($r->{$col})->timezone(self::TZ)->toDateString())->map->count();
        $okByDay = $byDay(DB::table('login_events')->where('success', true)->where('created_at', '>=', $from->copy()->utc()), 'created_at');
        $failByDay = $byDay(DB::table('login_events')->where('success', false)->where('created_at', '>=', $from->copy()->utc()), 'created_at');
        $newByDay = $byDay(User::where('created_at', '>=', $from->copy()->utc())->where('status', '!=', 'deleted'), 'created_at');
        $activeByDay = DB::table('user_active_days')->where('day', '>=', $from->toDateString())
            ->selectRaw('day, count(*) as n')->groupBy('day')->pluck('n', 'day')
            ->mapWithKeys(fn ($n, $d) => [substr((string) $d, 0, 10) => (int) $n]);

        $series = [];
        foreach (CarbonPeriod::create($from, now(self::TZ)->startOfDay()) as $d) {
            $k = $d->toDateString();
            $series[] = ['day' => $k, 'logins' => $okByDay[$k] ?? 0, 'failed' => $failByDay[$k] ?? 0, 'active' => $activeByDay[$k] ?? 0, 'new' => $newByDay[$k] ?? 0];
        }

        return $this->ok([
            'today' => [
                'logins' => (clone $logins)->where('success', true)->count(),
                'people_signed_in' => (clone $logins)->where('success', true)->distinct()->count('user_id'),
                'failed' => (clone $logins)->where('success', false)->count(),
                'active' => DB::table('user_active_days')->where('day', $today)->count(),
                'new_users' => User::where('created_at', '>=', $todayStart)->where('status', '!=', 'deleted')->count(),
                'online_now' => User::where(fn ($w) => $w->where('last_seen_at', '>=', now()->subMinutes(10))->orWhere('last_login_at', '>=', now()->subMinutes(10)))->count(),
            ],
            'active_7d' => DB::table('user_active_days')->where('day', '>=', now(self::TZ)->subDays(6)->toDateString())->distinct()->count('user_id'),
            'active_30d' => DB::table('user_active_days')->where('day', '>=', now(self::TZ)->subDays(29)->toDateString())->distinct()->count('user_id'),
            'total_users' => User::where('status', '!=', 'deleted')->count(),
            'blocked_ips' => count(Security::blockedIps()),
            // People by where they use ABVP Connect, last 30 days (one person can use several).
            'platforms_30d' => Schema::hasTable('user_platforms')
                ? DB::table('user_platforms')->where('last_seen_at', '>=', now()->subDays(30))->selectRaw('platform, count(*) as n')->groupBy('platform')->pluck('n', 'platform')
                : [],
            'platform_labels' => Security::PLATFORMS,
            'platforms_today' => (clone $logins)->where('success', true)->selectRaw('platform, count(*) as n')->groupBy('platform')->pluck('n', 'platform'),
            'methods_today' => (clone $logins)->where('success', true)->selectRaw('method, count(*) as n')->groupBy('method')->pluck('n', 'method'),
            // Addresses with many failed attempts in the last 24 hours – candidates for blocking.
            'suspicious_ips' => $this->withPlaces(DB::table('login_events')->where('success', false)->where('created_at', '>=', now()->subDay())
                ->whereNotNull('ip')->selectRaw('ip, count(*) as failed, count(distinct login) as accounts, max(created_at) as last_at')
                ->groupBy('ip')->havingRaw('count(*) >= 5')->orderByDesc('failed')->limit(10)->get()
                ->map(fn ($r) => (array) $r + ['blocked' => Security::isBlocked($r->ip)])->all()),
            'series' => $series,
        ]);
    }

    /** Sign-in history, newest first. Filters: failed only, a search (name, mobile digits or IP), one account. */
    public function logins(Request $request)
    {
        $this->authorizeIn('security.view');
        $this->needTables();
        $request->validate(['q' => ['nullable', 'string', 'max:60'], 'status' => ['nullable', 'in:all,failed,success'], 'user_id' => ['nullable', 'integer']]);
        $q = DB::table('login_events as l')->leftJoin('users as u', 'u.id', '=', 'l.user_id')
            ->leftJoin('member_profiles as p', 'p.user_id', '=', 'l.user_id')
            ->select('l.*', 'u.name as user_name', 'p.full_name', 'p.member_id', 'u.status as user_status')
            ->orderByDesc('l.id');
        if ($request->input('status') === 'failed') {
            $q->where('l.success', false);
        } elseif ($request->input('status') === 'success') {
            $q->where('l.success', true);
        }
        if ($request->filled('user_id')) {
            $q->where('l.user_id', $request->integer('user_id'));
        }
        if ($term = trim((string) $request->input('q'))) {
            $like = '%'.addcslashes($term, '%_\\').'%';
            $q->where(fn ($w) => $w->where('l.ip', 'like', $like)->orWhere('p.full_name', 'like', $like)->orWhere('u.name', 'like', $like)
                ->orWhere('p.member_id', $term)->orWhere('u.mobile', 'like', '%'.preg_replace('/\D/', '', $term ?: 'x').'%'));
        }
        $page = $q->paginate(50);

        $rows = collect($page->items())->map(fn ($r) => [
            'id' => $r->id, 'user_id' => $r->user_id, 'name' => $r->full_name ?: $r->user_name, 'member_id' => $r->member_id,
            'login' => $r->login, 'method' => $r->method, 'success' => (bool) $r->success, 'reason' => $r->reason,
            'ip' => $r->ip, 'platform' => $r->platform, 'device' => $r->device, 'user_agent' => $r->user_agent,
            'at' => \Carbon\Carbon::parse($r->created_at)->toIso8601String(), 'blocked' => Security::isBlocked($r->ip),
        ])->all();

        return $this->ok($this->withPlaces($rows), meta: ['page' => $page->currentPage(), 'last_page' => $page->lastPage(), 'total' => $page->total()]);
    }

    public function blocked()
    {
        $this->authorizeIn('security.view');
        $this->needTables();
        $rows = DB::table('blocked_ips as b')->leftJoin('member_profiles as p', 'p.user_id', '=', 'b.created_by')
            ->select('b.*', 'p.full_name as by_name')->orderByDesc('b.id')->get()
            ->map(fn ($r) => [
                'id' => $r->id, 'ip' => $r->ip, 'reason' => $r->reason, 'by' => $r->by_name,
                'expires_at' => $r->expires_at ? \Carbon\Carbon::parse($r->expires_at)->toIso8601String() : null,
                'active' => $r->expires_at === null || now()->lt($r->expires_at),
                'at' => \Carbon\Carbon::parse($r->created_at)->toIso8601String(),
            ])->all();

        return $this->ok($this->withPlaces($rows));
    }

    public function block(Request $request)
    {
        $this->authorizeIn('security.manage');
        $this->needTables();
        $data = $request->validate([
            'ip' => ['required', 'ip'],
            'reason' => ['nullable', 'string', 'max:200'],
            'hours' => ['nullable', 'integer', 'min:1', 'max:8760'], // empty = for good
        ]);
        if ($data['ip'] === $request->ip()) {
            throw new ApiException('OWN_IP', 'This is your own current address – blocking it would lock you out.', 422);
        }
        DB::table('blocked_ips')->updateOrInsert(['ip' => $data['ip']], [
            'reason' => $data['reason'] ?? null,
            'expires_at' => isset($data['hours']) ? now()->addHours($data['hours']) : null,
            'created_by' => $request->user()->id, 'created_at' => now(), 'updated_at' => now(),
        ]);
        Cache::forget(Security::BLOCKED_CACHE);

        return $this->blocked();
    }

    public function unblock(int $id)
    {
        $this->authorizeIn('security.manage');
        $this->needTables();
        DB::table('blocked_ips')->where('id', $id)->delete();
        Cache::forget(Security::BLOCKED_CACHE);

        return $this->blocked();
    }

    /** An account's devices: signed-in sessions with when they were last used. */
    public function sessions(User $user)
    {
        $this->authorizeIn('security.view');

        return $this->ok([
            'last_seen_at' => $user->last_seen_at?->toIso8601String(),
            'last_ip' => $user->last_ip,
            'platforms' => Security::platformsOf($user->id),
            'sessions' => $user->tokens()->orderByDesc('last_used_at')->get()->map(fn ($t) => [
                'id' => $t->id, 'device' => $t->name, 'created_at' => $t->created_at?->toIso8601String(),
                'last_used_at' => $t->last_used_at?->toIso8601String(), 'expires_at' => $t->expires_at?->toIso8601String(),
            ]),
        ]);
    }

    /** Signs an account out on every device (for example after a lost phone). */
    public function signOutEverywhere(User $user)
    {
        $this->authorizeIn('security.manage');
        $n = $user->tokens()->count();
        $user->tokens()->delete();

        return $this->ok(['signed_out' => $n]);
    }

    /** @param array<int, array<string, mixed>> $rows */
    private function withPlaces(array $rows): array
    {
        $places = Security::locate(array_column($rows, 'ip'));

        return array_map(function ($r) use ($places) {
            $p = $places[$r['ip'] ?? ''] ?? null;
            $r['place'] = $p ? implode(', ', array_filter([$p['city'], $p['region'], $p['country']])) ?: null : null;
            $r['isp'] = $p['isp'] ?? null;

            return $r;
        }, $rows);
    }

    private function needTables(): void
    {
        if (! Security::ready()) {
            throw new ApiException('SETUP_NEEDED', 'Run php artisan migrate on the server to switch on sign-in history.', 503);
        }
    }
}
