<?php

namespace App\Http\Controllers\Api\V1\Admin;

use App\Http\Controllers\Controller;
use App\Models\Event;
use App\Models\GuideContact;
use App\Models\GuideItem;
use App\Models\MemberProfile;
use App\Services\AccessControl;
use App\Services\GuidePresenter;
use App\Support\ApiException;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Storage;
use Illuminate\Support\Str;
use Illuminate\Validation\Rule;

/** Organisers fill the conference guide: places, how to reach them and whom to call. */
class GuideController extends Controller
{
    public function __construct(private AccessControl $access) {}

    public function index(Request $request, Event $event)
    {
        $this->guard($request, $event);
        $items = GuideItem::where('event_id', $event->id)->with('contacts.user.profile', 'stay.rooms')->orderBy('kind')->orderBy('sort')->orderBy('id')->get();

        return $this->ok([
            'settings' => [
                'guide_enabled' => $event->guide_enabled,
                'venue_lat' => $event->venue_lat,
                'venue_lng' => $event->venue_lng,
                'helpline_phone' => $event->helpline_phone,
                'delegate_registration_open' => $event->delegate_registration_open,
                'return_form_open' => (bool) $event->return_form_open,
                'guide_open_first' => (bool) ($event->guide_open_first ?? true),
                // For the session editor's Day 1 / Day 2 … picker.
                'starts_at' => $event->starts_at->toIso8601String(),
                'ends_at' => $event->ends_at->toIso8601String(),
            ],
            'campus_map' => GuidePresenter::campusMap($event),
            'kinds' => GuidePresenter::kinds(),
            'prants' => config('abvp.prants'),
            'items' => $items->map(fn ($i) => GuidePresenter::item($i, $event) + ($i->stay ? ['stay' => [
                'name' => $i->stay->name, 'for_gender' => $i->stay->for_gender, 'prants' => $i->stay->prants ?? [],
                'rooms' => $i->stay->rooms->count(), 'beds' => (int) $i->stay->rooms->sum('capacity'),
            ]] : []))->values(),
        ]);
    }

    public function settings(Request $request, Event $event)
    {
        $this->guard($request, $event);
        $data = $request->validate([
            'guide_enabled' => ['required', 'boolean'],
            'venue_lat' => ['nullable', 'numeric', 'between:-90,90'],
            'venue_lng' => ['nullable', 'numeric', 'between:-180,180'],
            'helpline_phone' => ['nullable', 'string', 'max:20', 'regex:/^[0-9+ -]{3,20}$/'],
            'delegate_registration_open' => ['nullable', 'boolean'],
            'return_form_open' => ['nullable', 'boolean'],
            'guide_open_first' => ['nullable', 'boolean'],
        ]);
        $data['delegate_registration_open'] = (bool) ($data['delegate_registration_open'] ?? $event->delegate_registration_open);
        $data['return_form_open'] = (bool) ($data['return_form_open'] ?? $event->return_form_open);
        $data['guide_open_first'] = (bool) ($data['guide_open_first'] ?? $event->guide_open_first ?? true);
        $event->fill($data)->save();

        return $this->index($request, $event);
    }

    public function store(Request $request, Event $event)
    {
        $this->guard($request, $event);
        $item = DB::transaction(function () use ($request, $event) {
            $data = $this->validated($request);
            $item = GuideItem::create($data['item'] + ['event_id' => $event->id, 'sort' => (int) GuideItem::where('event_id', $event->id)->where('kind', $data['item']['kind'])->max('sort') + 1]);
            $this->saveContacts($item, $data['contacts']);

            return $item;
        });

        return $this->ok(GuidePresenter::item($item->fresh('contacts.user.profile'), $event), 201);
    }

    public function update(Request $request, GuideItem $item)
    {
        $event = $item->event;
        $this->guard($request, $event);
        DB::transaction(function () use ($request, $item) {
            $data = $this->validated($request, $item);
            $item->fill($data['item'])->save();
            $this->saveContacts($item, $data['contacts']);
        });

        return $this->ok(GuidePresenter::item($item->fresh('contacts.user.profile'), $event));
    }

