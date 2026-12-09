<?php

namespace App\Http\Controllers\Api\V1;

use App\Http\Controllers\Controller;
use App\Models\AppNotification;
use App\Models\Event;
use App\Models\EventStaff;
use App\Models\HelpReply;
use App\Models\HelpRequest;
use App\Support\ApiException;
use App\Support\Mobile;
use Illuminate\Http\Request;
use Illuminate\Support\Str;
use Illuminate\Validation\Rule;

/**
 * Help desk without signing in: anyone can raise a ticket for a published event by leaving their
 * name and phone (email optional). They get a private link to follow the ticket and reply; the
 * help desk sees the ticket with the guest's details and can call them back.
 */
class GuestHelpController extends Controller
{
    public function raise(Request $request, Event $event)
    {
        abort_unless($event->status === 'published', 404);
        $data = $request->validate([
            'name' => ['required', 'string', 'min:2', 'max:100'],
            'mobile' => ['required', 'string', 'max:20'],
            'email' => ['nullable', 'email', 'max:190'],
            'category' => ['required', Rule::in(array_keys(HelpRequest::CATEGORIES))],
            'message' => ['required', 'string', 'min:5', 'max:1000'],
            'location' => ['nullable', 'string', 'max:160'],
        ], ['mobile.required' => 'Add your mobile number so the help desk can call you back.']);
        $mobile = Mobile::normalize($data['mobile'])
            ?? throw new ApiException('INVALID_MOBILE', 'Enter a 10-digit Indian mobile number.', 422);

        $help = HelpRequest::create([
            'event_id' => $event->id, 'raised_by' => null, 'status' => 'open',
            'category' => $data['category'], 'message' => $data['message'], 'location' => $data['location'] ?? null,
            'guest_name' => trim($data['name']), 'guest_mobile' => $mobile, 'guest_email' => $data['email'] ?? null,
            'guest_token' => Str::random(48),
        ]);

        $coordinators = EventStaff::where('event_id', $event->id)->where('role', 'coordinator')->pluck('user_id')->push($event->organiser_id);
        AppNotification::sendMany($coordinators, 'help_request', HelpRequest::CATEGORIES[$data['category']].' help needed (guest)',
            $help->guest_name.': '.$data['message'], ['event_id' => $event->id, 'help_id' => $help->id]);

        return $this->ok($this->present($help) + [
            // Keep this: it is the only way back to the ticket without an account.
            'token' => $help->guest_token,
            'emergency_note' => $data['category'] === 'medical' ? 'For a medical emergency call 108 now. This request also alerts the event team.' : null,
        ], 201);
    }

    public function show(Request $request, HelpRequest $help)
    {
        $this->check($request, $help);

        return $this->ok($this->present($help));
    }

    public function reply(Request $request, HelpRequest $help)
    {
        $this->check($request, $help);
        $data = $request->validate(['body' => ['required', 'string', 'max:1000']]);
        if ($help->status === 'resolved') {
            throw new ApiException('TICKET_CLOSED', 'This ticket is closed. Reopen it if you still need help, or raise a new one.', 422);
        }
        HelpReply::create(['help_request_id' => $help->id, 'user_id' => null, 'body' => $data['body']]);
        if ($help->handled_by) {
            AppNotification::sendMany([$help->handled_by], 'help_reply', 'New message on a help request', $data['body'], ['event_id' => $help->event_id, 'help_id' => $help->id]);
        }

        return $this->ok($this->present($help));
    }

    public function reopen(Request $request, HelpRequest $help)
    {
        $this->check($request, $help);
        $data = $request->validate(['body' => ['nullable', 'string', 'max:1000']]);
        OperationsController::reopenTicket($help, $data['body'] ?? null, null, true);

        return $this->ok($this->present($help));
    }

    private function check(Request $request, HelpRequest $help): void
    {
        $token = (string) ($request->input('token') ?? $request->header('X-Help-Token'));
        if ($help->guest_token === null || $token === '' || ! hash_equals($help->guest_token, $token)) {
            throw new ApiException('NOT_FOUND', 'This help ticket was not found. Check the link.', 404);
        }
    }

    private function present(HelpRequest $help): array
    {
        return OperationsController::presentHelp($help->fresh('replies.user.profile', 'raiser.profile', 'event'), 0) + [
            'guest_name' => $help->guest_name,
            'guest_mobile' => $help->guest_mobile ? Mobile::mask($help->guest_mobile) : null,
        ];
    }
}
