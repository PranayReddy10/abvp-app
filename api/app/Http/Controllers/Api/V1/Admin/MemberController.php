<?php

namespace App\Http\Controllers\Api\V1\Admin;

use App\Http\Controllers\Controller;
use App\Http\Resources\ProfileResource;
use App\Models\MemberProfile;
use App\Models\User;
use App\Services\AccessControl;
use App\Support\Mobile;
use Illuminate\Http\Request;

class MemberController extends Controller
{
    public function __construct(private AccessControl $access) {}

    public function index(Request $request)
    {
        $request->validate([
            'q' => ['nullable', 'string', 'max:60'],
            'org_unit_id' => ['nullable', 'integer'],
            'vibhag_id' => ['nullable', 'integer'],
            'status' => ['nullable', 'in:approved,suspended'],
        ]);
        $this->authorizeIn('members.view');

        $query = $this->access->scopeQuery(MemberProfile::query(), $request->user(), 'members.view')
            ->where('membership_status', $request->input('status', MemberProfile::STATUS_APPROVED))
            ->with('orgUnit', 'user.vibhags')
            ->orderBy('full_name');

        if ($q = $request->input('q')) {
            $query->where(fn ($w) => $w->where('full_name', 'like', "%$q%")
                ->orWhere('member_id', 'like', "%$q%")
                ->orWhere('username', 'like', '%'.ltrim($q, '@').'%')
                ->orWhereHas('user', fn ($u) => $u->where('mobile', 'like', "%$q%")));
        }
        if ($request->filled('org_unit_id')) {
            $query->whereIn('org_unit_id', fn ($s) => $s->select('id')->from('org_units')
                ->where('path', 'like', '%/'.$request->integer('org_unit_id').'/%'));
        }
        if ($request->filled('vibhag_id')) {
            $query->whereHas('user.vibhags', fn ($v) => $v->where('vibhags.id', $request->integer('vibhag_id')));
        }

        $page = $query->paginate(25);

        return $this->ok(
            $page->getCollection()->map(fn (MemberProfile $p) => [
                'user_id' => $p->user_id,
                'member_id' => $p->member_id,
                'username' => $p->username,
                'socials' => \App\Support\SocialHandle::present($p->instagram, $p->facebook),
                'full_name' => $p->full_name,
                'verified' => $p->isVerified(),
                'mobile' => Mobile::mask($p->user->mobile),
                'org_unit' => $p->orgUnit?->name,
                'institution' => $p->institution,
                'vibhags' => $p->user->vibhags->pluck('name'),
                'approved_at' => $p->approved_at?->toIso8601String(),
            ]),
            meta: ['page' => $page->currentPage(), 'total' => $page->total(), 'last_page' => $page->lastPage()],
        );
    }

