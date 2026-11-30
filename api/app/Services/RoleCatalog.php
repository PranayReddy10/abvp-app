<?php

namespace App\Services;

use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

/**
 * Roles and permissions edited in the admin panel (table access_roles) replace the defaults in
 * config/abvp.php at start-up, so every existing check keeps working. Super Admin always keeps
 * every permission, so nobody can lock the platform out.
 */
class RoleCatalog
{
    public const CACHE = 'access.roles';
    public const SUPER = 'super_admin';

    /** @var array<string, array<int, string>>|null the built-in permission map, before any override */
    private static ?array $defaults = null;

    public static function apply(): void
    {
        self::$defaults ??= config('abvp.permissions');
        $rows = rescue(fn () => Cache::rememberForever(self::CACHE, fn () => Schema::hasTable('access_roles')
            ? DB::table('access_roles')->orderByDesc('rank')->get()->map(fn ($r) => (array) $r)->all()
            : null), null, false);
        if (! $rows) {
            return;
        }

        $roles = [];
        $perms = array_fill_keys(self::permissionKeys(), []);
        foreach ($rows as $r) {
            $roles[$r['key']] = ['label' => $r['label'], 'rank' => (int) $r['rank'], 'description' => $r['description'], 'system' => (bool) $r['is_system']];
            $granted = $r['key'] === self::SUPER ? array_keys($perms) : (json_decode((string) $r['permissions'], true) ?: []);
            foreach ($granted as $p) {
                if (array_key_exists($p, $perms)) {
                    $perms[$p][] = $r['key'];
                }
            }
        }
        config(['abvp.roles' => $roles, 'abvp.permissions' => $perms]);
    }

    /** Every permission the platform knows. */
    public static function permissionKeys(): array
    {
        return array_values(array_unique([...array_keys(self::$defaults ?? config('abvp.permissions')), ...array_keys(config('abvp.permission_info', []))]));
    }

    public static function refresh(): void
    {
        Cache::forget(self::CACHE);
        self::apply();
    }
}
