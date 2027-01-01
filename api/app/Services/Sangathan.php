<?php

namespace App\Services;

use App\Models\OrgUnit;
use App\Models\SangathanMember;
use App\Models\Setting;
use App\Models\User;
use App\Support\MediaUrl;
use Illuminate\Support\Collection;

/**
 * Who may see the organisation tree, and what a node looks like.
 * Only karyakartas (anyone with a dayitva this term) and admins; never phone numbers.
 */
class Sangathan
{
    public const LEVELS = ['national', 'state', 'vibhag', 'district', 'unit'];

    public function __construct(private AccessControl $access) {}

    public static function term(): string
    {
        $t = Setting::value('sangathan.term');
        if ($t) {
            return $t;
        }
        $y = (int) now()->format('Y');
        $start = (int) now()->format('n') >= 6 ? $y : $y - 1;

        return $start.'-'.substr((string) ($start + 1), -2);
    }

    /** Which post list an area uses. */
    public static function levelOf(?OrgUnit $unit): string
    {
        if (! $unit || $unit->parent_id === null || $unit->type === 'national') {
            return 'national';
        }

        return in_array($unit->type, self::LEVELS, true) ? $unit->type : 'unit';
    }

    public static function national(): ?OrgUnit
    {
        return OrgUnit::where('type', 'national')->orderBy('id')->first() ?? OrgUnit::whereNull('parent_id')->orderBy('id')->first();
    }

    /** The units where this person holds a dayitva this term. */
    public function dayitvaUnits(User $user): Collection
    {
        return OrgUnit::whereIn('id', SangathanMember::where('user_id', $user->id)->where('term', self::term())->select('org_unit_id'))->get();
    }

    public function isKaryakarta(User $user): bool
    {
        return SangathanMember::where('user_id', $user->id)->where('term', self::term())->exists();
    }

    public function isAdmin(User $user): bool
    {
        return $this->access->can($user, 'responsibilities.manage');
    }

    /** Every approved member (and karyakartas and admins) may see the tree: names, photos and dayitva only. */
    public function canSee(User $user): bool
    {
        return $user->isApprovedMember() || $this->isAdmin($user) || $this->isKaryakarta($user);
    }

    /** The whole tree is open to everyone who may see it (no contact details are ever in it). */
    public function canOpen(User $user, OrgUnit $unit): bool
    {
        if ($this->canSee($user)) {
            return true;
        }
        if ($unit->type === 'national' || $unit->parent_id === null) {
            return false;
        }
        if ($this->access->canIn($user, 'responsibilities.manage', $unit)) {
            return true;
        }
        foreach ($this->dayitvaUnits($user) as $own) {
            $prant = $own->type === 'state' ? $own : $own->ancestorOfType('state');
            if ($prant && $prant->contains($unit)) {
                return true;
            }
            if ($own->type === 'national' || $own->parent_id === null) {
                return true; // Kendriya karyakartas see the whole country.
            }
        }

        return false;
    }

    /** The prants this person can start from. */
    public function homeUnits(User $user): Collection
    {
        $units = collect();
        foreach ($this->dayitvaUnits($user) as $own) {
            $units->push($own->type === 'national' || $own->parent_id === null ? null : ($own->type === 'state' ? $own : $own->ancestorOfType('state')));
        }
        // Ordinary members start from their own prant.
        $mine = $user->profile?->orgUnit;
        if ($mine && $mine->type !== 'national' && $mine->parent_id !== null) {
            $units->push($mine->type === 'state' ? $mine : $mine->ancestorOfType('state'));
        }
        if ($this->isAdmin($user)) {
            $scope = $this->access->primaryScope($user);
            if ($scope && $scope->type !== 'national' && $scope->parent_id !== null) {
                $units->push($scope->type === 'state' ? $scope : ($scope->ancestorOfType('state') ?? $scope));
            }
        }

        return $units->filter()->unique('id')->values();
    }

    /**
     * The dayitva shown on a profile to everyone: "Prant Mantri · Telangana", "Social Media team head · Bharat".
     * Post and area only – never contact details.
     */
    public static function badges(int $userId): array
    {
        return SangathanMember::with(['post', 'team', 'orgUnit'])->where('user_id', $userId)->where('term', self::term())->get()
            ->sortBy(fn ($r) => [$r->orgUnit?->depth ?? 9, $r->post?->rank ?? 500, $r->id])
            ->map(function ($r) {
                $area = $r->orgUnit ? ($r->orgUnit->parent_id === null ? 'Bharat' : $r->orgUnit->name) : null;
                if ($r->post) {
                    return ['title' => $r->post->name, 'title_hi' => $r->post->name_hi, 'area' => $area];
                }
                $role = $r->team_role === 'head' ? 'head' : 'member';

                return [
                    'title' => ($r->team?->name ?? 'Team').' team '.$role,
                    'title_hi' => $r->team?->name_hi ? $r->team->name_hi.' टीम '.($role === 'head' ? 'प्रमुख' : 'सदस्य') : null,
                    'area' => $area,
                ];
            })->values()->all();
    }

    public function node(OrgUnit $unit, bool $admin = false): array
    {
        $rows = SangathanMember::with(['user.profile', 'post', 'team'])->where('org_unit_id', $unit->id)->where('term', self::term())->get()
            ->filter(fn ($r) => $r->user && $r->user->status === 'active');
        $person = function (SangathanMember $r) use ($admin) {
            $p = $r->user->profile;

            return array_filter([
                'id' => $admin ? $r->id : null,
                'name' => $p?->full_name ?: $r->user->name,
                'username' => $p?->username,
                'member_id' => $p?->member_id,
                'photo_url' => $p?->photo_path ? MediaUrl::make('media.photo', ['profile' => $p->id], $p->photo_path, 30) : null,
            ], fn ($v) => $v !== null);
        };

        $people = $rows->whereNotNull('post_id')->sortBy(fn ($r) => [$r->post->rank ?? 999, $r->id])->values()
            ->map(fn ($r) => $person($r) + ['post' => $r->post->name, 'post_hi' => $r->post->name_hi, 'post_id' => $r->post_id]);
        $teams = $rows->whereNotNull('team_id')->groupBy('team_id')->map(function ($g) use ($person) {
            $t = $g->first()->team;

            return [
                'id' => $t->id, 'name' => $t->name, 'name_hi' => $t->name_hi, 'rank' => $t->rank,
                'people' => $g->sortBy(fn ($r) => [$r->team_role === 'head' ? 0 : 1, $r->id])->values()
                    ->map(fn ($r) => $person($r) + ['role' => $r->team_role === 'head' ? 'head' : 'member'])->all(),
            ];
        })->sortBy('rank')->values();

        $children = $unit->children()->get();
        $counts = SangathanMember::where('term', self::term())->whereIn('org_unit_id', OrgUnit::within($unit)->select('id'))
            ->join('org_units', 'org_units.id', '=', 'sangathan_members.org_unit_id')->get(['org_units.path']);
        $kids = $children->map(fn ($c) => [
            'id' => $c->id, 'name' => $c->name, 'type' => $c->type,
            'people' => $counts->filter(fn ($x) => str_starts_with($x->path, $c->path))->count(),
            'has_children' => $c->children()->exists(),
        ])->values();

        $trail = $unit->lineage()->map(fn ($u) => ['id' => $u->id, 'name' => $u->name, 'type' => $u->type])->values();

        return [
            'term' => self::term(),
            'unit' => ['id' => $unit->id, 'name' => $unit->name, 'type' => $unit->type],
            'trail' => $trail,
            'people' => $people,
            'teams' => $teams,
            'children' => $kids,
        ];
    }
}
