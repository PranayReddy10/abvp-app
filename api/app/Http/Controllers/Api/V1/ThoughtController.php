<?php

namespace App\Http\Controllers\Api\V1;

use App\Http\Controllers\Controller;
use App\Models\DailyThought;

/** Thought for today: the admin's one for today's date, or null (the app and website then show their own). */
class ThoughtController extends Controller
{
    public function today()
    {
        $t = DailyThought::whereDate('on_date', DailyThought::today())->first();

        return $this->ok($t ? ['text' => $t->text, 'by' => $t->by, 'date' => $t->on_date->toDateString()] : null);
    }
}
