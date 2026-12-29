<?php

namespace App\Http\Controllers\Api\V1;

use App\Http\Controllers\Controller;
use App\Http\Resources\ProfileResource;
use App\Models\MemberProfile;
use App\Models\OrgUnit;
use App\Support\ApiException;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Storage;
use Illuminate\Support\Str;
use Illuminate\Validation\Rule;

class ProfileController extends Controller
{
    public function show(Request $request)
    {
        $profile = $request->user()->profile;

        return $this->ok($profile ? new ProfileResource($profile->load('orgUnit', 'user.vibhags', 'user.responsibilities')) : null);
    }

    /** Is this @username free? For the Edit profile screen while typing. */
    public function usernameCheck(Request $request)
    {
        $u = \App\Support\Username::clean((string) $request->query('u'));
        $mine = $request->user()->profile;
        if ($mine && $u === $mine->username) {
            return $this->ok(['username' => $u, 'available' => true, 'mine' => true]);
        }
        try {
            $this->checkUsername($u, $mine?->id);
        } catch (ApiException $e) {
            return $this->ok(['username' => $u, 'available' => false, 'message' => $e->getMessage(),
                // A reserved word (admin, abvp…) gets a suggestion from the person's name instead.
                'suggestion' => \App\Support\Username::suggest($u !== '' && ! in_array($u, \App\Support\Username::RESERVED, true) ? $u : ($mine?->full_name ?? 'member'), $mine?->id)]);
        }

        return $this->ok(['username' => $u, 'available' => true]);
    }

    private function checkUsername(string $u, ?int $profileId): void
    {
        if (strlen($u) < 3 || strlen($u) > 30) {
            throw new ApiException('USERNAME_INVALID', 'Use 3 to 30 characters.', 422);
        }
        if (! preg_match('/^[a-z0-9._]+$/', $u)) {
            throw new ApiException('USERNAME_INVALID', 'Use only letters, numbers, dots (.) and underscores (_).', 422);
        }
        if (! \App\Support\Username::valid($u)) {
            throw new ApiException('USERNAME_INVALID', in_array($u, \App\Support\Username::RESERVED, true)
                ? 'This username is reserved. Try another.'
                : 'A username cannot start or end with a dot, have two dots together, or be only numbers.', 422);
        }
        if (\App\Support\Username::taken($u, $profileId)) {
            throw new ApiException('USERNAME_TAKEN', "@$u is already taken. Try another.", 422);
        }
    }

    /** PUT /me/journey – "My ABVP journey": past work in ABVP and what they do now. */
    public function journey(Request $request)
    {
        if (! \App\Support\Journey::enabled()) {
            throw new ApiException('JOURNEY_OFF', 'ABVP journey is switched off right now.', 403);
        }
        $profile = $request->user()->profile;
        if (! $profile) {
            throw new ApiException('NO_PROFILE', 'Complete your profile first.', 422);
        }
        if ($request->boolean('clear')) {
            $profile->forceFill(['journey' => null])->save();
        } else {
            $v = $request->validate(\App\Support\Journey::rules());
            $profile->forceFill(['journey' => \App\Support\Journey::clean($v)])->save();
        }

        return $this->ok(new ProfileResource($profile->fresh()->load('orgUnit', 'user.vibhags', 'user.responsibilities')));
    }

