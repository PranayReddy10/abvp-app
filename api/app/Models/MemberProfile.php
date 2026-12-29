<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;

class MemberProfile extends Model
{
    public const STATUS_DRAFT = 'draft';
    public const STATUS_SUBMITTED = 'submitted';
    public const STATUS_MORE_INFO = 'more_info_required';
    public const STATUS_APPROVED = 'approved';
    public const STATUS_REJECTED = 'rejected';
    public const STATUS_SUSPENDED = 'suspended';

    public const BLOOD_GROUPS = ['A+', 'A-', 'B+', 'B-', 'AB+', 'AB-', 'O+', 'O-'];

    protected $fillable = [
        'blood_group',
        'public_profile',
        'full_name', 'gender', 'date_of_birth', 'org_unit_id', 'institution', 'course',
        'study_year', 'bio', 'languages', 'skills', 'links', 'privacy', 'instagram', 'facebook', 'journey',
    ];

    protected function casts(): array
    {
        return [
            'date_of_birth' => 'date',
            'public_profile' => 'boolean',
            'approved_at' => 'datetime',
            'verified_at' => 'datetime',
            'languages' => 'array',
            'skills' => 'array',
            'links' => 'array',
            'privacy' => 'array',
            'journey' => 'array',
        ];
    }

    protected static function booted(): void
    {
        // Every profile gets a username (Instagram-style) the first time it is saved with a name.
        static::saving(function (MemberProfile $p) {
            if (! $p->username && $p->full_name) {
                $p->username = \App\Support\Username::suggest($p->full_name, $p->id);
            }
        });
    }

    /** Find a profile by @username or by ABVP member number. */
    public static function findByHandle(string $handle, $query = null): ?self
    {
        $q = $query ?? static::query();
        $h = trim($handle);
        if (str_starts_with($h, '@') || ! preg_match('/^ABVP-/i', $h)) {
            return (clone $q)->where('username', \App\Support\Username::clean($h))->first()
                ?? (clone $q)->where('member_id', $h)->first();
        }

        return (clone $q)->where('member_id', $h)->first();
    }

    /** abvpconnect.org/@username – the member number link if there is no username yet. */
    public function profilePath(): string
    {
        return $this->username ? '/@'.$this->username : '/people/'.rawurlencode((string) $this->member_id);
    }

    public function user(): BelongsTo
    {
        return $this->belongsTo(User::class);
    }

    public function orgUnit(): BelongsTo
    {
        return $this->belongsTo(OrgUnit::class);
    }

    public function isVerified(): bool
    {
        return $this->verified_at !== null && $this->membership_status === self::STATUS_APPROVED;
    }

    /** "Active now" is hidden until the person turns it on (off by default). */
    public function showsActivity(): bool
    {
        return (bool) ($this->privacy['show_activity'] ?? false);
    }

    /** Members may schedule a video call with me only if I turn it on (off by default). */
    public function allowsCalls(): bool
    {
        return (bool) ($this->privacy['allow_calls'] ?? false);
    }

    public function privacyFor(string $field): string
    {
        return $this->privacy[$field] ?? config("abvp.privacy_defaults.$field", 'nobody');
    }
}
