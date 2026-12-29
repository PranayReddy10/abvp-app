<?php

namespace App\Http\Controllers\Api\V1\Admin;

use App\Http\Controllers\Controller;
use App\Http\Resources\OrgUnitResource;
use App\Models\OrgUnit;
use App\Support\ApiException;
use Illuminate\Http\Request;

class OrgUnitController extends Controller
{
    /** What can sit under each level; the first is the default. Prant → Vibhag → Jila → Unit (a Jila may also sit straight under a Prant). */
    private const CHILD_TYPES = ['national' => ['state'], 'state' => ['vibhag', 'district'], 'vibhag' => ['district'], 'district' => ['unit']];

    /**
     * Areas for the Areas page: the units the admin may manage (or the children of parent_id),
     * inactive ones included, with how many sub-areas and members each has.
     */
    public function index(Request $request, \App\Services\AccessControl $access)
    {
        $request->validate(['parent_id' => ['nullable', 'integer']]);
        $this->authorizeIn('org.manage');

        if ($request->filled('parent_id')) {
            $parent = OrgUnit::findOrFail($request->integer('parent_id'));
            $this->authorizeIn('org.manage', $parent);
            $units = OrgUnit::where('parent_id', $parent->id)->orderBy('name')->get();
        } else {
            $units = $access->grants($request->user(), 'org.manage')->map->orgUnit->filter()->unique('id')->values();
        }
        $children = OrgUnit::whereIn('parent_id', $units->pluck('id'))->selectRaw('parent_id, count(*) as n')->groupBy('parent_id')->pluck('n', 'parent_id');

        return $this->ok($units->map(fn (OrgUnit $u) => [
            'id' => $u->id,
            'parent_id' => $u->parent_id,
            'type' => $u->type,
            'name' => $u->name,
            'name_local' => $u->name_local,
            'code' => $u->code,
            'is_active' => (bool) $u->is_active,
            'label' => $u->label(),
            'children' => (int) ($children[$u->id] ?? 0),
            'can_have_children' => isset(self::CHILD_TYPES[$u->type]),
            'child_types' => self::CHILD_TYPES[$u->type] ?? [],
            'members' => \App\Models\MemberProfile::where('membership_status', 'approved')
                ->whereIn('org_unit_id', OrgUnit::where('path', 'like', $u->path.'%')->select('id'))->count(),
        ]));
    }

    /** Adds every ABVP prant from the standard list that is not there yet, as a state under the national unit. */
    public function importPrants()
    {
        $national = OrgUnit::where('type', 'national')->firstOrFail();
        $this->authorizeIn('org.manage', $national);
        $have = OrgUnit::where('parent_id', $national->id)->pluck('name')->map(fn ($n) => mb_strtolower($n))->all();
        $added = [];
        foreach (config('abvp.prants') as $name) {
            if (! in_array(mb_strtolower($name), $have, true)) {
                $added[] = OrgUnit::create(['parent_id' => $national->id, 'type' => 'state', 'name' => $name])->name;
            }
        }
        if ($added) {
        }

        return $this->ok(['added' => $added]);
    }

    public function store(Request $request)
    {
        $data = $request->validate([
            'parent_id' => ['required', 'integer', 'exists:org_units,id'],
            'name' => ['required', 'string', 'max:120'],
            'name_local' => ['nullable', 'string', 'max:120'],
            'code' => ['nullable', 'alpha_num', 'max:12'],
            'type' => ['nullable', 'in:state,vibhag,district,unit'],
        ]);

        $parent = OrgUnit::findOrFail($data['parent_id']);
        $this->authorizeIn('org.manage', $parent);

        $allowed = self::CHILD_TYPES[$parent->type] ?? throw new ApiException('NO_CHILD_LEVEL', 'Units cannot have sub-units.');
        $type = $data['type'] ?? $allowed[0];
        if (! in_array($type, $allowed, true)) {
            throw new ApiException('WRONG_LEVEL', 'A '.self::label($type).' cannot be added under a '.self::label($parent->type).'.');
        }
        unset($data['type']);

        if (OrgUnit::where('parent_id', $parent->id)->where('name', $data['name'])->exists()) {
            throw new ApiException('DUPLICATE_UNIT', "{$data['name']} already exists under {$parent->name}.");
        }

        $unit = OrgUnit::create($data + ['type' => $type]);

        return $this->ok(new OrgUnitResource($unit->fresh()), 201);
    }

    public function update(Request $request, OrgUnit $orgUnit)
    {
        $this->authorizeIn('org.manage', $orgUnit);
        $data = $request->validate([
            'name' => ['sometimes', 'string', 'max:120'],
            'name_local' => ['nullable', 'string', 'max:120'],
            'code' => ['nullable', 'alpha_num', 'max:12'],
            'is_active' => ['sometimes', 'boolean'],
            // Move it (and everything inside it) under another area, e.g. a Jila into a new Vibhag.
            'parent_id' => ['sometimes', 'integer', 'exists:org_units,id'],
        ]);

        if (isset($data['parent_id']) && $data['parent_id'] !== $orgUnit->parent_id) {
            $parent = OrgUnit::findOrFail($data['parent_id']);
            $this->authorizeIn('org.manage', $parent);
            if (! in_array($orgUnit->type, self::CHILD_TYPES[$parent->type] ?? [], true)) {
                throw new ApiException('WRONG_LEVEL', 'A '.self::label($orgUnit->type).' cannot be moved under a '.self::label($parent->type).'.');
            }
            if (str_starts_with($parent->path, $orgUnit->path)) {
                throw new ApiException('WRONG_LEVEL', 'An area cannot be moved inside itself.');
            }
            if (OrgUnit::where('parent_id', $parent->id)->where('name', $orgUnit->name)->exists()) {
                throw new ApiException('DUPLICATE_UNIT', "{$orgUnit->name} already exists under {$parent->name}.");
            }
            \Illuminate\Support\Facades\DB::transaction(function () use ($orgUnit, $parent) {
                $old = $orgUnit->path;
                $new = $parent->path.$orgUnit->id.'/';
                $shift = ($parent->depth + 1) - $orgUnit->depth;
                OrgUnit::where('path', 'like', $old.'%')->get()->each(function (OrgUnit $u) use ($old, $new, $shift) {
                    $u->path = $new.substr($u->path, strlen($old));
                    $u->depth += $shift;
                    $u->saveQuietly();
                });
                $orgUnit->refresh();
                $orgUnit->parent_id = $parent->id;
                $orgUnit->saveQuietly();
            });
            $orgUnit->refresh();
        }
        unset($data['parent_id']);
        $orgUnit->update($data);

        return $this->ok(new OrgUnitResource($orgUnit));
    }

    private static function label(string $type): string
    {
        return ['national' => 'country', 'state' => 'Prant', 'vibhag' => 'Vibhag', 'district' => 'Jila', 'unit' => 'unit'][$type] ?? $type;
    }
}
