<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;

class DirectEmail extends Model
{
    protected $fillable = ['to_email', 'user_id', 'subject', 'body', 'button_label', 'button_url', 'status', 'error', 'sent_by'];

    public function user(): BelongsTo
    {
        return $this->belongsTo(User::class);
    }

    public function sender(): BelongsTo
    {
        return $this->belongsTo(User::class, 'sent_by');
    }
}
