<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;

class SangathanRequest extends Model
{
    protected $fillable = ['user_id', 'subject_user_id', 'kind', 'org_unit_id', 'post_id', 'team_id', 'team_role', 'sangathan_member_id', 'summary', 'note', 'status', 'admin_note', 'reviewed_by', 'reviewed_at', 'term'];

    protected $casts = ['reviewed_at' => 'datetime'];

    public function requester(): BelongsTo
    {
        return $this->belongsTo(User::class, 'user_id');
    }

    public function subject(): BelongsTo
    {
        return $this->belongsTo(User::class, 'subject_user_id');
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

    /** How the request reads in lists: what, where, for whom. */
    public function present(bool $admin = false): array
    {
        $who = $this->subject?->profile;
        $req = $this->requester?->profile;

        return array_filter([
            'id' => $this->id,
            'kind' => $this->kind,
            'status' => $this->status,
            'summary' => $this->summary,
            'person' => $who ? ['name' => $who->full_name, 'member_id' => $who->member_id, 'username' => $who->username] : null,
            'requested_by' => $admin && $req ? ['name' => $req->full_name, 'member_id' => $req->member_id, 'username' => $req->username] : null,
            'for_self' => $this->user_id === $this->subject_user_id,
            'area' => $this->orgUnit?->label() ?: ($this->orgUnit ? 'Bharat' : null),
            'note' => $this->note,
            'admin_note' => $this->admin_note,
            'term' => $this->term,
            'created_at' => $this->created_at?->toIso8601String(),
            'reviewed_at' => $this->reviewed_at?->toIso8601String(),
        ], fn ($v) => $v !== null);
    }
}
