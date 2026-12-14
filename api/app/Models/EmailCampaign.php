<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;
use Illuminate\Database\Eloquent\Relations\HasMany;

class EmailCampaign extends Model
{
    protected $fillable = ['subject', 'body', 'button_label', 'button_url', 'group', 'org_unit_id', 'status', 'recipients', 'sent', 'failed', 'skipped', 'sent_by', 'finished_at'];

    protected function casts(): array
    {
        return ['finished_at' => 'datetime'];
    }

    public function sender(): BelongsTo
    {
        return $this->belongsTo(User::class, 'sent_by');
    }

    public function orgUnit(): BelongsTo
    {
        return $this->belongsTo(OrgUnit::class);
    }

    public function recipientRows(): HasMany
    {
        return $this->hasMany(EmailCampaignRecipient::class);
    }
}
