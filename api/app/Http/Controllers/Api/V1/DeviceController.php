<?php

namespace App\Http\Controllers\Api\V1;

use App\Http\Controllers\Controller;
use App\Models\DeviceToken;
use Illuminate\Http\Request;

/** The app registers its push token after sign-in and removes it on sign-out. */
class DeviceController extends Controller
{
    public function store(Request $request)
    {
        $data = $request->validate([
            'token' => ['required', 'string', 'min:20', 'max:512'],
            'platform' => ['nullable', 'in:android,ios,web'],
        ]);
        // A token belongs to one phone: if someone else signed in there before, it moves to this person.
        DeviceToken::updateOrCreate(['token' => $data['token']], [
            'user_id' => $request->user()->id, 'platform' => $data['platform'] ?? 'android', 'last_used_at' => now(),
        ]);

        return $this->ok(['registered' => true]);
    }

    public function destroy(Request $request)
    {
        $data = $request->validate(['token' => ['required', 'string', 'max:512']]);
        DeviceToken::where('token', $data['token'])->where('user_id', $request->user()->id)->delete();

        return $this->ok(['removed' => true]);
    }
}
