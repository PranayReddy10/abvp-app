<?php

namespace App\Http\Controllers\Api\V1\Admin;

use App\Http\Controllers\Controller;
use App\Models\RoleAssignment;
use App\Services\RoleCatalog;
use App\Support\ApiException;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;
use Illuminate\Validation\Rule;

/** Admins and roles → Roles & access: create roles and choose what each role can do. */
class AccessRolesController extends Controller
{
    /** Anyone who can give roles sees the list (to pick a role); only roles.manage may change it. */
    public function index()
    {
        $this->authorizeIn('admin.access');
        $this->needTable();
        $counts = RoleAssignment::query()->active()->selectRaw('role, count(*) as n')->groupBy('role')->pluck('n', 'role');
        $info = config('abvp.permission_info', []);

        return $this->ok([
            'roles' => DB::table('access_roles')->orderByDesc('rank')->get()->map(fn ($r) => [
                'key' => $r->key, 'label' => $r->label, 'description' => $r->description, 'rank' => (int) $r->rank,
                'is_system' => (bool) $r->is_system, 'locked' => $r->key === RoleCatalog::SUPER,
                'permissions' => $r->key === RoleCatalog::SUPER ? RoleCatalog::permissionKeys() : (json_decode($r->permissions, true) ?: []),
                'people' => (int) ($counts[$r->key] ?? 0),
            ]),
            'permissions' => collect(RoleCatalog::permissionKeys())->map(fn ($k) => [
                'key' => $k, 'group' => $info[$k][0] ?? 'Other', 'label' => $info[$k][1] ?? $k, 'description' => $info[$k][2] ?? null,
            ])->values(),
        ]);
    }

    public function store(Request $request)
    {
        $this->authorizeIn('roles.manage');
        $this->superOnly();
        $this->needTable();
        $data = $this->validated($request, null);
        $key = Str::of($data['label'])->lower()->ascii()->replaceMatches('/[^a-z0-9]+/', '_')->trim('_')->limit(30, '')->value() ?: 'role';
        $base = $key;
        for ($i = 2; DB::table('access_roles')->where('key', $key)->exists(); $i++) {
            $key = $base.'_'.$i;
        }
        DB::table('access_roles')->insert([
            'key' => $key, 'label' => $data['label'], 'description' => $data['description'] ?? null, 'rank' => $data['rank'],
            'permissions' => json_encode(array_values($data['permissions'] ?? [])), 'is_system' => false,
            'created_at' => now(), 'updated_at' => now(),
        ]);
        RoleCatalog::refresh();

        return $this->index();
    }

    public function update(Request $request, string $key)
    {
        $this->authorizeIn('roles.manage');
        $this->superOnly();
        $this->needTable();
        $row = DB::table('access_roles')->where('key', $key)->first() ?? abort(404);
        $data = $this->validated($request, $row);
        $values = ['label' => $data['label'], 'description' => $data['description'] ?? null, 'updated_at' => now()];
        if ($key !== RoleCatalog::SUPER) {
            $values['rank'] = $data['rank'];
            $values['permissions'] = json_encode(array_values($data['permissions'] ?? []));
        }
        DB::table('access_roles')->where('key', $key)->update($values);
        RoleCatalog::refresh();

        return $this->index();
    }

    public function destroy(string $key)
    {
        $this->authorizeIn('roles.manage');
        $this->superOnly();
        $this->needTable();
        $row = DB::table('access_roles')->where('key', $key)->first() ?? abort(404);
        if ($row->is_system) {
            throw new ApiException('SYSTEM_ROLE', 'Built-in roles cannot be deleted. Change what they can do instead.', 422);
        }
        if (RoleAssignment::query()->active()->where('role', $key)->exists()) {
            throw new ApiException('ROLE_IN_USE', 'People still have this role. End their roles first (Admins and roles).', 422);
        }
        DB::table('access_roles')->where('key', $key)->delete();
        RoleCatalog::refresh();

        return $this->index();
    }

    private function validated(Request $request, ?object $row): array
    {
        $isSuper = $row?->key === RoleCatalog::SUPER;

        return $request->validate([
            'label' => ['required', 'string', 'min:2', 'max:60', Rule::unique('access_roles', 'label')->ignore($row?->id)],
            'description' => ['nullable', 'string', 'max:200'],
            // Below Super Admin (100): rank decides who may give which role.
            'rank' => [$isSuper ? 'nullable' : 'required', 'integer', 'min:1', 'max:99'],
            'permissions' => ['nullable', 'array'],
            'permissions.*' => ['string', Rule::in(RoleCatalog::permissionKeys())],
        ], ['rank.max' => 'Rank must be below Super Admin (100).']);
    }

    private function needTable(): void
    {
        if (! \Illuminate\Support\Facades\Schema::hasTable('access_roles')) {
            throw new ApiException('SETUP_NEEDED', 'Run php artisan migrate on the server to edit roles.', 503);
        }
    }

    /**
     * Only a Super Admin may create or change roles. Otherwise anyone given "Edit roles" could
     * raise their own role's rank or permissions and make themselves all-powerful.
     */
    private function superOnly(): void
    {
        $isSuper = RoleAssignment::active()->where('user_id', request()->user()->id)->where('role', RoleCatalog::SUPER)->exists();
        if (! $isSuper) {
            throw new ApiException('SUPER_ADMIN_ONLY', 'Only a Super Admin can create or change roles.', 403);
        }
    }
}
