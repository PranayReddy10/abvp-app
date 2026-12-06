<?php

namespace App\Http\Controllers\Api\V1\Admin;

use App\Support\ApiException;
use App\Http\Controllers\Controller;
use App\Models\DailyThought;
use Illuminate\Http\Request;

/**
 * Settings → Thought for today. An admin writes a thought for a date; on that date the app and
 * website show it. On every other date they keep showing their own thought, a new one each day.
 */
class ThoughtController extends Controller
{
    public function index()
    {
        $this->authorizeIn('settings.manage');
        $today = DailyThought::today();

        return $this->ok([
            'today' => $today,
            // Coming ones first, then the last 30 days that have passed.
            'items' => DailyThought::whereDate('on_date', '>=', $today)->orderBy('on_date')->get()
                ->concat(DailyThought::whereDate('on_date', '<', $today)->orderByDesc('on_date')->limit(30)->get())
                ->map->toCard()->values(),
        ]);
    }

    public function store(Request $request)
    {
        $this->authorizeIn('settings.manage');
        $data = $this->valid($request);
        if (DailyThought::whereDate('on_date', $data['date'])->exists()) {
            throw new ApiException('THOUGHT_EXISTS', 'There is already a thought for this date. Edit that one instead.', 422);
        }
        $t = DailyThought::create(['on_date' => $data['date'], 'text' => $data['text'], 'by' => $data['by'] ?? null, 'created_by' => $request->user()->id]);

        return $this->ok($t->toCard());
    }

    public function update(Request $request, DailyThought $thought)
    {
        $this->authorizeIn('settings.manage');
        $data = $this->valid($request);
        if (DailyThought::whereDate('on_date', $data['date'])->whereKeyNot($thought->id)->exists()) {
            throw new ApiException('THOUGHT_EXISTS', 'There is already a thought for this date.', 422);
        }
        $thought->update(['on_date' => $data['date'], 'text' => $data['text'], 'by' => $data['by'] ?? null]);

        return $this->ok($thought->fresh()->toCard());
    }

    public function destroy(DailyThought $thought)
    {
        $this->authorizeIn('settings.manage');
        $thought->delete();

        return $this->ok(['deleted' => true]);
    }

    private function valid(Request $request): array
    {
        $data = $request->validate([
            'date' => ['required', 'date_format:Y-m-d'],
            'text' => ['required', 'string', 'max:500'],
            'by' => ['nullable', 'string', 'max:120'],
        ]);
        $data['text'] = trim($data['text']);
        $data['by'] = trim((string) ($data['by'] ?? '')) ?: null;

        return $data;
    }
}