    public function update(Request $request)
    {
        $user = $request->user();
        $profile = $user->profile;

        $data = $request->validate([
            'full_name' => [$profile ? 'sometimes' : 'required', 'string', 'min:2', 'max:120'],
            'gender' => ['nullable', 'in:male,female,other'],
            'date_of_birth' => ['nullable', 'date', 'before:-14 years', 'after:-60 years'],
            'org_unit_id' => ['sometimes', 'integer', Rule::exists('org_units', 'id')->where('is_active', true)],
            'institution' => ['nullable', 'string', 'max:160'],
            'course' => ['nullable', 'string', 'max:120'],
            'study_year' => ['nullable', 'string', 'max:16'],
            'bio' => ['nullable', 'string', 'max:500'],
            // Instagram-style @username for abvpconnect.org/@username.
            'username' => ['sometimes', 'string', 'max:31'],
            // Shown to people who are not signed in (name, photo, area, bio and public posts only).
            'public_profile' => ['sometimes', 'boolean'],
            'languages' => ['nullable', 'array', 'max:8'],
            'languages.*' => ['string', 'max:30'],
            'skills' => ['nullable', 'array', 'max:12'],
            'skills.*' => ['string', 'max:40'],
            'links' => ['nullable', 'array', 'max:5'],
            'links.*.label' => ['required_with:links', 'string', 'max:30'],
            'links.*.url' => ['required_with:links', 'url:https', 'max:255'],
            // A username, "@username" or a full link; we keep the username.
            'instagram' => ['sometimes', 'nullable', 'string', 'max:200'],
            'facebook' => ['sometimes', 'nullable', 'string', 'max:200'],
            'vibhag_ids' => ['nullable', 'array', 'max:10'],
            'vibhag_ids.*' => ['integer', Rule::exists('vibhags', 'id')->where('is_active', true)],
            // Account details shown on the website and in sign-up.
            'email' => ['nullable', 'email', 'max:190'],
            'prant' => ['nullable', 'string', 'max:80'],
            'occupation' => ['nullable', 'string', 'max:80'],
            'blood_group' => ['sometimes', 'nullable', 'in:'.implode(',', MemberProfile::BLOOD_GROUPS)],
        ]);
        foreach (['instagram', 'facebook'] as $net) {
            if (array_key_exists($net, $data)) {
                $h = \App\Support\SocialHandle::{$net}($data[$net]);
                if ($h === false) {
                    throw \Illuminate\Validation\ValidationException::withMessages([$net => $net === 'instagram'
                        ? 'Type your Instagram username, like abvp.official, or paste your profile link.'
                        : 'Type your Facebook username, or paste your profile link.']);
                }
                $data[$net] = $h;
            }
        }
        foreach (['email', 'prant', 'occupation'] as $field) {
            if (array_key_exists($field, $data)) {
                $user->{$field} = $data[$field];
            }
        }
        if (array_key_exists('gender', $data) || array_key_exists('institution', $data)) {
            $user->gender = $data['gender'] ?? $user->gender;
            $user->institution = $data['institution'] ?? $user->institution;
        }
        $user->save();
        $data = collect($data)->except(['email', 'prant', 'occupation'])->all();

        if (isset($data['org_unit_id'])) {
            $unit = OrgUnit::find($data['org_unit_id']);
            $current = $profile?->org_unit_id ? OrgUnit::find($profile->org_unit_id) : null;
            if ($unit->type === 'state' && $current && $this->isInside($current, $unit)) {
                // They kept their state, but their district was switched off so the app could not show it:
                // keep the area they have, nothing changed.
                unset($data['org_unit_id']);
            } elseif ($unit->type === 'state') {
                // A state is fine when it has no active districts; districts come and go.
                if (OrgUnit::where('parent_id', $unit->id)->where('is_active', true)->exists()) {
                    throw new ApiException('UNIT_TOO_BROAD', 'Choose your vibhag, not only the prant.');
                }
            } elseif (! in_array($unit->type, ['vibhag', 'district', 'unit'], true)) {
                throw new ApiException('UNIT_TOO_BROAD', 'Choose your prant and vibhag.');
            }
            // The first choice is always allowed; after that approved members move through their office,
            // unless their old area was switched off.
            if (isset($data['org_unit_id']) && $profile && $profile->membership_status === MemberProfile::STATUS_APPROVED
                && $current && $current->is_active && $current->id !== $unit->id) {
                throw new ApiException('UNIT_LOCKED', 'Approved members change their unit through their district office.');
            }
        }

        $profile ??= new MemberProfile(['user_id' => $user->id]);
        $profile->user_id = $user->id;
        if (array_key_exists('username', $data)) {
            $u = \App\Support\Username::clean($data['username']);
            if ($u !== $profile->username) {
                $this->checkUsername($u, $profile->id);
                // Changing it too often breaks the links people shared: twice in 14 days at most.
                if ($profile->username && $profile->username_changed_at && $profile->username_changed_at->gt(now()->subDays(14))) {
                    throw new ApiException('USERNAME_RECENT', 'You changed your username recently. You can change it again on '.$profile->username_changed_at->addDays(14)->format('j M').'.', 422);
                }
                $profile->username = $u;
                $profile->username_changed_at = $profile->exists ? now() : null;
            }
        }
        $profile->fill(collect($data)->except('vibhag_ids', 'username')->all())->save();
        if (($profile->public_profile ?? true) && $profile->member_id) {
            \App\Services\SearchIndex::submitLater([\App\Http\Controllers\Api\V1\ShareController::SITE.$profile->profilePath()]);
        }
        $user->setRelation('profile', $profile);
        if (! $profile->member_id) {
            $profile = app(\App\Services\AccountIds::class)->ensure($user) ?? $profile;
        }

        if (array_key_exists('vibhag_ids', $data)) {
            $user->vibhags()->sync(collect($data['vibhag_ids'] ?? [])->mapWithKeys(fn ($id) => [$id => ['joined_at' => now()]]));
        }

        if (isset($data['full_name'])) {
            $user->update(['name' => $data['full_name']]);
        }

        return $this->ok(new ProfileResource($profile->fresh()->load('orgUnit', 'user.vibhags', 'user.responsibilities')));
    }

