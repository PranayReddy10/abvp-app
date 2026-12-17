<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;

class WhatsAppMessage extends Model
{
    protected $table = 'whatsapp_messages';

    public const CREATED_AT = null;

    protected $fillable = ['whatsapp_campaign_id', 'user_id', 'mobile', 'fields', 'status', 'wamid', 'error', 'sent_at'];

    /** Later statuses win: a late "sent" report never turns "read" back. */
    public const RANK = ['pending' => 0, 'sent' => 1, 'delivered' => 2, 'read' => 3, 'failed' => 4, 'skipped' => 4];

    protected function casts(): array
    {
        return ['fields' => 'array', 'sent_at' => 'datetime'];
    }

    public function campaign(): BelongsTo
    {
        return $this->belongsTo(WhatsAppCampaign::class, 'whatsapp_campaign_id');
    }

    public function user(): BelongsTo
    {
        return $this->belongsTo(User::class);
    }
}
