<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;

class ChatMessage extends Model
{
    public const UPDATED_AT = null;

    protected $guarded = [];

    // The text is encrypted at rest with the app key (APP_KEY): a copy of the database alone
    // cannot be read. Changing APP_KEY makes old messages unreadable, so never rotate it casually.
    protected $casts = ['body' => 'encrypted', 'deleted_at' => 'datetime', 'created_at' => 'datetime'];

    public function chat(): BelongsTo
    {
        return $this->belongsTo(Chat::class);
    }

    public function sender(): BelongsTo
    {
        return $this->belongsTo(User::class, 'sender_id');
    }

    public function post(): BelongsTo
    {
        return $this->belongsTo(Post::class);
    }

    public function sharedUser(): BelongsTo
    {
        return $this->belongsTo(User::class, 'shared_user_id');
    }
}
