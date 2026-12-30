<?php

namespace App\Http\Controllers\Api\V1;

use App\Http\Controllers\Controller;
use App\Models\OrgUnit;
use App\Services\Sangathan;
use App\Support\ApiException;
use Illuminate\Http\Request;

/** The organisation tree for karyakartas: names, photos and dayitva only (no phone numbers). */
class SangathanController extends Controller
{
    public function __construct(private Sangathan $sangathan) {}

    public function index(Request $request)
    {
        $user = $request->user();
        if (! $this->sangathan->canSee($user)) {
            throw new ApiException('NOT_KARYAKARTA', 'The Sangathan team is only for karyakartas with a dayitva.', 403);
        }
        $national = Sangathan::national();

        return $this->ok([
            'term' => Sangathan::term(),
            'kendriya' => $national ? $this->visible($user, $this->sangathan->node($national)) : null,
            'home' => $this->sangathan->homeUnits($user)->map(fn ($u) => ['id' => $u->id, 'name' => $u->name, 'type' => $u->type])->values(),
        ]);
    }

    public function show(Request $request, OrgUnit $unit)
    {
        $user = $request->user();
        if (! $this->sangathan->canOpen($user, $unit)) {
            throw new ApiException('FORBIDDEN_SCOPE', 'This part of the Sangathan is not open to you.', 403);
        }

        return $this->ok($this->visible($user, $this->sangathan->node($unit)));
    }

    /** Only list the parts below this unit that the person may open (a karyakarta sees their own prant). */
    private function visible($user, array $node): array
    {
        $ids = collect($node['children'])->pluck('id');
        $units = OrgUnit::whereIn('id', $ids)->get()->keyBy('id');
        $node['children'] = collect($node['children'])->filter(fn ($c) => $this->sangathan->canOpen($user, $units[$c['id']]))->values()->all();

        return $node;
    }
}
