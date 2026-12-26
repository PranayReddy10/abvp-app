<?php

namespace App\Http\Controllers\Api\V1\Admin;

use App\Http\Controllers\Controller;
use App\Models\DeviceToken;
use App\Models\Setting;
use App\Services\Push;
use App\Support\ApiException;
use Illuminate\Http\Request;

/** Settings → Push notifications: the Firebase service-account key, phone count, and a test push. */
class PushController extends Controller
{
    public function show()
    {
        $this->authorizeIn('settings.manage');
        $c = Push::credentials();

        return $this->ok([
            'enabled' => $c !== null,
            'project_id' => $c['project_id'] ?? null,
            'client_email' => $c['client_email'] ?? null,
            'devices' => DeviceToken::count(),
            'people' => DeviceToken::distinct('user_id')->count('user_id'),
            'app_project_id' => Setting::value('firebase.project_id'),
        ]);
    }

    public function update(Request $request)
    {
        $this->authorizeIn('settings.manage');
        $data = $request->validate(['service_account' => ['nullable', 'string', 'max:20000']]);
        $raw = trim((string) ($data['service_account'] ?? ''));
        if ($raw === '') {
            Setting::putMany(['push.service_account_secret' => null], $request->user()->id);

            return $this->show();
        }
        $j = json_decode($raw, true);
        if (! is_array($j) || ($j['type'] ?? '') !== 'service_account' || empty($j['private_key']) || empty($j['client_email']) || empty($j['project_id'])) {
            throw new ApiException('BAD_KEY', 'Paste the whole service-account JSON file from Firebase → Project settings → Service accounts → Generate new private key.', 422);
        }
        $app = Setting::value('firebase.project_id');
        if ($app && $app !== $j['project_id']) {
            throw new ApiException('OTHER_PROJECT', "This key is for the Firebase project “{$j['project_id']}”, but the app uses “{$app}”. Download the key from the same project.", 422);
        }
        Setting::putMany(['push.service_account_secret' => json_encode([
            'project_id' => $j['project_id'], 'client_email' => $j['client_email'], 'private_key' => $j['private_key'],
        ])], $request->user()->id);

        return $this->show();
    }

    /** Push to the admin's own phones, to check everything end to end. */
    public function test(Request $request)
    {
        $this->authorizeIn('settings.manage');
        if (! DeviceToken::where('user_id', $request->user()->id)->exists()) {
            throw new ApiException('NO_DEVICE', 'Sign in to the ABVP Connect app on your phone (and allow notifications) first, then try again.', 422);
        }
        $r = Push::send([$request->user()->id], 'Test notification 🔔', 'Push notifications from ABVP Connect are working.', ['type' => 'test']);
        if ($r['error']) {
            throw new ApiException('PUSH_FAILED', $r['error'], 422);
        }

        return $this->ok($r + ['phones' => DeviceToken::where('user_id', $request->user()->id)->count()]);
    }
}