    public function privacy(Request $request)
    {
        $levels = config('abvp.privacy_levels');
        $fields = array_keys(config('abvp.privacy_defaults'));

        $data = $request->validate(collect($fields)->mapWithKeys(fn ($f) => [$f => ['sometimes', Rule::in($levels)]])->all() + [
            'show_activity' => ['sometimes', 'boolean'],
            'allow_calls' => ['sometimes', 'boolean'],
        ]);
        foreach (['show_activity', 'allow_calls'] as $k) {
            if (array_key_exists($k, $data)) {
                $data[$k] = (bool) $data[$k];
            }
        }

        $profile = $request->user()->profile ?? throw new ApiException('PROFILE_REQUIRED', 'Create your profile first.');
        $profile->privacy = array_merge($profile->privacy ?? [], $data);
        $profile->save();

        return $this->ok(new ProfileResource($profile->load('orgUnit', 'user.vibhags', 'user.responsibilities')));
    }

    public function photo(Request $request)
    {
        $request->validate(['photo' => ['required', 'image', 'mimes:jpeg,png,webp', 'max:2048', 'dimensions:min_width=200,min_height=200']]);

        $profile = $request->user()->profile ?? throw new ApiException('PROFILE_REQUIRED', 'Create your profile first.');
        $disk = Storage::disk(config('abvp.media_disk'));

        $path = $request->file('photo')->storeAs(
            'photos/'.$profile->user_id,
            Str::uuid().'.'.$request->file('photo')->extension(),
            ['disk' => config('abvp.media_disk'), 'visibility' => 'private'],
        );

        if ($profile->photo_path) {
            $disk->delete($profile->photo_path);
        }

        $profile->photo_path = $path;
        $profile->save();

        return $this->ok(new ProfileResource($profile->load('orgUnit', 'user.vibhags', 'user.responsibilities')));
    }

    /** Whether $unit is $area itself or lies somewhere under it. */
    private function isInside(OrgUnit $unit, OrgUnit $area): bool
    {
        for ($u = $unit, $n = 0; $u && $n < 10; $u = $u->parent_id ? OrgUnit::find($u->parent_id) : null, $n++) {
            if ($u->id === $area->id) {
                return true;
            }
        }

        return false;
    }
}
