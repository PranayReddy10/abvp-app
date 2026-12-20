<?php

namespace App\Services;

use App\Models\AppNotification;
use App\Models\EventRegistration;
use App\Models\EventTeamMember;
use App\Models\EventTeamMessage;
use App\Models\EventTravel;
use App\Models\HelpReply;
use App\Models\HelpRequest;
use App\Models\LocationPoint;
use App\Models\LocationSession;
use App\Models\MembershipApplication;
use App\Models\Post;
use App\Models\PostComment;
use App\Models\User;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Storage;

/**
 * Deletes an account and the personal data that belongs to it – used when a person deletes their
 * own account (app or website) and when an admin deletes one. What is removed is listed in the
 * privacy policy: profile and photo, posts, comments, likes, follows, notifications, chats, help
 * requests, delegate form details, travel and location history. Event attendance stays as a
 * "Deleted account" placeholder so counts stay correct; the mobile number is freed.
 */
class AccountEraser
{
    public static function erase(User $user): void
    {
        DB::transaction(function () use ($user) {
            if ($photo = $user->profile?->photo_path) {
                rescue(fn () => Storage::disk(config('abvp.media_disk'))->delete($photo), null, false);
            }
            Post::where('user_id', $user->id)->get()->each(fn (Post $p) => $p->delete());
            PostComment::where('user_id', $user->id)->delete();
            DB::table('post_likes')->where('user_id', $user->id)->delete();
            DB::table('follows')->where('follower_id', $user->id)->orWhere('followee_id', $user->id)->delete();
            AppNotification::where('user_id', $user->id)->delete();
            EventTeamMessage::where('user_id', $user->id)->delete();

            // Help desk: their own requests (with all replies) and their replies elsewhere.
            $mine = HelpRequest::where('raised_by', $user->id)->pluck('id');
            HelpReply::whereIn('help_request_id', $mine)->delete();
            HelpRequest::whereIn('id', $mine)->delete();
            HelpReply::where('user_id', $user->id)->delete();

            // Location sharing history.
            $sessions = LocationSession::where('user_id', $user->id)->pluck('id');
            LocationPoint::whereIn('location_session_id', $sessions)->delete();
            LocationSession::whereIn('id', $sessions)->delete();

            // Delegate form details and travel; attendance stays as an anonymous row.
            EventTravel::where('user_id', $user->id)->delete();
            EventRegistration::where('user_id', $user->id)->update(['guest_name' => 'Deleted account', 'guest_organisation' => null, 'details' => null]);
            MembershipApplication::where('user_id', $user->id)->get()->each(function (MembershipApplication $a) {
                DB::table('application_events')->where('membership_application_id', $a->id)->delete();
                $a->delete();
            });

            // WhatsApp inbox chats with their number (messages, photos and files).
            \App\Models\WhatsAppChat::where('user_id', $user->id)->orWhere('mobile', (string) $user->mobile)->get()
                ->each(fn ($c) => \App\Services\WhatsAppInbox::forget($c));

            // Sign-in security log stays (up to 180 days) but without the mobile number.
            if (\Illuminate\Support\Facades\Schema::hasTable('login_events')) {
                DB::table('login_events')->where('user_id', $user->id)->update(['login' => null]);
            }

            $user->vibhags()->detach();
            $user->roleAssignments()->delete();
            $user->responsibilities()->delete();
            $user->tokens()->delete();
            EventTeamMember::where('user_id', $user->id)->update(['user_id' => null, 'mobile' => null]);
            $user->profile?->delete();
            $user->forceFill([
                'name' => 'Deleted account',
                'mobile' => 'deleted:'.$user->id,
                'email' => null,
                'password' => null,
                'password_set_at' => null,
                'google_id' => null,
                'apple_id' => null, 'apple_email' => null,
                'google_email' => null,
                'prant' => null,
                'institution' => null,
                'occupation' => null,
                'gender' => null,
                'mobile_verified_at' => null,
                'status' => 'deleted',
            ])->save();
        });
    }
}
