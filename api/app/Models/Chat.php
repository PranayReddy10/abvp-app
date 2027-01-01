<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\HasMany;

class Chat extends Model
{
    protected $guarded = [];

    protected $casts = ['last_message_at' => 'datetime'];

    public function messages(): HasMany
    {
        return $this->hasMany(ChatMessage::class);
    }

    public function otherId(int $me): int
    {
        return $this->user_a_id === $me ? $this->user_b_id : $this->user_a_id;
    }

    public function hasMember(int $userId): bool
    {
        return $this->user_a_id === $userId || $this->user_b_id === $userId;
    }
}
