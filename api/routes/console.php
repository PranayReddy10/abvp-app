<?php

use App\Models\OtpCode;
use Illuminate\Support\Facades\Schedule;

// Hostinger cron runs `php artisan schedule:run` every minute.
Schedule::call(fn () => OtpCode::where('created_at', '<', now()->subDay())->delete())->daily();
Schedule::command('sanctum:prune-expired --hours=24')->daily();
Schedule::command('abvp:meeting-reminders')->everyMinute()->withoutOverlapping();
// Welcome emails and email announcements, a batch every minute.
Schedule::command('abvp:send-member-emails')->everyMinute()->withoutOverlapping(10);
Schedule::command('abvp:send-whatsapp')->everyMinute()->withoutOverlapping(10);

// Live location is kept only briefly: points are deleted a day after sharing ends.
Schedule::command('abvp:prune-locations')->hourly();
