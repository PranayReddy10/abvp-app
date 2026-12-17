<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;
use Illuminate\Database\Eloquent\Relations\HasMany;

class WhatsAppCampaign extends Model
{
    protected $table = 'whatsapp_campaigns';

    protected $fillable = ['template', 'language', 'category', 'preview', 'values', 'header_url', 'audience', 'group', 'org_unit_id', 'status',
        'recipients', 'sent', 'delivered', 'read', 'failed', 'skipped', 'last_error', 'sent_by', 'finished_at'];

    protected function casts(): array
    {
        return ['values' => 'array', 'finished_at' => 'datetime'];
    }

    public function sender(): BelongsTo
    {
        return $this->belongsTo(User::class, 'sent_by');
    }

    public function orgUnit(): BelongsTo
    {
        return $this->belongsTo(OrgUnit::class);
    }

    public function messages(): HasMany
    {
        return $this->hasMany(WhatsAppMessage::class, 'whatsapp_campaign_id');
    }

    /** Recounts the messages by status. Delivered includes read; sent includes both. */
    public function recount(): void
    {
        $n = $this->messages()->selectRaw('status, count(*) n')->groupBy('status')->pluck('n', 'status');
        $read = (int) ($n['read'] ?? 0);
        $delivered = (int) ($n['delivered'] ?? 0) + $read;
        $this->forceFill([
            'sent' => (int) ($n['sent'] ?? 0) + $delivered, 'delivered' => $delivered, 'read' => $read,
            'failed' => (int) ($n['failed'] ?? 0), 'skipped' => (int) ($n['skipped'] ?? 0),
        ]);
        if ($this->status === 'sending' && (int) ($n['pending'] ?? 0) === 0) {
            $this->forceFill(['status' => 'sent', 'finished_at' => now()]);
        }
        $this->save();
    }
}