    public function destroy(Request $request, GuideItem $item)
    {
        $this->guard($request, $item->event);
        if ($item->stay_id) {
            throw new ApiException('LINKED_STAY', 'This hostel comes from Logistics → Stay. Remove it there (its rooms and beds go too).', 422);
        }
        $disk = Storage::disk(config('abvp.media_disk'));
        foreach ($item->photos ?? [] as $path) {
            $disk->delete($path);
        }
        foreach ($item->videos ?? [] as $v) {
            if (! empty($v['path'])) {
                $disk->delete($v['path']);
            }
        }
        $item->delete();

        return $this->ok(['deleted' => true]);
    }

    public function reorder(Request $request, Event $event)
    {
        $this->guard($request, $event);
        $data = $request->validate(['ids' => ['required', 'array', 'max:300'], 'ids.*' => ['integer']]);
        foreach ($data['ids'] as $i => $id) {
            GuideItem::where('event_id', $event->id)->whereKey($id)->update(['sort' => $i + 1]);
        }

        return $this->ok(['sorted' => count($data['ids'])]);
    }

    /** Campus map: one picture (a layout drawing, a plan or an aerial screenshot) of the whole place. */
    public function uploadCampusMap(Request $request, Event $event)
    {
        $this->guard($request, $event);
        $request->validate(['map' => ['required', 'image', 'mimes:jpeg,png,webp', 'max:8192', 'dimensions:min_width=400,min_height=300,max_width=8000,max_height=8000']],
            ['map.max' => 'The map can be up to 8 MB.', 'map.dimensions' => 'Use a picture between 400×300 and 8000×8000 pixels.']);
        $file = $request->file('map');
        [$w, $h] = getimagesize($file->getRealPath()) ?: [null, null];
        $disk = Storage::disk(config('abvp.media_disk'));
        $old = $event->campus_map_path;
        $path = $file->storeAs('guide/'.$event->id.'/map', Str::uuid().'.'.$file->extension(), ['disk' => config('abvp.media_disk'), 'visibility' => 'private']);
        $event->forceFill(['campus_map_path' => $path, 'campus_map_w' => $w, 'campus_map_h' => $h])->save();
        if ($old) {
            $disk->delete($old);
        }

        return $this->index($request, $event);
    }

    public function removeCampusMap(Request $request, Event $event)
    {
        $this->guard($request, $event);
        if ($event->campus_map_path) {
            Storage::disk(config('abvp.media_disk'))->delete($event->campus_map_path);
        }
        $event->forceFill(['campus_map_path' => null, 'campus_map_w' => null, 'campus_map_h' => null])->save();
        GuideItem::where('event_id', $event->id)->update(['map_x' => null, 'map_y' => null]);

        return $this->index($request, $event);
    }

    /** Put a place on the campus map (x and y are % from the left and top), or take it off with nulls. */
    public function pin(Request $request, GuideItem $item)
    {
        $event = $item->event;
        $this->guard($request, $event);
        $data = $request->validate([
            'x' => ['nullable', 'numeric', 'between:0,100', 'required_with:y'],
            'y' => ['nullable', 'numeric', 'between:0,100', 'required_with:x'],
        ]);
        if (isset($data['x']) && ! $event->campus_map_path) {
            throw new ApiException('NO_MAP', 'Add the campus map first.', 422);
        }
        $item->forceFill(['map_x' => isset($data['x']) ? round($data['x'], 2) : null, 'map_y' => isset($data['y']) ? round($data['y'], 2) : null])->save();

        return $this->ok(['id' => $item->id, 'map_x' => $item->map_x, 'map_y' => $item->map_y]);
    }

