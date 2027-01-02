<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;

/** A message in the official ABVP Connect chat (one way, to every member). */
class ChatAnnouncement extends Model
{
    protected $fillable = ['body', 'link_url', 'link_label', 'image_path', 'sent_by', 'notified', 'pushed'];

    protected $casts = ['notified' => 'boolean'];

    public function sender()
    {
        return $this->belongsTo(User::class, 'sent_by');
    }

    public function imageUrl(): ?string
    {
        return $this->image_path
            ? route('media.chat-announcement', ['announcement' => $this->id, 'v' => substr(sha1($this->image_path), 0, 8)])
            : null;
    }

    public function toApp(): array
    {
        return [
            'id' => $this->id,
            'body' => $this->body,
            'link_url' => $this->link_url,
            'link_label' => $this->link_url ? ($this->link_label ?: 'Open link') : null,
            'image_url' => $this->imageUrl(),
            'at' => $this->created_at?->toIso8601String(),
        ];
    }
}