    /**
     * Every account that signed up (website, app, Google, delegates), member or not.
     * National admins see all; state admins see accounts in their state (by district
     * or by the prant chosen at sign-up); district admins see their district.
     */
    public function accounts(Request $request)
    {
        $data = $request->validate([
            'q' => ['nullable', 'string', 'max:60'],
            'status' => ['nullable', 'in:all,not_applied,submitted,approved,delegate,verified,unverified,volunteer,active_now,journey,former'],
        ]);
        $this->authorizeIn('members.view');
        $query = $this->accountsQuery($request, $data);

        $page = $query->paginate(25);
        $delegates = \App\Models\EventRegistration::whereIn('user_id', $page->getCollection()->pluck('id'))
            ->where('kind', 'delegate')->where('status', '!=', 'cancelled')->pluck('user_id')->flip();

        return $this->ok(
            $page->getCollection()->map(fn (User $u) => [
                'user_id' => $u->id,
                'name' => $u->profile?->full_name ?: ($u->name ?: null),
                'mobile' => $u->mobile,
                'email' => $u->email,
                'prant' => $u->prant,
                'area' => $u->profile?->orgUnit?->label(),
                'institution' => $u->profile?->institution ?? $u->institution,
                'occupation' => $u->occupation,
                'membership' => $u->profile?->membership_status ?? 'draft',
                'member_id' => $u->profile?->member_id,
                'username' => $u->profile?->username,
                'socials' => \App\Support\SocialHandle::present($u->profile?->instagram, $u->profile?->facebook),
                'journey' => ($j = $u->profile?->journey) ? [
                    'status' => $j['status'] ?? null,
                    'summary' => \App\Support\Journey::summary($j),
                    'now' => trim(implode(' · ', array_filter([$j['now_details'] ?? null, $j['now_city'] ?? null]))) ?: null,
                    'can_help' => $j['can_help'] ?? [],
                ] : null,
                'verified' => (bool) $u->profile?->isVerified(),
                'photo_url' => $u->profile?->photo_path ? \App\Support\MediaUrl::make('media.photo', ['profile' => $u->profile->id], $u->profile?->photo_path, 60) : null,
                'profile_id' => $u->profile?->membership_status === MemberProfile::STATUS_APPROVED ? $u->profile->id : null,
                'delegate' => $delegates->has($u->id),
                'signed_up_at' => $u->created_at?->toIso8601String(),
                'last_login_at' => $u->last_login_at?->toIso8601String(),
                'last_seen_at' => $u->last_seen_at?->toIso8601String(),
                'active_now' => \App\Http\Controllers\Api\V1\DirectoryController::activity($u)['active_now'],
                'status' => $u->status,
            ]),
            meta: ['page' => $page->currentPage(), 'total' => $page->total(), 'last_page' => $page->lastPage(),
                // Everyone in this admin's area active in the last 10 minutes (ignores search and filter).
                'active_now' => $this->accountsQuery($request, ['status' => 'active_now'])->reorder()->count()],
        );
    }

    /** Everyone in the admin's area, narrowed by the filter – shared by the list and the downloads. */
    public function accountsQuery(Request $request, array $data)
    {
        $grants = $this->access->grants($request->user(), 'members.view')->map->orgUnit->filter();
        $national = $grants->contains(fn ($u) => $u->type === 'national' || $u->parent_id === null);

        $query = User::query()->with('profile.orgUnit')->where('status', '!=', 'deleted')->latest('id');
        if (! $national) {
            $paths = $grants->pluck('path')->unique()->values();
            $states = $grants->where('type', 'state')->pluck('name')->all();
            $query->where(function ($w) use ($paths, $states) {
                $w->whereHas('profile', fn ($p) => $p->whereIn('org_unit_id', fn ($sub) => $sub->select('id')->from('org_units')
                    ->where(function ($o) use ($paths) {
                        foreach ($paths as $path) {
                            $o->orWhere('path', 'like', $path.'%');
                        }
                    })));
                if ($states) {
                    $w->orWhere(fn ($n) => $n->whereIn('prant', $states)
                        ->where(fn ($x) => $x->whereDoesntHave('profile')->orWhereHas('profile', fn ($p) => $p->whereNull('org_unit_id'))));
                }
            });
        }
        if ($q = $data['q'] ?? null) {
            $query->where(fn ($w) => $w->where('name', 'like', "%$q%")->orWhere('mobile', 'like', "%$q%")->orWhere('email', 'like', "%$q%")
                ->orWhereHas('profile', fn ($p) => $p->where('full_name', 'like', "%$q%")->orWhere('member_id', 'like', "%$q%")->orWhere('username', 'like', '%'.ltrim($q, '@').'%')));
        }
        match ($data['status'] ?? 'all') {
            'not_applied' => $query->where(fn ($w) => $w->whereDoesntHave('profile')->orWhereHas('profile', fn ($p) => $p->where('membership_status', 'draft'))),
            'submitted' => $query->whereHas('profile', fn ($p) => $p->whereIn('membership_status', ['submitted', 'more_info_required'])),
            'approved' => $query->whereHas('profile', fn ($p) => $p->where('membership_status', 'approved')),
            'verified' => $query->whereHas('profile', fn ($p) => $p->whereNotNull('verified_at')),
            'unverified' => $query->where(fn ($w) => $w->whereDoesntHave('profile')->orWhereHas('profile', fn ($p) => $p->whereNull('verified_at'))),
            'delegate' => $query->whereHas('registrations', fn ($r) => $r->where('kind', 'delegate')->where('status', '!=', 'cancelled')),
            'volunteer' => $query->whereIn('id', \App\Models\EventTeamMember::whereNotNull('user_id')->select('user_id')),
            // Filled "My ABVP journey"; "former" = former karyakartas only.
            'journey' => $query->whereHas('profile', fn ($p) => $p->whereNotNull('journey')),
            'former' => $query->whereHas('profile', fn ($p) => $p->where('journey->status', 'former')),
            // Used the app or website, or signed in, in the last 10 minutes.
            'active_now' => $query->where(fn ($w) => $w->where('last_seen_at', '>=', now()->subMinutes(10))->orWhere('last_login_at', '>=', now()->subMinutes(10))),
            default => null,
        };

        return $query;
    }