    public function addPhoto(Request $request, GuideItem $item)
    {
        $this->guard($request, $item->event);
        $request->validate(['photo' => ['required', 'image', 'mimes:jpeg,png,webp', 'max:4096']]);
        $photos = $item->photos ?? [];
        $max = $item->kind === 'gallery' ? 60 : ($item->kind === 'magazine' ? 12 : 8);
        if (count($photos) >= $max) {
            throw new ApiException('TOO_MANY_PHOTOS', "Up to $max photos here. Remove one first, or start a new album.", 422);
        }
        $photos[] = $request->file('photo')->storeAs('guide/'.$item->event_id, Str::uuid().'.'.$request->file('photo')->extension(), ['disk' => config('abvp.media_disk'), 'visibility' => 'private']);
        $item->forceFill(['photos' => $photos])->save();

        return $this->ok(GuidePresenter::item($item->fresh('contacts.user.profile'), $item->event));
    }

    /** Gallery videos: upload a short clip (mp4/mov/webm) or add a YouTube or other link. */
    public function addVideo(Request $request, GuideItem $item)
    {
        $this->guard($request, $item->event);
        $request->validate([
            'video' => ['nullable', 'required_without:url', 'file', 'mimetypes:video/mp4,video/quicktime,video/webm,video/x-m4v', 'max:102400'],
            'url' => ['nullable', 'required_without:video', 'url:https,http', 'max:500'],
            'title' => ['nullable', 'string', 'max:120'],
        ], ['video.max' => 'Videos can be up to 100 MB. For longer videos, upload to YouTube and add the link.']);
        $videos = $item->videos ?? [];
        if (count($videos) >= 30) {
            throw new ApiException('TOO_MANY_VIDEOS', 'Up to 30 videos per album. Start a new album.', 422);
        }
        $row = ['title' => $request->input('title')];
        if ($request->hasFile('video')) {
            $f = $request->file('video');
            $row['path'] = $f->storeAs('guide/'.$item->event_id.'/videos', Str::uuid().'.'.($f->extension() ?: 'mp4'), ['disk' => config('abvp.media_disk'), 'visibility' => 'private']);
        } else {
            $row['url'] = $request->string('url')->toString();
        }
        $videos[] = $row;
        $item->forceFill(['videos' => $videos])->save();

        return $this->ok(GuidePresenter::item($item->fresh('contacts.user.profile'), $item->event));
    }

    public function removeVideo(Request $request, GuideItem $item, int $index)
    {
        $this->guard($request, $item->event);
        $videos = $item->videos ?? [];
        abort_unless(isset($videos[$index]), 404);
        if (! empty($videos[$index]['path'])) {
            Storage::disk(config('abvp.media_disk'))->delete($videos[$index]['path']);
        }
        array_splice($videos, $index, 1);
        $item->forceFill(['videos' => $videos ?: null])->save();

        return $this->ok(GuidePresenter::item($item->fresh('contacts.user.profile'), $item->event));
    }

    public function removePhoto(Request $request, GuideItem $item, int $index)
    {
        $this->guard($request, $item->event);
        $photos = $item->photos ?? [];
        abort_unless(isset($photos[$index]), 404);
        Storage::disk(config('abvp.media_disk'))->delete($photos[$index]);
        array_splice($photos, $index, 1);
        $item->forceFill(['photos' => $photos ?: null])->save();

        return $this->ok(GuidePresenter::item($item->fresh('contacts.user.profile'), $item->event));
    }

