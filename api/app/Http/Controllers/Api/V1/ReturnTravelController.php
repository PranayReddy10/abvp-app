<?php

namespace App\Http\Controllers\Api\V1;

use App\Http\Controllers\Controller;
use App\Models\Event;
use App\Models\EventTravel;
use App\Models\GuideItem;
use App\Support\ApiException;
use Carbon\Carbon;
use Illuminate\Http\Request;

/**
 * The return travel form, opened by admin near the end of the conference: when and how each
 * person goes back, from where, and whether they need a drop to the station, bus stand or airport.
 */
class ReturnTravelController extends Controller
{
    public function show(Request $request, Event $event)
    {
        abort_unless($event->status === 'published', 404);
        $t = EventTravel::where('event_id', $event->id)->where('user_id', $request->user()->id)->first();

        return $this->ok([
            'event' => ['id' => $event->id, 'title' => $event->title, 'starts_at' => $event->starts_at->toIso8601String(), 'ends_at' => $event->ends_at->toIso8601String()],
            'open' => $this->isOpen($event),
            'form' => $t?->return_submitted_at ? self::present($t) : null,
            // From the delegate form, so most people only confirm it.
            'prefill' => $t ? ['return_at' => $t->departing_at?->toIso8601String(), 'return_mode' => $t->mode !== 'own' ? $t->mode : 'own', 'return_reference' => null] : null,
            'options' => [
                'modes' => collect(DelegateController::MODES)->map(fn ($l, $k) => ['key' => $k, 'label' => $l])->values(),
                'points' => GuideItem::where('event_id', $event->id)->where('kind', 'arrival')->orderBy('sort')->pluck('title'),
            ],
        ]);
    }

    public function save(Request $request, Event $event)
    {
        abort_unless($event->status === 'published', 404);
        if (! $this->isOpen($event)) {
            throw new ApiException('RETURN_FORM_CLOSED', 'The return travel form is not open right now.', 403);
        }
        $data = $request->validate([
            'return_at' => ['required', 'date'],
            'return_mode' => ['required', 'in:'.implode(',', array_keys(DelegateController::MODES))],
            'return_reference' => ['nullable', 'string', 'max:60'],
            'return_point' => ['nullable', 'required_unless:return_mode,own', 'string', 'max:120'],
            'needs_drop' => ['sometimes', 'boolean'],
            'return_notes' => ['nullable', 'string', 'max:300'],
        ], ['return_point.required_unless' => 'Choose where you leave from.']);

        $at = Carbon::parse($data['return_at'])->utc();
        $t = EventTravel::firstOrNew(['event_id' => $event->id, 'user_id' => $request->user()->id]);
        if (! $t->exists) {
            $t->mode = $data['return_mode']; // the column is required; arrival details stay empty
        }
        $drop = $data['return_mode'] !== 'own' && ($data['needs_drop'] ?? true);
        $t->fill([
            'return_at' => $at,
            'departing_at' => $at, // keep the delegate form's departure in step
            'return_mode' => $data['return_mode'],
            'return_reference' => $data['return_reference'] ?? null,
            'return_point' => $data['return_mode'] === 'own' ? null : ($data['return_point'] ?? null),
            'needs_drop' => $drop,
            'return_notes' => $data['return_notes'] ?? null,
            'return_submitted_at' => now(),
        ]);
        if (! $drop && $t->drop_status !== 'dropped') {
            $t->drop_status = 'none';
        }
        $t->save();

        return $this->ok(self::present($t->fresh()));
    }

    public static function present(EventTravel $t): array
    {
        return [
            'return_at' => $t->return_at?->toIso8601String(),
            'return_mode' => $t->return_mode,
            'return_reference' => $t->return_reference,
            'return_point' => $t->return_point,
            'needs_drop' => (bool) $t->needs_drop,
            'drop_status' => $t->drop_status,
            'return_notes' => $t->return_notes,
            'submitted_at' => $t->return_submitted_at?->toIso8601String(),
        ];
    }

    private function isOpen(Event $event): bool
    {
        return (bool) $event->return_form_open && $event->ends_at->isFuture();
    }
}
