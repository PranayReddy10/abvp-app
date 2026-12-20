<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;
use Illuminate\Database\Eloquent\Relations\HasMany;

class WhatsAppChat extends Model
{
    protected $table = 'whatsapp_chats';

    protected $fillable = ['mobile', 'user_id', 'name', 'last_preview', 'last_message_at', 'last_inbound_at', 'unread'];

    protected function casts(): array
    {
        return ['last_message_at' => 'datetime', 'last_inbound_at' => 'datetime'];
    }

    public function user(): BelongsTo
    {
        return $this->belongsTo(User::class);
    }

    public function messages(): HasMany
    {
        return $this->hasMany(WhatsAppChatMessage::class, 'whatsapp_chat_id');
    }

    /** Free-form replies are allowed for 24 hours after their last message; after that only templates. */
    public function windowEndsAt(): ?\Illuminate\Support\Carbon
    {
        return $this->last_inbound_at?->copy()->addDay();
    }

    public function windowOpen(): bool
    {
        return $this->windowEndsAt()?->isFuture() ?? false;
    }
}
