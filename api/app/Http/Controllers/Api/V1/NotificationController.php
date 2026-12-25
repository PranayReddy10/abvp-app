<?php

namespace App\Http\Controllers\Api\V1;

use App\Http\Controllers\Controller;
use App\Models\AppNotification;
use Illuminate\Http\Request;

class NotificationController extends Controller
{
    public function index(Request $request)
    {
        $items = AppNotification::where('user_id', $request->user()->id)->latest('id')->limit(50)->get();
        // Who did it (followed, replied, reposted, tagged): their photo shows next to it.
        $actors = \App\Models\MemberProfile::whereIn('user_id', $items->pluck('data.actor_id')->filter()->unique())->get()->keyBy('user_id');

        return $this->ok($items->map(fn (AppNotification $n) => [
            'actor' => ($p = $actors->get($n->data['actor_id'] ?? 0)) ? [
                'name' => $p->full_name,
                'photo_url' => $p->photo_path ? \App\Support\MediaUrl::make('media.photo', ['profile' => $p->id], $p->photo_path, 60) : null,
                'verified' => $p->isVerified(),
            ] : null,
            'id' => $n->id,
            'type' => $n->type,
            'title' => $n->title,
            'body' => $n->body,
            'data' => (object) ($n->data ?: []), // always a JSON object, never []
            'is_read' => $n->read_at !== null,
            'at' => $n->created_at?->toIso8601String(),
        ]), meta: ['unread' => AppNotification::where('user_id', $request->user()->id)->whereNull('read_at')->count()]);
    }

    public function readAll(Request $request)
    {
        AppNotification::where('user_id', $request->user()->id)->whereNull('read_at')->update(['read_at' => now()]);

        return $this->ok(['unread' => 0]);
    }

    /** Remove one of my notifications. */
    public function destroy(Request $request, int $id)
    {
        AppNotification::where('user_id', $request->user()->id)->whereKey($id)->delete();

        return $this->ok(['deleted' => true]);
    }

    /** Clear my notifications: all of them, or only the read ones (?only=read). */
    public function clear(Request $request)
    {
        $q = AppNotification::where('user_id', $request->user()->id);
        if ($request->query('only') === 'read') {
            $q->whereNotNull('read_at');
        }

        return $this->ok(['deleted' => $q->delete()]);
    }
}
