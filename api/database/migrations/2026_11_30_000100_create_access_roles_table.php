<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

/** Roles and what each can do, editable in the admin panel. Filled with today's built-in roles. */
return new class extends Migration
{
    public function up(): void
    {
        if (! Schema::hasTable('access_roles')) {
            Schema::create('access_roles', function (Blueprint $t) {
                $t->id();
                $t->string('key', 40)->unique();
                $t->string('label', 60);
                $t->string('description', 200)->nullable();
                $t->unsignedSmallInteger('rank');
                $t->json('permissions');
                $t->boolean('is_system')->default(false);
                $t->timestamps();
            });
        }
        if (DB::table('access_roles')->exists()) {
            return;
        }
        $perms = config('abvp.permissions');
        foreach (config('abvp.roles') as $key => $role) {
            DB::table('access_roles')->insert([
                'key' => $key, 'label' => $role['label'], 'rank' => $role['rank'], 'is_system' => true,
                'permissions' => json_encode(array_values(array_keys(array_filter($perms, fn ($roles) => in_array($key, $roles, true))))),
                'created_at' => now(), 'updated_at' => now(),
            ]);
        }
    }

    public function down(): void
    {
        Schema::dropIfExists('access_roles');
    }
};
