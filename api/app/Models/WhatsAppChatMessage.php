<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;

class WhatsAppChatMessage extends Model
{
    protected $table = 'whatsapp_chat_messages';

    protected $fillable = ['whatsapp_chat_id', 'direction', 'type', 'body', 'media_id', 'media_path', 'media_mime', 'media_name', 'wamid', 'status', 'error', 'sent_by', 'created_at'];

    public function chat(): BelongsTo
    {
        return $this->belongsTo(WhatsAppChat::class, 'whatsapp_chat_id');
    }

    public function sender(): BelongsTo
    {
        return $this->belongsTo(User::class, 'sent_by');
    }
}