    /**
     * Download members as CSV (Excel) or as rows for a printable PDF: everyone, approved members,
     * verified, volunteers or delegates. Delegates come with their delegate form and travel.
     */
    public function export(Request $request)
    {
        $data = $request->validate([
            'q' => ['nullable', 'string', 'max:60'],
            'status' => ['nullable', 'in:all,not_applied,submitted,approved,delegate,verified,unverified,volunteer,active_now'],
            'format' => ['nullable', 'in:csv,json'],
        ]);
        $this->authorizeIn('members.view');
        $users = $this->accountsQuery($request, $data)->limit(20000)->get();
        $delegate = ($data['status'] ?? 'all') === 'delegate';
        $event = \App\Services\ConferenceTeams::current();
        $regs = \App\Models\EventRegistration::whereIn('user_id', $users->pluck('id'))->where('kind', 'delegate')->where('status', '!=', 'cancelled')
            ->when($event, fn ($q) => $q->where('event_id', $event->id))->get()->keyBy('user_id');
        $travel = $delegate && $event ? \App\Models\EventTravel::where('event_id', $event->id)->whereIn('user_id', $users->pluck('id'))->get()->keyBy('user_id') : collect();
        $ist = fn ($d) => $d?->copy()->setTimezone('Asia/Kolkata')->format('d M Y, h:i A');

        $head = ['Name', 'Member ID', 'Mobile', 'Email', 'Gender', 'Area', 'Prant', 'College / work', 'Membership', 'Verified', 'Delegate', 'Signed up'];
        if ($delegate) {
            $head = array_merge($head, ['Responsibility', 'Travel', 'Train / bus / flight', 'Arrival point', 'Arriving', 'Departing', 'Needs pickup', 'Needs stay', 'Arrived']);
        }
        $rows = $users->map(function (User $u) use ($regs, $travel, $delegate, $ist) {
            $r = $regs[$u->id] ?? null;
            $d = $r?->details ?? [];
            $row = [
                $u->profile?->full_name ?: $u->name, $u->profile?->member_id, $u->mobile, $u->email,
                $u->profile?->gender ?? $u->gender, $u->profile?->orgUnit?->label(), $d['prant'] ?? $u->prant,
                implode(' · ', array_filter([$u->profile?->institution ?? $u->institution, $u->occupation])),
                $u->profile?->membership_status ?? 'draft', $u->profile?->isVerified() ? 'Yes' : 'No', $r ? 'Yes' : 'No',
                $u->created_at?->setTimezone('Asia/Kolkata')->format('d M Y'),
            ];
            if ($delegate) {
                $t = $travel[$u->id] ?? null;
                $row = array_merge($row, [
                    $d['responsibility'] ?? null, $t?->mode, $t?->reference, $t?->arrival_point, $ist($t?->arriving_at), $ist($t?->departing_at),
                    $t ? ($t->needs_pickup ? 'Yes' : 'No') : null, $t ? ($t->needs_stay ? 'Yes' : 'No') : null, $r?->checked_in_at ? 'Yes' : 'No',
                ]);
            }

            return $row;
        });

        if (($data['format'] ?? 'csv') === 'json') {
            return $this->ok(['columns' => $head, 'rows' => $rows->values(), 'total' => $rows->count()]);
        }
        $name = 'abvp-'.($data['status'] ?? 'all').'-'.now()->format('Y-m-d').'.csv';

        return response()->streamDownload(function () use ($head, $rows) {
            $out = fopen('php://output', 'w');
            fwrite($out, "\xEF\xBB\xBF"); // so Excel shows Hindi / Telugu names correctly
            fputcsv($out, $head);
            foreach ($rows as $row) {
                // Never let a cell start a spreadsheet formula.
                fputcsv($out, array_map(fn ($v) => is_string($v) && preg_match('/^[=+\-@]/', $v) ? "'".$v : $v, $row));
            }
            fclose($out);
        }, $name, ['Content-Type' => 'text/csv; charset=UTF-8']);
    }