    /** @return array{item: array, contacts: array} */
    private function validated(Request $request, ?GuideItem $item = null): array
    {
        $data = $request->validate([
            'kind' => [$item ? 'sometimes' : 'required', Rule::in(array_keys(config('abvp.guide_kinds')))],
            // Exhibition: a dated milestone on the timeline, a martyr, or a showcase stall.
            'variant' => ['nullable', Rule::in(['timeline', 'martyr', 'showcase'])],
            'title' => ['required', 'string', 'max:120'],
            'subtitle' => ['nullable', 'string', 'max:160'],
            'region' => ['nullable', Rule::requiredIf(($request->input('kind') ?? $item?->kind) === 'stay' && ! $item?->stay_id), 'string', 'max:80'],
            'description' => ['nullable', 'string', 'max:5000'],
            'location' => ['nullable', 'string', 'max:160'],
            'landmark' => ['nullable', 'string', 'max:160'],
            'color' => ['nullable', 'regex:/^#[0-9A-Fa-f]{6}$/'],
            'timings' => ['nullable', 'string', 'max:120'],
            // Sessions: when they start and end (event's local time), and who addresses them.
            'starts_at' => ['nullable', 'date'],
            'ends_at' => ['nullable', 'date', 'after:starts_at'],
            'speakers' => ['nullable', 'array', 'max:12'],
            'speakers.*.name' => ['nullable', 'string', 'max:100'],
            'speakers.*.role' => ['nullable', 'string', 'max:120'],
            'tags' => ['nullable', 'array', 'max:8'],
            'tags.*' => ['nullable', 'string', 'max:30'],
            'steps' => ['nullable', 'array', 'max:12'],
            'steps.*' => ['nullable', 'string', 'max:200'],
            'map_url' => ['nullable', 'url', 'max:500'],
            'lat' => ['nullable', 'numeric', 'between:-90,90', 'required_with:lng'],
            'lng' => ['nullable', 'numeric', 'between:-180,180', 'required_with:lat'],
            'distance_km' => ['nullable', 'numeric', 'min:0', 'max:9999'],
            'travel_time' => ['nullable', 'string', 'max:60'],
            'contacts' => ['nullable', 'array', 'max:20'],
            'contacts.*.name' => ['required_without:contacts.*.member_id', 'nullable', 'string', 'max:100'],
            'contacts.*.role' => ['nullable', 'string', 'max:80'],
            'contacts.*.phone' => ['nullable', 'string', 'regex:/^[0-9+ -]{3,20}$/'],
            'contacts.*.member_id' => ['nullable', 'string', 'max:40'],
            'contacts.*.is_lead' => ['nullable', 'boolean'],
        ], ['ends_at.after' => 'The session must end after it starts.', 'region.required' => 'Choose the prant (state) this stay is for.', 'contacts.*.phone.regex' => 'Phone numbers use digits only.']);

        $contacts = $data['contacts'] ?? [];
        unset($data['contacts']);
        if ($item?->stay_id) {
            unset($data['region']); // a linked hostel's prants are chosen under Logistics → Stay
        }
        $data['tags'] = array_values(array_filter($data['tags'] ?? [])) ?: null;
        $data['steps'] = array_values(array_filter($data['steps'] ?? [])) ?: null;
        // Times are typed in India time ("2026-12-24T10:00"); store them in UTC like every other time.
        foreach (['starts_at', 'ends_at'] as $f) {
            if (! empty($data[$f])) {
                $data[$f] = \Illuminate\Support\Carbon::parse($data[$f], 'Asia/Kolkata')->utc();
            }
        }
        if (array_key_exists('speakers', $data)) {
            $data['speakers'] = collect($data['speakers'] ?? [])->map(fn ($s) => ['name' => trim((string) ($s['name'] ?? '')), 'role' => trim((string) ($s['role'] ?? '')) ?: null])
                ->filter(fn ($s) => $s['name'] !== '')->values()->all() ?: null;
        }

        return ['item' => $data, 'contacts' => $contacts];
    }

    private function saveContacts(GuideItem $item, array $contacts): void
    {
        $item->contacts()->delete();
        foreach (array_values($contacts) as $i => $c) {
            $userId = null;
            $name = $c['name'] ?? null;
            if (! empty($c['member_id'])) {
                $profile = MemberProfile::where('member_id', $c['member_id'])->first();
                if (! $profile) {
                    throw \Illuminate\Validation\ValidationException::withMessages(["contacts.$i.member_id" => "No member with ID {$c['member_id']}."]);
                }
                $userId = $profile->user_id;
                $name = $name ?: $profile->full_name;
            }
            GuideContact::create([
                'guide_item_id' => $item->id, 'user_id' => $userId, 'name' => $name, 'role' => $c['role'] ?? null,
                'phone' => $c['phone'] ?? null, 'is_lead' => (bool) ($c['is_lead'] ?? false), 'sort' => $i,
            ]);
        }
    }

    private function guard(Request $request, Event $event): void
    {
        if (! $this->access->canIn($request->user(), 'events.manage', $event->orgUnit)) {
            throw new ApiException('FORBIDDEN_SCOPE', 'This event is outside your area.', 403);
        }
    }
}
