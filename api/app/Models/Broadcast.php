<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;

class Broadcast extends Model
{
    protected $fillable = ['title', 'body', 'group', 'org_unit_id', 'recipients', 'pushed', 'push_failed', 'sent_by', 'image_path', 'link'];

    /** A lasting public address for the picture: phones fetch it when the notification arrives, maybe hours later. */
    public function imageUrl(): ?string
    {
        return $this->image_path ? route('media.broadcast', ['broadcast' => $this->id, 'v' => substr(sha1($this->image_path), 0, 8)]) : null;
    }

    public function sender(): BelongsTo
    {
        return $this->belongsTo(User::class, 'sent_by');
    }

    public function orgUnit(): BelongsTo
    {
        return $this->belongsTo(OrgUnit::class);
    }
}