    /** Find a person by member ID or mobile – for guide contacts and other forms. */
    public function lookup(Request $request)
    {
        $request->validate(['q' => ['required', 'string', 'min:4', 'max:40']]);
        $this->authorizeIn('members.view');
        $q = trim($request->string('q')->toString());
        $userId = MemberProfile::where('member_id', strtoupper($q))->value('user_id');
        if (! $userId && ($m = \App\Support\Mobile::normalize($q))) {
            $userId = User::where('mobile', $m)->value('id');
        }
        $u = $userId ? User::with('profile.orgUnit')->find($userId) : null;
        if (! $u || $u->status === 'deleted') {
            throw new \App\Support\ApiException('NOT_FOUND', 'No account has this member ID or mobile.', 404);
        }

        return $this->ok([
            'user_id' => $u->id, 'name' => $u->profile?->full_name ?: $u->name, 'mobile' => $u->mobile,
            'member_id' => $u->profile?->member_id, 'area' => $u->profile?->orgUnit?->label(),
        ]);
    }

    public function show(Request $request, MemberProfile $profile)
    {
        $this->authorizeIn('members.view', $profile->orgUnit);
        $profile->load('orgUnit', 'user.vibhags', 'user.responsibilities.orgUnit', 'user.responsibilities.vibhag', 'user.roleAssignments.orgUnit');

        return $this->ok([
            'user_id' => $profile->user_id,
            'mobile' => $profile->user->mobile,
            'profile' => new ProfileResource($profile),
            'verified_by' => $profile->verified_by ? \App\Models\User::find($profile->verified_by)?->profile?->full_name : null,
            'verification_note' => $profile->verification_note,
            'can_verify' => $this->access->canIn($request->user(), 'members.verify', $profile->orgUnit),
            'roles' => $profile->user->roleAssignments()->active()->with('orgUnit')->get()->map(fn ($r) => [
                'id' => $r->id,
                'role' => $r->role,
                'label' => config("abvp.roles.{$r->role}.label"),
                'org_unit' => $r->orgUnit->label() ?: $r->orgUnit->name,
            ]),
        ]);
    }

    /** Mark a member's identity as checked by the office, or remove the tick. */
    public function verify(Request $request, MemberProfile $profile)
    {
        $data = $request->validate(['verified' => ['required', 'boolean'], 'note' => ['nullable', 'string', 'max:300']]);
        if (! $this->access->canIn($request->user(), 'members.verify', $profile->orgUnit)) {
            throw new \App\Support\ApiException('FORBIDDEN_SCOPE', 'Only state or district admins of this member\'s area can verify.', 403);
        }

        $profile->forceFill($data['verified']
            ? ['verified_at' => now(), 'verified_by' => $request->user()->id, 'verification_note' => $data['note'] ?? null]
            : ['verified_at' => null, 'verified_by' => null, 'verification_note' => $data['note'] ?? null])->save();

        if ($data['verified']) {
            \App\Models\AppNotification::sendMany([$profile->user_id], 'profile_verified', 'Your profile is verified', 'A blue tick now shows next to your name.');
        }

        return $this->ok(['verified' => $profile->isVerified()]);
    }
}
