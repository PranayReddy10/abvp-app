<?php

namespace App\Http\Resources;

use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\JsonResource;
use Illuminate\Support\Facades\URL;

/** The member's own profile (or an authorised reviewer's view): every field. */
class ProfileResource extends JsonResource
{
    public function toArray(Request $request): array
    {
        $user = $this->user;

        return [
            'member_id' => $this->member_id,
            'username' => $this->username,
            'full_name' => $this->full_name,
            'gender' => $this->gender,
            'date_of_birth' => $this->date_of_birth?->toDateString(),
            'photo_url' => $this->photo_path
                ? \App\Support\MediaUrl::make('media.photo', ['profile' => $this->id], $this->photo_path, 30)
                : null,
            'org_unit' => $this->orgUnit ? [
                'id' => $this->orgUnit->id,
                'name' => $this->orgUnit->name,
                'label' => $this->orgUnit->label(),
                'type' => $this->orgUnit->type,
                // For the app's prant → vibhag → jila picker.
                'vibhag_id' => $this->orgUnit->type === 'vibhag' ? $this->orgUnit->id : $this->orgUnit->ancestorOfType('vibhag')?->id,
                'state_id' => $this->orgUnit->type === 'state' ? $this->orgUnit->id : $this->orgUnit->ancestorOfType('state')?->id,
                'district_id' => $this->orgUnit->type === 'district' ? $this->orgUnit->id : $this->orgUnit->ancestorOfType('district')?->id,
                // Names for the membership card.
                'prant_name' => $this->orgUnit->type === 'state' ? $this->orgUnit->name : $this->orgUnit->ancestorOfType('state')?->name,
                'vibhag_name' => $this->orgUnit->type === 'vibhag' ? $this->orgUnit->name : $this->orgUnit->ancestorOfType('vibhag')?->name,
            ] : null,
            'blood_group' => $this->blood_group,
            'institution' => $this->institution,
            'course' => $this->course,
            'study_year' => $this->study_year,
            'bio' => $this->bio,
            'promo_tag' => \App\Services\Promotions::activeTag($this->user_id),
            'public_profile' => (bool) ($this->public_profile ?? true),
            'languages' => $this->languages ?? [],
            'skills' => $this->skills ?? [],
            'links' => $this->links ?? [],
            'socials' => \App\Support\SocialHandle::present($this->instagram, $this->facebook),
            'journey' => \App\Support\Journey::enabled() ? $this->journey : null,
            'journey_summary' => \App\Support\Journey::summary($this->journey),
            'privacy' => collect(config('abvp.privacy_defaults'))->keys()
                ->mapWithKeys(fn ($f) => [$f => $this->privacyFor($f)]),
            'show_activity' => $this->showsActivity(),
            'allow_calls' => $this->allowsCalls(),
            'membership_status' => $this->membership_status,
            'verified' => $this->isVerified(),
            'social' => \App\Http\Controllers\Api\V1\FeedController::counts($this->user),
            'verified_at' => $this->verified_at?->toIso8601String(),
            'approved_at' => $this->approved_at?->toIso8601String(),
            'vibhags' => $user->vibhags->map(fn ($v) => ['id' => $v->id, 'name' => $v->name, 'code' => $v->code])->values(),
            'responsibilities' => ResponsibilityResource::collection($user->responsibilities),
            // Sangathan dayitva, shown to everyone who can open this profile.
            'dayitva' => \App\Services\Sangathan::badges($this->user_id),
        ];
    }
}
