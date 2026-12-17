<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;

class WhatsAppOptOut extends Model
{
    protected $table = 'whatsapp_opt_outs';

    public const UPDATED_AT = null;

    protected $fillable = ['mobile'];
}
