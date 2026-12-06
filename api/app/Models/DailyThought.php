<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;

/** An admin's thought for one date (India time). */
class DailyThought extends Model
{
    protected $fillable = ['on_date', 'text', 'by', 'created_by'];

    protected $casts = ['on_date' => 'date:Y-m-d'];

    /** Today in India, where the members are. */
    public static function today(): string
    {
        return now('Asia/Kolkata')->toDateString();
    }

    public function toCard(): array
    {
        return ['id' => $this->id, 'date' => $this->on_date->toDateString(), 'text' => $this->text, 'by' => $this->by];
    }
}
