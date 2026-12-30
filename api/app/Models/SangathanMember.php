<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;

class SangathanMember extends Model
{
    protected $fillable = ['user_id', 'org_unit_id', 'post_id', 'team_id', 'team_role', 'term', 'added_by'];

    public function user(): BelongsTo
    {
        return $this->belongsTo(User::class);
    }

    public function orgUnit(): BelongsTo
    {
        return $this->belongsTo(OrgUnit::class);
    }

    public function post(): BelongsTo
    {
        return $this->belongsTo(SangathanPost::class, 'post_id');
    }

    public function team(): BelongsTo
    {
        return $this->belongsTo(SangathanTeam::class, 'team_id');
    }
}
