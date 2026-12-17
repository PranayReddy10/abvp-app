<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Factories\HasFactory;
use Illuminate\Database\Eloquent\Relations\BelongsToMany;
use Illuminate\Database\Eloquent\Relations\HasMany;
use Illuminate\Database\Eloquent\Relations\HasOne;
use Illuminate\Foundation\Auth\User as Authenticatable;
use Illuminate\Notifications\Notifiable;
use Laravel\Sanctum\HasApiTokens;

class User extends Authenticatable
{
    use HasApiTokens, HasFactory, Notifiable;

    // Mirror the database defaults so a freshly created user is not read as blank.
    /** New sign-ups get "Email me updates" on until they switch it off. */
    protected $attributes = ['locale' => 'en', 'status' => 'active', 'email_updates' => true];

    protected $fillable = ['name', 'mobile', 'email', 'locale', 'status', 'mobile_verified_at', 'last_login_at', 'prant', 'institution', 'occupation', 'gender'];

    protected $hidden = ['password', 'remember_token'];

    protected static function booted(): void
    {
        // A changed email must be verified again, unless Google or Apple already proved it.
        static::saving(function (User $u) {
            if ($u->isDirty(['email', 'google_email', 'apple_email'])) {
                $email = strtolower(trim((string) $u->email));
                $proven = $email !== '' && in_array($email, [strtolower((string) $u->google_email), strtolower((string) $u->apple_email)], true);
                if ($proven) {
                    $u->email_verified_at ??= now();
                } elseif ($u->isDirty('email')) {
                    $u->email_verified_at = null;
                }
            }
        });
    }

    protected function casts(): array
    {
        return [
            'mobile_verified_at' => 'datetime',
            'email_verified_at' => 'datetime',
            'last_login_at' => 'datetime',
            'last_seen_at' => 'datetime',
            'email_updates' => 'boolean',
            'email_updates_at' => 'datetime',
            'welcome_emailed_at' => 'datetime',
            'password' => 'hashed',
            'password_set_at' => 'datetime',
        ];
    }

    public function profile(): HasOne
    {
        return $this->hasOne(MemberProfile::class);
    }

    public function application(): HasOne
    {
        return $this->hasOne(MembershipApplication::class)->latestOfMany();
    }

    public function vibhags(): BelongsToMany
    {
        return $this->belongsToMany(Vibhag::class, 'member_vibhag')->withPivot('joined_at');
    }

    public function registrations(): HasMany
    {
        return $this->hasMany(EventRegistration::class);
    }

    public function roleAssignments(): HasMany
    {
        return $this->hasMany(RoleAssignment::class);
    }

    public function responsibilities(): HasMany
    {
        return $this->hasMany(Responsibility::class)->orderByDesc('starts_on');
    }

    /** Role assignments in force today. */
    public function activeRoles()
    {
        return $this->roleAssignments()->active()->with('orgUnit')->get();
    }

    public function isApprovedMember(): bool
    {
        return $this->profile?->membership_status === MemberProfile::STATUS_APPROVED;
    }
}
