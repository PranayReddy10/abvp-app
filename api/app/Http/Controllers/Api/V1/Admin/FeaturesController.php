<?php

namespace App\Http\Controllers\Api\V1\Admin;

use App\Http\Controllers\Controller;
use App\Models\Setting;
use Illuminate\Http\Request;

/** Settings → Website → Features: switch parts of the app and website on or off. */
class FeaturesController extends Controller
{
    public function show()
    {
        $this->authorizeIn('settings.manage');

        return $this->ok(['journey' => \App\Support\Journey::enabled()]);
    }

    public function update(Request $request)
    {
        $this->authorizeIn('settings.manage');
        $data = $request->validate(['journey' => ['required', 'boolean']]);
        Setting::putMany(['features.journey' => $data['journey'] ? '1' : '0'], $request->user()->id);

        return $this->show();
    }
}
