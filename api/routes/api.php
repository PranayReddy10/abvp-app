<?php

use App\Http\Controllers\Api\V1\Admin;
use App\Http\Controllers\Api\V1\ActivityReportController;
use App\Http\Controllers\Api\V1\AuthController;
use App\Http\Controllers\Api\V1\CheckInController;
use App\Http\Controllers\Api\V1\CircularController;
use App\Http\Controllers\Api\V1\EventController;
use App\Http\Controllers\Api\V1\FeedController;
use App\Http\Controllers\Api\V1\GuideController;
use App\Http\Controllers\Api\V1\DelegateController;
use App\Http\Controllers\Api\V1\DirectoryController;
use App\Http\Controllers\Api\V1\LogisticsController;
use App\Http\Controllers\Api\V1\MediaController;
use App\Http\Controllers\Api\V1\MeetingController;
use App\Http\Controllers\Api\V1\MembershipController;
use App\Http\Controllers\Api\V1\NotificationController;
use App\Http\Controllers\Api\V1\OperationsController;
use App\Http\Controllers\Api\V1\OrganisationController;
use App\Http\Controllers\Api\V1\ProfileController;
use App\Http\Controllers\Api\V1\VibhagSpaceController;
use Illuminate\Support\Facades\Route;

Route::prefix('v1')->group(function () {

    // Sign-in
    Route::middleware('throttle:otp')->group(function () {
        Route::post('auth/send-otp', [AuthController::class, 'sendOtp']);
        Route::post('auth/verify-otp', [AuthController::class, 'verifyOtp']);
        Route::post('auth/register', [AuthController::class, 'register']);
    });
    Route::post('auth/google', [AuthController::class, 'google'])->middleware('throttle:20,1');
    Route::get('auth/options', [AuthController::class, 'options'])->middleware('throttle:60,1');
    Route::get('app-association/{kind}', [\App\Http\Controllers\Api\V1\Admin\AppLinksController::class, 'association'])->whereIn('kind', ['apple', 'android']);
    Route::post('auth/password', [AuthController::class, 'passwordLogin'])->middleware('throttle:password');
    // The unsubscribe link in every member email (signed, works without signing in).
    Route::match(['get', 'post'], 'email/unsubscribe/{user}', [\App\Http\Controllers\Api\V1\EmailUpdatesController::class, 'unsubscribe'])
        ->middleware(['signed', 'throttle:30,1'])->whereNumber('user')->name('email.unsubscribe');
    Route::post('email/resubscribe/{user}', [\App\Http\Controllers\Api\V1\EmailUpdatesController::class, 'resubscribe'])
        ->middleware(['signed', 'throttle:30,1'])->whereNumber('user')->name('email.resubscribe');
    Route::post('auth/forgot-password', [AuthController::class, 'forgotPassword'])->middleware('throttle:reset');
    Route::post('auth/reset-password', [AuthController::class, 'resetPassword'])->middleware('throttle:reset-verify');
    Route::post('auth/apple', [AuthController::class, 'apple'])->middleware('throttle:20,1');
    Route::post('auth/two-step', [AuthController::class, 'twoStep'])->middleware('throttle:10,10');
    Route::post('auth/two-step/resend', [AuthController::class, 'twoStepResend'])->middleware('throttle:4,10');

    // Lookups for the application form
    Route::get('org/units', [OrganisationController::class, 'units']);
    Route::get('vibhags', [OrganisationController::class, 'vibhags']);

    // Private photos, reached only through signed links
    Route::get('media/photos/{profile}', [MediaController::class, 'photo'])
        ->middleware('signed')->name('media.photo');
    Route::get('media/circulars/{circular}', [MediaController::class, 'circular'])
        ->middleware('signed')->name('media.circular');
    Route::get('media/guide-videos/{item}/{index}', [MediaController::class, 'guideVideo'])
        ->whereNumber('index')->middleware('signed')->name('media.guideVideo');
    Route::get('media/reports/{report}/{index}', [MediaController::class, 'report'])
        ->whereNumber('index')->middleware('signed')->name('media.report');
    Route::get('media/posts/{post}/{index}', [MediaController::class, 'post'])
        ->whereNumber('index')->middleware('signed')->name('media.post');
    Route::get('media/posts/{post}/{index}/thumb', [MediaController::class, 'postThumb'])
        ->whereNumber('index')->middleware('signed')->name('media.postThumb');
    Route::get('media/ads/{ad}', [\App\Http\Controllers\Api\V1\AdController::class, 'media'])
        ->middleware('signed')->name('media.ad');
    Route::get('media/posts/{post}/video/{index}/cover', [MediaController::class, 'postVideoCover'])
        ->whereNumber('index')->middleware('signed')->name('media.postVideoCover');
    Route::get('media/posts/{post}/video/{index}', [MediaController::class, 'postVideo'])
        ->whereNumber('index')->middleware('signed')->name('media.postVideo');
    Route::get('media/events/{event}/cover', [MediaController::class, 'eventCover'])
        ->middleware('signed')->name('media.event');
    Route::get('media/events/{event}/campus-map', [MediaController::class, 'campusMap'])
        ->middleware('signed')->name('media.campusMap');
    // Notification pictures: public on purpose (they go out in push messages), not guessable by id alone.
    Route::get('media/chat-updates/{announcement}', [Admin\ChatAdminController::class, 'image'])
        ->name('media.chat-announcement')->middleware('throttle:600,1');
    Route::get('media/broadcasts/{broadcast}', [Admin\BroadcastController::class, 'image'])
        ->name('media.broadcast')->middleware('throttle:600,1');
    Route::get('media/guide/{item}/{index}', [MediaController::class, 'guide'])
        ->whereNumber('index')->middleware('signed')->name('media.guide');

    // Meta's WhatsApp webhook: delivery reports and STOP replies (Meta sends bursts, so a high limit).
    Route::get('webhooks/whatsapp', [\App\Http\Controllers\Api\V1\WhatsAppWebhookController::class, 'verify'])->middleware('throttle:30,1');
    Route::post('webhooks/whatsapp', [\App\Http\Controllers\Api\V1\WhatsAppWebhookController::class, 'receive'])->middleware('throttle:1200,1');
    // Photos and files people sent on WhatsApp, when kept on the server's own disk (signed, 1 hour).
    Route::get('whatsapp-media/{message}', [\App\Http\Controllers\Api\V1\Admin\WhatsAppInboxController::class, 'media'])
        ->name('whatsapp.media')->middleware(['signed', 'throttle:120,1']);
    Route::post('webhooks/cashfree', [\App\Http\Controllers\Api\V1\PromotionController::class, 'webhook'])->middleware('throttle:600,1');
    // The ads portal swaps a one-time code from the app or website for its own sign-in.
    Route::post('auth/handoff/exchange', [\App\Http\Controllers\Api\V1\PromotionController::class, 'exchange'])->middleware('throttle:10,1');

    // Conference guide: open to everyone, signed in or not (guests have no list).
    Route::middleware('throttle:60,1')->group(function () {
        Route::get('guide/events', [GuideController::class, 'myEvents']);
        Route::get('public/events', [EventController::class, 'publicIndex']);
        Route::get('conference', [\App\Http\Controllers\Api\V1\ConferenceTeamController::class, 'conference']);
        Route::get('events/{event}/teams', [\App\Http\Controllers\Api\V1\ConferenceTeamController::class, 'tree']);
        Route::get('public/events/{event}', [EventController::class, 'publicShow']);
        Route::get('guide/prants', [GuideController::class, 'prants']);
        Route::get('thought-for-today', [\App\Http\Controllers\Api\V1\ThoughtController::class, 'today']);
        Route::get('events/{event}/guide', [GuideController::class, 'hub']);
        Route::get('events/{event}/now', [GuideController::class, 'now']);
        Route::get('events/{event}/guide/{kind}', [GuideController::class, 'section']);
        // One search box (signed-in users get more) and the website's public settings.
        Route::get('search', [\App\Http\Controllers\Api\V1\SearchController::class, 'search'])->middleware('throttle:30,1');
        Route::get('site', [\App\Http\Controllers\Api\V1\SearchController::class, 'site']);
        Route::get('brand/logo', [Admin\BrandingController::class, 'logo']);
        Route::get('theme/banner', [Admin\ThemeController::class, 'banner']);
        // Which app versions are still allowed (force update) – read by the app at start.
        Route::get('app/version', [Admin\AppUpdateController::class, 'public']);
        // Live viewers: the app pings while someone watches.
        Route::post('live/ping', [Admin\LiveController::class, 'ping']);
        // Link previews for shared posts (WhatsApp, Facebook, X, search engines).
        Route::get('share/posts/{id}', [\App\Http\Controllers\Api\V1\ShareController::class, 'post'])->whereNumber('id');
        Route::get('share/posts/{id}/image', [\App\Http\Controllers\Api\V1\ShareController::class, 'image'])->whereNumber('id')->name('share.postImage');
        Route::get('share/posts/{id}/video', [\App\Http\Controllers\Api\V1\ShareController::class, 'video'])->whereNumber('id')->name('share.postVideo');
        Route::get('share/events/{id}', [\App\Http\Controllers\Api\V1\ShareController::class, 'event'])->whereNumber('id');
        Route::get('share/events/{id}/cover', [\App\Http\Controllers\Api\V1\ShareController::class, 'eventCover'])->whereNumber('id')->name('share.eventCover');
        Route::get('share/members/{memberId}', [\App\Http\Controllers\Api\V1\ShareController::class, 'member']);
        Route::get('share/members/{memberId}/photo', [\App\Http\Controllers\Api\V1\ShareController::class, 'memberPhoto'])->name('share.memberPhoto');
        // The community without signing in: public posts and public profiles (no replies, no contact details).
        Route::get('public/posts/{id}', [\App\Http\Controllers\Api\V1\PublicCommunityController::class, 'post'])->whereNumber('id');
        Route::get('public/members/{memberId}', [\App\Http\Controllers\Api\V1\PublicCommunityController::class, 'member']);
        Route::get('public/members/{memberId}/posts', [\App\Http\Controllers\Api\V1\PublicCommunityController::class, 'memberPosts']);
        // Help desk without an account: name + phone, then a private link to follow the ticket.
        Route::post('public/events/{event}/help', [\App\Http\Controllers\Api\V1\GuestHelpController::class, 'raise'])->middleware('throttle:guest-help');
        Route::get('public/help/{help}', [\App\Http\Controllers\Api\V1\GuestHelpController::class, 'show']);
        Route::post('public/help/{help}/reply', [\App\Http\Controllers\Api\V1\GuestHelpController::class, 'reply'])->middleware('throttle:guest-help-reply');
        Route::post('public/help/{help}/reopen', [\App\Http\Controllers\Api\V1\GuestHelpController::class, 'reopen'])->middleware('throttle:guest-help-reply');
        Route::get('public/highlights', [\App\Http\Controllers\Api\V1\PublicCommunityController::class, 'highlights']);
        Route::get('public/sitemap', [\App\Http\Controllers\Api\V1\PublicCommunityController::class, 'sitemap']);
    });

    Route::middleware(['auth:sanctum', 'throttle:api'])->group(function () {
        Route::get('auth/me', [AuthController::class, 'me']);
        Route::delete('me', [AuthController::class, 'deleteMe'])->middleware('throttle:5,1');
        Route::get('me/sessions', [AuthController::class, 'sessions']);
        Route::post('me/sessions/sign-out-others', [AuthController::class, 'signOutOthers']);
        Route::post('auth/logout', [AuthController::class, 'logout']);
        Route::post('me/devices', [\App\Http\Controllers\Api\V1\DeviceController::class, 'store']);
        Route::delete('me/devices', [\App\Http\Controllers\Api\V1\DeviceController::class, 'destroy']);
        Route::put('me/password', [AuthController::class, 'setPassword']);

        // Conference volunteer tree: my seva, team chat, heads' tools.
        Route::get('me/seva', [\App\Http\Controllers\Api\V1\ConferenceTeamController::class, 'mySeva']);
        // The karyakarta in charge of a vehicle: its passengers, and marking them picked up.
        Route::get('me/vehicles', [LogisticsController::class, 'myVehicles']);
        Route::post('me/vehicles/{vehicle}/passengers/{travel}', [LogisticsController::class, 'markPassenger'])->middleware('throttle:120,1');
        Route::get('conference-teams/{team}/delegates', [\App\Http\Controllers\Api\V1\ConferenceTeamController::class, 'delegates']);
        Route::get('teams/{team}/messages', [\App\Http\Controllers\Api\V1\ConferenceTeamController::class, 'messages']);
        Route::post('teams/{team}/messages', [\App\Http\Controllers\Api\V1\ConferenceTeamController::class, 'post'])->middleware('throttle:60,1');
        Route::post('teams/{team}/members', [\App\Http\Controllers\Api\V1\ConferenceTeamController::class, 'addMember']);
        Route::get('team-members/lookup', [\App\Http\Controllers\Api\V1\ConferenceTeamController::class, 'lookup'])->middleware('throttle:30,1');
        Route::patch('team-members/{member}', [\App\Http\Controllers\Api\V1\ConferenceTeamController::class, 'updateMember']);
        Route::delete('team-members/{member}', [\App\Http\Controllers\Api\V1\ConferenceTeamController::class, 'removeMember']);
        Route::post('teams/{team}/meetings', [\App\Http\Controllers\Api\V1\ConferenceTeamController::class, 'meeting']);
        Route::post('teams/{team}/tasks', [\App\Http\Controllers\Api\V1\ConferenceTeamController::class, 'task']);

        Route::get('me/profile', [ProfileController::class, 'show']);
        Route::patch('me/profile', [ProfileController::class, 'update']);
        Route::put('me/journey', [ProfileController::class, 'journey'])->middleware('throttle:30,1');
        Route::get('me/username-check', [ProfileController::class, 'usernameCheck']);
        Route::put('me/privacy', [ProfileController::class, 'privacy']);
        Route::put('me/email-updates', [\App\Http\Controllers\Api\V1\EmailUpdatesController::class, 'update']);
        Route::post('me/verify/send', [\App\Http\Controllers\Api\V1\ContactVerifyController::class, 'send'])->middleware('throttle:6,10');
        Route::post('me/verify/confirm', [\App\Http\Controllers\Api\V1\ContactVerifyController::class, 'confirm'])->middleware('throttle:10,10');
        Route::post('me/photo', [ProfileController::class, 'photo']);
        Route::get('me/qr', [MembershipController::class, 'qr']);

        Route::post('membership/application', [MembershipController::class, 'submit']);

        Route::get('directory', [DirectoryController::class, 'search'])->middleware('throttle:30,1');
        Route::get('sangathan/requests', [\App\Http\Controllers\Api\V1\SangathanRequestController::class, 'index']);
        Route::get('sangathan/request-options', [\App\Http\Controllers\Api\V1\SangathanRequestController::class, 'options'])->middleware('throttle:60,1');
        Route::post('sangathan/requests', [\App\Http\Controllers\Api\V1\SangathanRequestController::class, 'store'])->middleware('throttle:20,1');
        Route::get('sangathan', [\App\Http\Controllers\Api\V1\SangathanController::class, 'index']);
        Route::get('sangathan/units/{unit}', [\App\Http\Controllers\Api\V1\SangathanController::class, 'show']);
        Route::get('members/{memberId}', [DirectoryController::class, 'show']);

        // Phase 2: Vibhag spaces
        Route::get('spaces', [VibhagSpaceController::class, 'index']);
        Route::get('spaces/{vibhag}', [VibhagSpaceController::class, 'show']);
        Route::post('spaces/{vibhag}/join', [VibhagSpaceController::class, 'join']);
        Route::delete('spaces/{vibhag}/join', [VibhagSpaceController::class, 'leave']);
        Route::get('spaces/{vibhag}/posts', [VibhagSpaceController::class, 'posts']);
        Route::post('spaces/{vibhag}/posts', [VibhagSpaceController::class, 'storePost']);
        Route::get('spaces/{vibhag}/members', [VibhagSpaceController::class, 'members']);

        // Meetings and calls
        Route::get('meetings', [MeetingController::class, 'index']);
        Route::post('meetings', [MeetingController::class, 'store']);
        Route::get('meetings/{meeting}', [MeetingController::class, 'show']);
        Route::post('meetings/{meeting}/rsvp', [MeetingController::class, 'rsvp']);
        Route::post('meetings/{meeting}/join', [MeetingController::class, 'join']);
        Route::post('meetings/{meeting}/cancel', [MeetingController::class, 'cancel']);
        Route::put('meetings/{meeting}/minutes', [MeetingController::class, 'minutes']);
        Route::get('meetings/{meeting}/calendar.ics', [MeetingController::class, 'ics']);
        Route::get('me/action-items', [MeetingController::class, 'myActionItems']);
        Route::post('action-items/{actionItem}/done', [MeetingController::class, 'completeActionItem']);

        // Circulars, activity reports, notifications
        Route::get('circulars', [CircularController::class, 'index']);
        Route::get('circulars/{id}', [CircularController::class, 'show'])->whereNumber('id');
        Route::get('activity-reports/types', [ActivityReportController::class, 'types']);
        Route::post('activity-reports', [ActivityReportController::class, 'store']);
        Route::get('me/activity-reports', [ActivityReportController::class, 'mine']);
        Route::get('notifications', [NotificationController::class, 'index']);

        // Phase 3: events, passes, gate check-in
        Route::get('events', [EventController::class, 'index']);
        Route::get('events/{event}', [EventController::class, 'show']);
        Route::post('events/{event}/register', [EventController::class, 'register']);
        Route::post('events/{event}/cancel-registration', [EventController::class, 'cancel']);
        Route::get('me/passes', [EventController::class, 'passes']);
        Route::get('me/check-in-events', [CheckInController::class, 'myEvents']);
        Route::get('events/{event}/roster', [CheckInController::class, 'roster']);
        Route::get('events/{event}/check-in/search', [CheckInController::class, 'search']);
        Route::post('events/{event}/check-in', [CheckInController::class, 'scan']);
        Route::post('events/{event}/check-in/batch', [CheckInController::class, 'batch']);
        Route::post('events/{event}/registrations/{registration}/check-in', [CheckInController::class, 'manual']);

        // Phase 4: event-day operations
        Route::get('me/duties', [OperationsController::class, 'myDuties']);
        Route::post('duties/{duty}/respond', [OperationsController::class, 'respond']);
        Route::post('duties/{duty}/progress', [OperationsController::class, 'progress']);
        Route::get('me/teams', [OperationsController::class, 'myTeams']);
        Route::get('events/{event}/announcements', [OperationsController::class, 'announcements']);
        Route::post('events/{event}/help', [OperationsController::class, 'raiseHelp']);
        Route::get('me/help', [OperationsController::class, 'myHelp']);
        Route::get('help/{help}', [OperationsController::class, 'showHelp']);
        Route::post('help/{help}/reply', [OperationsController::class, 'reply']);
        Route::post('help/{help}/reopen', [OperationsController::class, 'reopen']);

        // Phase 5: logistics and opt-in live location
        Route::get('events/{event}/my-logistics', [LogisticsController::class, 'mine']);
        Route::put('events/{event}/travel', [LogisticsController::class, 'saveTravel']);
        Route::get('events/{event}/meal-sessions', [LogisticsController::class, 'meals']);
        Route::post('events/{event}/meal-sessions/{meal}/serve', [LogisticsController::class, 'serve']);
        Route::post('events/{event}/location-sessions', [LogisticsController::class, 'startSharing']);
        Route::post('location-sessions/{session}/points', [LogisticsController::class, 'point'])->middleware('throttle:20,1');
        Route::post('location-sessions/{session}/stop', [LogisticsController::class, 'stopSharing']);
        Route::get('events/{event}/team-locations', [LogisticsController::class, 'teamLocations']);

        // Phase 6: community feed
        Route::get('me/guide-events', [GuideController::class, 'myEvents']);
        Route::get('magazine', [GuideController::class, 'magazine']);
        Route::get('events/{event}/delegate', [DelegateController::class, 'show']);
        Route::put('events/{event}/delegate', [DelegateController::class, 'save']);
        Route::delete('events/{event}/delegate', [DelegateController::class, 'cancel']);
        Route::get('events/{event}/return-travel', [\App\Http\Controllers\Api\V1\ReturnTravelController::class, 'show']);
        Route::put('events/{event}/return-travel', [\App\Http\Controllers\Api\V1\ReturnTravelController::class, 'save']);
        Route::get('feed', [FeedController::class, 'feed']);
        Route::get('ads', [\App\Http\Controllers\Api\V1\AdController::class, 'index']);
        // Paid promotions (ads.abvpconnect.org).
        Route::post('auth/handoff', [\App\Http\Controllers\Api\V1\PromotionController::class, 'handoff'])->middleware('throttle:20,1');
        Route::get('promotions/options', [\App\Http\Controllers\Api\V1\PromotionController::class, 'options']);
        Route::post('promotions/quote', [\App\Http\Controllers\Api\V1\PromotionController::class, 'quote'])->middleware('throttle:60,1');
        Route::get('promotions', [\App\Http\Controllers\Api\V1\PromotionController::class, 'index']);
        Route::post('promotions', [\App\Http\Controllers\Api\V1\PromotionController::class, 'store'])->middleware('throttle:20,1');
        Route::get('promotions/{ad}', [\App\Http\Controllers\Api\V1\PromotionController::class, 'show'])->whereNumber('ad');
        Route::delete('promotions/{ad}', [\App\Http\Controllers\Api\V1\PromotionController::class, 'destroy'])->whereNumber('ad');
        Route::post('promotions/{ad}/pay', [\App\Http\Controllers\Api\V1\PromotionController::class, 'pay'])->whereNumber('ad')->middleware('throttle:10,1');
        Route::post('promotions/{ad}/verify', [\App\Http\Controllers\Api\V1\PromotionController::class, 'verify'])->whereNumber('ad')->middleware('throttle:30,1');
        Route::post('ads/{ad}/impression', [\App\Http\Controllers\Api\V1\AdController::class, 'impression'])->middleware('throttle:120,1');
        Route::post('ads/{ad}/click', [\App\Http\Controllers\Api\V1\AdController::class, 'click'])->middleware('throttle:60,1');
        Route::post('ads/network', [\App\Http\Controllers\Api\V1\AdController::class, 'network'])->middleware('throttle:120,1');
        Route::get('feed/trending', [FeedController::class, 'trending']);
        Route::post('posts', [FeedController::class, 'store'])->middleware('throttle:posts');
        Route::get('posts/{id}', [FeedController::class, 'show'])->whereNumber('id');
        Route::delete('posts/{post}', [FeedController::class, 'destroy']);
        Route::patch('posts/{post}', [FeedController::class, 'update'])->middleware('throttle:posts');
        Route::post('posts/{id}/like', [FeedController::class, 'like'])->whereNumber('id');
        Route::post('posts/{id}/save', [FeedController::class, 'save'])->whereNumber('id');
        Route::get('me/saved', [FeedController::class, 'saved']);
        Route::delete('posts/{id}/repost', [FeedController::class, 'undoRepost'])->whereNumber('id');
        Route::post('posts/{id}/tag', [FeedController::class, 'approveTag'])->whereNumber('id');
        Route::delete('posts/{id}/tag', [FeedController::class, 'removeTag'])->whereNumber('id');
        Route::get('me/tag-requests', [FeedController::class, 'tagRequests']);
        Route::get('people/suggest', [FeedController::class, 'suggestPeople']);
        Route::post('posts/{id}/view', [FeedController::class, 'view'])->whereNumber('id')->middleware('throttle:120,1');
        Route::post('posts/{id}/comments', [FeedController::class, 'comment'])->whereNumber('id')->middleware('throttle:posts');
        Route::delete('comments/{comment}', [FeedController::class, 'deleteComment']);
        Route::post('posts/{id}/report', [FeedController::class, 'report'])->whereNumber('id');
        Route::post('members/{memberId}/follow', [FeedController::class, 'follow']);
        Route::post('members/{memberId}/block', [FeedController::class, 'block']);
        Route::delete('members/{memberId}/block', [FeedController::class, 'unblock']);
        Route::get('me/blocked', [FeedController::class, 'blocked']);
        // Chat (one-to-one text, like Instagram direct messages)
        Route::get('chats', [\App\Http\Controllers\Api\V1\ChatController::class, 'index']);
        Route::get('chats/unread', [\App\Http\Controllers\Api\V1\ChatController::class, 'unread']);
        Route::get('chats/official', [\App\Http\Controllers\Api\V1\ChatController::class, 'official']);
        Route::post('chats/official/read', [\App\Http\Controllers\Api\V1\ChatController::class, 'officialRead']);
        Route::post('chats', [\App\Http\Controllers\Api\V1\ChatController::class, 'start'])->middleware('throttle:chat-start');
        Route::get('chats/{id}', [\App\Http\Controllers\Api\V1\ChatController::class, 'show'])->whereNumber('id');
        Route::delete('chats/{id}', [\App\Http\Controllers\Api\V1\ChatController::class, 'destroy'])->whereNumber('id');
        Route::get('chats/{id}/messages', [\App\Http\Controllers\Api\V1\ChatController::class, 'messages'])->whereNumber('id');
        Route::post('chats/{id}/messages', [\App\Http\Controllers\Api\V1\ChatController::class, 'send'])->whereNumber('id')->middleware('throttle:chat-send');
        Route::post('chats/{id}/read', [\App\Http\Controllers\Api\V1\ChatController::class, 'read'])->whereNumber('id');
        Route::post('chats/{id}/accept', [\App\Http\Controllers\Api\V1\ChatController::class, 'accept'])->whereNumber('id');
        Route::post('chats/{id}/mute', [\App\Http\Controllers\Api\V1\ChatController::class, 'mute'])->whereNumber('id');
        Route::delete('chats/{id}/messages/{messageId}', [\App\Http\Controllers\Api\V1\ChatController::class, 'unsend'])->whereNumber('id')->whereNumber('messageId');
        Route::post('chats/{id}/messages/{messageId}/report', [\App\Http\Controllers\Api\V1\ChatController::class, 'report'])->whereNumber('id')->whereNumber('messageId')->middleware('throttle:20,1');
        Route::get('members/{memberId}/posts', [FeedController::class, 'memberPosts']);
        Route::get('members/{memberId}/tagged', [FeedController::class, 'tagged']);
        Route::get('members/{memberId}/{list}', [FeedController::class, 'people'])->whereIn('list', ['followers', 'following']);
        Route::post('notifications/read-all', [NotificationController::class, 'readAll']);
        Route::delete('notifications/{id}', [NotificationController::class, 'destroy'])->whereNumber('id');
        Route::delete('notifications', [NotificationController::class, 'clear']);
        Route::post('qr/verify', [DirectoryController::class, 'verifyQr']);

        Route::prefix('admin')->middleware(\App\Http\Middleware\AdminTwoStepGate::class)->group(function () {
            Route::get('dashboard', Admin\DashboardController::class);

            Route::get('applications', [Admin\ApplicationController::class, 'index']);
            Route::get('applications/{application}', [Admin\ApplicationController::class, 'show']);
            Route::post('applications/{application}/approve', [Admin\ApplicationController::class, 'approve']);
            Route::post('applications/{application}/return', [Admin\ApplicationController::class, 'returnForCorrection']);
            Route::post('applications/{application}/reject', [Admin\ApplicationController::class, 'reject']);

            Route::get('members', [Admin\MemberController::class, 'index']);
            Route::get('accounts', [Admin\MemberController::class, 'accounts']);
            Route::get('accounts/export', [Admin\MemberController::class, 'export']);
            Route::get('people/lookup', [Admin\MemberController::class, 'lookup']);
            Route::post('accounts', [Admin\AccountController::class, 'store']);
            Route::get('accounts/{user}', [Admin\AccountController::class, 'show']);
            Route::get('accounts/{user}/social', [Admin\AccountController::class, 'social']);
            Route::patch('accounts/{user}', [Admin\AccountController::class, 'update']);
            Route::post('accounts/{user}/photo', [Admin\AccountController::class, 'photo']);
            Route::delete('accounts/{user}/photo', [Admin\AccountController::class, 'removePhoto']);
            Route::post('accounts/{user}/verify', [Admin\AccountController::class, 'verify']);
            Route::put('accounts/{user}/delegate', [Admin\AccountController::class, 'delegate']);
            Route::get('accounts/{user}/conference', [Admin\PersonConferenceController::class, 'show']);
            Route::post('accounts/{user}/conference/registration', [Admin\PersonConferenceController::class, 'registration']);
            Route::put('accounts/{user}/conference/stay', [Admin\PersonConferenceController::class, 'stay']);
            Route::put('accounts/{user}/conference/pickup', [Admin\PersonConferenceController::class, 'pickup']);
            Route::post('accounts/{user}/block', [Admin\AccountController::class, 'block']);
            Route::put('accounts/{user}/password', [Admin\AccountController::class, 'setPassword']);
            Route::delete('accounts/{user}', [Admin\AccountController::class, 'destroy']);
            Route::get('members/{profile}', [Admin\MemberController::class, 'show']);
            Route::post('members/{profile}/verify', [Admin\MemberController::class, 'verify']);

            Route::get('vibhags', [Admin\VibhagController::class, 'index']);
            Route::post('vibhags', [Admin\VibhagController::class, 'store']);
            Route::patch('vibhags/{vibhag}', [Admin\VibhagController::class, 'update']);

            Route::get('org-units', [Admin\OrgUnitController::class, 'index']);
            Route::post('org-units/import-prants', [Admin\OrgUnitController::class, 'importPrants']);
            Route::post('org-units', [Admin\OrgUnitController::class, 'store']);
            Route::patch('org-units/{orgUnit}', [Admin\OrgUnitController::class, 'update']);

            Route::get('role-assignments', [Admin\RoleAssignmentController::class, 'index']);
            Route::post('role-assignments', [Admin\RoleAssignmentController::class, 'store']);
            Route::delete('role-assignments/{roleAssignment}', [Admin\RoleAssignmentController::class, 'destroy']);

            Route::post('responsibilities', [Admin\ResponsibilityController::class, 'store']);
            Route::patch('responsibilities/{responsibility}', [Admin\ResponsibilityController::class, 'update']);


            Route::get('analytics', Admin\AnalyticsController::class);
            Route::get('insights/areas', Admin\PrantInsightsController::class);
            Route::get('insights/leaderboard', Admin\LeaderboardController::class);
            Route::get('insights/content', Admin\ContentInsightsController::class);
            Route::get('sangathan/{unit?}', [Admin\SangathanController::class, 'show'])->whereNumber('unit');
            Route::post('sangathan/members', [Admin\SangathanController::class, 'store']);
            Route::delete('sangathan/members/{member}', [Admin\SangathanController::class, 'destroy']);
            Route::get('sangathan/requests', [Admin\SangathanController::class, 'requests']);
            Route::post('sangathan/requests/{sangathanRequest}/review', [Admin\SangathanController::class, 'review']);
            Route::get('sangathan/settings', [Admin\SangathanController::class, 'settings']);
            Route::put('sangathan/settings', [Admin\SangathanController::class, 'settings']);
            Route::get('analytics/usage', Admin\UsageController::class);
            Route::get('circulars', [Admin\CircularController::class, 'index']);
            Route::post('circulars', [Admin\CircularController::class, 'store']);
            Route::post('circulars/{circular}/remind', [Admin\CircularController::class, 'remind']);
            Route::get('meetings', [Admin\MeetingController::class, 'index']);
            Route::get('activity-reports', [Admin\ActivityReportController::class, 'index']);

            Route::get('events', [Admin\EventController::class, 'index']);
            Route::post('events', [Admin\EventController::class, 'store']);
            Route::get('events/{event}', [Admin\EventController::class, 'show']);
            Route::patch('events/{event}', [Admin\EventController::class, 'update']);
            Route::post('events/{event}/publish', [Admin\EventController::class, 'publish']);
            Route::post('events/{event}/cancel', [Admin\EventController::class, 'cancel']);
            Route::get('events/{event}/registrations', [Admin\EventController::class, 'registrations']);
            Route::post('events/{event}/registrations/{registration}/decide', [Admin\EventController::class, 'decide']);
            Route::post('events/{event}/registrations/{registration}/remove', [Admin\EventController::class, 'removeRegistration']);
            Route::post('events/{event}/registrations/{registration}/restore', [Admin\EventController::class, 'restoreRegistration']);
            Route::post('events/{event}/guests', [Admin\EventController::class, 'inviteGuest']);
            Route::get('events/{event}/staff', [Admin\EventController::class, 'staff']);
            Route::post('events/{event}/staff', [Admin\EventController::class, 'addStaff']);
            Route::delete('events/{event}/staff/{staff}', [Admin\EventController::class, 'removeStaff']);
            Route::get('events/{event}/live', [Admin\EventController::class, 'live']);
            Route::get('events/{event}/teams', [Admin\OperationsController::class, 'teams']);
            Route::get('events/{event}/conference-teams', [Admin\ConferenceTeamAdminController::class, 'index']);
            Route::post('events/{event}/conference-teams', [Admin\ConferenceTeamAdminController::class, 'store']);
            Route::post('events/{event}/conference-teams/load-sheet', [Admin\ConferenceTeamAdminController::class, 'loadSheet']);
            Route::post('events/{event}/conference-teams/import', [Admin\ConferenceTeamAdminController::class, 'import']);
            Route::get('events/{event}/conference-teams/export', [Admin\ConferenceTeamAdminController::class, 'export']);
            Route::post('events/{event}/conference-teams/reorder', [Admin\ConferenceTeamAdminController::class, 'reorder']);
            Route::post('conference-teams/{team}/members/reorder', [Admin\ConferenceTeamAdminController::class, 'reorderMembers']);
            Route::patch('conference-teams/{team}', [Admin\ConferenceTeamAdminController::class, 'update']);
            Route::delete('conference-teams/{team}', [Admin\ConferenceTeamAdminController::class, 'destroy']);
            Route::post('events/{event}/teams', [Admin\OperationsController::class, 'storeTeam']);
            Route::delete('events/{event}/teams/{team}', [Admin\OperationsController::class, 'deleteTeam']);
            Route::get('events/{event}/duties', [Admin\OperationsController::class, 'duties']);
            Route::post('events/{event}/duties', [Admin\OperationsController::class, 'assign']);
            Route::patch('events/{event}/duties/{duty}', [Admin\OperationsController::class, 'updateDuty']);
            Route::delete('events/{event}/duties/{duty}', [Admin\OperationsController::class, 'cancelDuty']);
            Route::get('events/{event}/help', [Admin\OperationsController::class, 'help']);
            // The help desk on its own page: every event the admin coordinates.
            Route::get('help', [Admin\HelpDeskController::class, 'index']);
            Route::get('help/{help}', [Admin\HelpDeskController::class, 'show']);
            Route::patch('help/{help}', [Admin\HelpDeskController::class, 'update']);
            Route::patch('events/{event}/help/{help}', [Admin\OperationsController::class, 'updateHelp']);
            Route::get('events/{event}/announcements', [Admin\OperationsController::class, 'announcements']);
            Route::post('events/{event}/announcements', [Admin\OperationsController::class, 'announce']);
            Route::get('events/{event}/logistics', [Admin\LogisticsController::class, 'overview']);
            Route::get('events/{event}/dashboard', [Admin\ConferenceDashboardController::class, 'show']);
            Route::get('events/{event}/dashboard/export', [Admin\ConferenceDashboardController::class, 'export'])->middleware('throttle:30,1');
            Route::post('events/{event}/cover', [Admin\EventController::class, 'cover']);
            Route::delete('events/{event}/cover', [Admin\EventController::class, 'removeCover']);
            Route::get('events/{event}/guide', [Admin\GuideController::class, 'index']);
            Route::put('events/{event}/guide/settings', [Admin\GuideController::class, 'settings']);
            Route::post('events/{event}/guide/items', [Admin\GuideController::class, 'store']);
            Route::post('events/{event}/guide/reorder', [Admin\GuideController::class, 'reorder']);
            Route::post('events/{event}/guide/campus-map', [Admin\GuideController::class, 'uploadCampusMap']);
            Route::delete('events/{event}/guide/campus-map', [Admin\GuideController::class, 'removeCampusMap']);
            Route::put('guide-items/{item}/pin', [Admin\GuideController::class, 'pin']);
            Route::patch('guide-items/{item}', [Admin\GuideController::class, 'update']);
            Route::delete('guide-items/{item}', [Admin\GuideController::class, 'destroy']);
            Route::post('guide-items/{item}/photos', [Admin\GuideController::class, 'addPhoto']);
            Route::delete('guide-items/{item}/photos/{index}', [Admin\GuideController::class, 'removePhoto'])->whereNumber('index');
            Route::post('guide-items/{item}/videos', [Admin\GuideController::class, 'addVideo']);
            Route::delete('guide-items/{item}/videos/{index}', [Admin\GuideController::class, 'removeVideo'])->whereNumber('index');
            Route::get('moderation', [Admin\ModerationController::class, 'index']);
            Route::get('moderation/settings', [Admin\ModerationController::class, 'settings']);
            Route::put('moderation/settings', [Admin\ModerationController::class, 'saveSettings']);
            Route::post('moderation/posts/{post}', [Admin\ModerationController::class, 'act']);
            Route::post('moderation/posts/{post}/boost', [Admin\ModerationController::class, 'boost']);
            Route::delete('moderation/posts/{post}/boost', [Admin\ModerationController::class, 'unboost']);
            Route::delete('moderation/posts/{post}', [Admin\ModerationController::class, 'destroy']);
            Route::get('moderation/posts/{post}/comments', [Admin\ModerationController::class, 'comments']);
            Route::get('moderation/posts/{post}/likes', [Admin\ModerationController::class, 'likes']);
            Route::delete('moderation/comments/{comment}', [Admin\ModerationController::class, 'destroyComment']);
            Route::get('settings/sign-in', [Admin\SignInSettingsController::class, 'show']);
            Route::put('settings/sign-in', [Admin\SignInSettingsController::class, 'update']);
            Route::post('settings/sign-in/test-sms', [Admin\SignInSettingsController::class, 'testSms'])->middleware('throttle:5,10');
            Route::get('settings/whatsapp', [Admin\WhatsAppSettingsController::class, 'show']);
            Route::put('settings/whatsapp', [Admin\WhatsAppSettingsController::class, 'update']);
            Route::post('settings/whatsapp/test', [Admin\WhatsAppSettingsController::class, 'test'])->middleware('throttle:5,10');
            Route::post('settings/health', Admin\HealthController::class)->middleware('throttle:10,1');
            Route::get('thoughts', [Admin\ThoughtController::class, 'index']);
            Route::post('thoughts', [Admin\ThoughtController::class, 'store']);
            Route::put('thoughts/{thought}', [Admin\ThoughtController::class, 'update']);
            Route::delete('thoughts/{thought}', [Admin\ThoughtController::class, 'destroy']);
            Route::get('settings/mail', [Admin\MailSettingsController::class, 'show']);
            Route::put('settings/mail', [Admin\MailSettingsController::class, 'update']);
            Route::post('settings/mail/test', [Admin\MailSettingsController::class, 'test'])->middleware('throttle:5,10');
            Route::get('push', [Admin\PushController::class, 'show']);
            Route::put('push', [Admin\PushController::class, 'update']);
            Route::post('push/test', [Admin\PushController::class, 'test'])->middleware('throttle:10,1');
            Route::get('site-status', [Admin\SiteStatusController::class, 'show']);
            Route::get('announcement', [Admin\AnnouncementController::class, 'show']);
            Route::get('ads', [Admin\AdAdminController::class, 'index']);
            Route::get('promotions', [Admin\PromotionAdminController::class, 'index']);
            Route::put('promotions/settings', [Admin\PromotionAdminController::class, 'settings']);
            Route::post('promotions/{ad}/approve', [Admin\PromotionAdminController::class, 'approve']);
            Route::post('promotions/{ad}/reject', [Admin\PromotionAdminController::class, 'reject']);
            Route::post('promotions/{ad}/retry-refund', [Admin\PromotionAdminController::class, 'retryRefund']);
            Route::post('promotions/{ad}/pause', [Admin\PromotionAdminController::class, 'pause']);
            Route::put('ads/settings', [Admin\AdAdminController::class, 'settings']);
            Route::get('ads/insights', [Admin\AdAdminController::class, 'insights']);
            Route::get('ads/{ad}/insights', [Admin\AdAdminController::class, 'adInsights'])->whereNumber('ad');
            Route::post('ads', [Admin\AdAdminController::class, 'store']);
            Route::post('ads/{ad}', [Admin\AdAdminController::class, 'update']);
            Route::post('ads/{ad}/complete', [Admin\AdAdminController::class, 'complete']);
            Route::delete('ads/{ad}', [Admin\AdAdminController::class, 'destroy']);
            Route::get('branding', [Admin\BrandingController::class, 'show']);
            Route::get('theme', [Admin\ThemeController::class, 'show']);
            Route::put('theme', [Admin\ThemeController::class, 'update']);
            Route::post('theme/banner', [Admin\ThemeController::class, 'upload']);
            Route::post('branding/logo', [Admin\BrandingController::class, 'uploadLogo']);
            Route::delete('branding/logo', [Admin\BrandingController::class, 'removeLogo']);
            Route::put('branding/icon', [Admin\BrandingController::class, 'setIcon']);
            Route::put('announcement', [Admin\AnnouncementController::class, 'update']);
            Route::put('site-status', [Admin\SiteStatusController::class, 'update']);
            Route::get('broadcasts', [Admin\BroadcastController::class, 'index']);
            Route::post('broadcasts/preview', [Admin\BroadcastController::class, 'preview']);
            // Admin announcements: a safety cap against a stuck button, high enough for a live event.
            Route::post('broadcasts', [Admin\BroadcastController::class, 'store'])->middleware('throttle:60,10');
            Route::get('email-campaigns', [Admin\EmailCampaignController::class, 'index']);
            Route::post('email-campaigns/preview', [Admin\EmailCampaignController::class, 'preview']);
            Route::post('email-campaigns/test', [Admin\EmailCampaignController::class, 'test'])->middleware('throttle:20,60');
            Route::post('email-campaigns', [Admin\EmailCampaignController::class, 'store'])->middleware('throttle:10,60');
            Route::post('email-campaigns/{campaign}/cancel', [Admin\EmailCampaignController::class, 'cancel']);
            Route::put('email-campaigns/welcome', [Admin\EmailCampaignController::class, 'welcome']);
            Route::put('email-campaigns/digest', [Admin\EmailCampaignController::class, 'digest']);
            Route::get('whatsapp-campaigns', [Admin\WhatsAppCampaignController::class, 'index']);
            Route::get('whatsapp-campaigns/templates', [Admin\WhatsAppCampaignController::class, 'templates'])->middleware('throttle:30,1');
            Route::post('whatsapp-campaigns/preview', [Admin\WhatsAppCampaignController::class, 'preview']);
            Route::get('whatsapp-campaigns/people', [Admin\WhatsAppCampaignController::class, 'people'])->middleware('throttle:120,1');
            Route::post('whatsapp-campaigns/test', [Admin\WhatsAppCampaignController::class, 'test'])->middleware('throttle:20,60');
            Route::post('whatsapp-campaigns', [Admin\WhatsAppCampaignController::class, 'store'])->middleware('throttle:20,60');
            Route::post('whatsapp-campaigns/{campaign}/cancel', [Admin\WhatsAppCampaignController::class, 'cancel']);
            Route::get('whatsapp-campaigns/{campaign}/failures', [Admin\WhatsAppCampaignController::class, 'failures']);
            Route::get('whatsapp-insights', [Admin\WhatsAppInboxController::class, 'insights'])->middleware('throttle:30,1');
            Route::get('whatsapp-inbox/health', [Admin\WhatsAppInboxController::class, 'health'])->middleware('throttle:20,1');
            Route::post('whatsapp-inbox/subscribe', [Admin\WhatsAppInboxController::class, 'subscribe'])->middleware('throttle:10,10');
            Route::get('whatsapp-inbox', [Admin\WhatsAppInboxController::class, 'index']);
            Route::post('whatsapp-inbox/start', [Admin\WhatsAppInboxController::class, 'start'])->middleware('throttle:30,60');
            Route::get('whatsapp-inbox/{chat}', [Admin\WhatsAppInboxController::class, 'show']);
            Route::post('whatsapp-inbox/{chat}/reply', [Admin\WhatsAppInboxController::class, 'reply'])->middleware('throttle:120,1');
            Route::post('whatsapp-inbox/{chat}/template', [Admin\WhatsAppInboxController::class, 'template'])->middleware('throttle:60,60');
            Route::delete('whatsapp-inbox/{chat}', [Admin\WhatsAppInboxController::class, 'destroy']);
            Route::get('direct-emails', [Admin\DirectEmailController::class, 'index']);
            Route::get('direct-emails/people', [Admin\DirectEmailController::class, 'people'])->middleware('throttle:120,1');
            Route::post('direct-emails', [Admin\DirectEmailController::class, 'send'])->middleware('throttle:30,60');
            Route::get('app-links', [Admin\AppLinksController::class, 'show']);
            Route::put('app-links', [Admin\AppLinksController::class, 'update']);
            Route::get('app-update', [Admin\AppUpdateController::class, 'show']);
            Route::put('app-update', [Admin\AppUpdateController::class, 'update']);
            Route::get('live', [Admin\LiveController::class, 'show']);
            Route::put('live', [Admin\LiveController::class, 'update']);
            Route::get('event-photos', [Admin\EventPhotosController::class, 'show']);
            Route::put('event-photos', [Admin\EventPhotosController::class, 'update']);
            Route::get('seo', [Admin\SeoController::class, 'show']);
            Route::post('seo/submit', [Admin\SeoController::class, 'submit'])->middleware('throttle:6,60');
            Route::get('access/roles', [Admin\AccessRolesController::class, 'index']);
            Route::post('access/roles', [Admin\AccessRolesController::class, 'store']);
            Route::patch('access/roles/{key}', [Admin\AccessRolesController::class, 'update']);
            Route::delete('access/roles/{key}', [Admin\AccessRolesController::class, 'destroy']);
            Route::get('security/overview', [Admin\SecurityController::class, 'overview']);
            Route::get('security/logins', [Admin\SecurityController::class, 'logins']);
            Route::get('chat', [Admin\ChatAdminController::class, 'settings']);
            Route::put('chat', [Admin\ChatAdminController::class, 'update']);
            Route::get('chat/reports', [Admin\ChatAdminController::class, 'reports']);
            Route::get('chat/announcements', [Admin\ChatAdminController::class, 'announcements']);
            Route::post('chat/announcements', [Admin\ChatAdminController::class, 'announce'])->middleware('throttle:20,60');
            Route::delete('chat/announcements/{id}', [Admin\ChatAdminController::class, 'unannounce'])->whereNumber('id');
            Route::post('chat/reports/{id}/review', [Admin\ChatAdminController::class, 'review'])->whereNumber('id');
            Route::get('security/blocked', [Admin\SecurityController::class, 'blocked']);
            Route::post('security/blocked', [Admin\SecurityController::class, 'block']);
            Route::delete('security/blocked/{id}', [Admin\SecurityController::class, 'unblock'])->whereNumber('id');
            Route::get('security/accounts/{user}/sessions', [Admin\SecurityController::class, 'sessions']);
            Route::post('security/accounts/{user}/sign-out', [Admin\SecurityController::class, 'signOutEverywhere']);
            Route::get('settings/website', [Admin\SiteSettingsController::class, 'show']);
            Route::put('settings/website', [Admin\SiteSettingsController::class, 'update']);
            Route::get('settings/features', [Admin\FeaturesController::class, 'show']);
            Route::put('settings/features', [Admin\FeaturesController::class, 'update']);
            Route::get('settings/storage', [Admin\SettingsController::class, 'storage']);
            Route::put('settings/storage', [Admin\SettingsController::class, 'update']);
            Route::post('settings/storage/test', [Admin\SettingsController::class, 'test']);
            Route::post('settings/storage/copy', [Admin\SettingsController::class, 'copyToSpaces']);
            Route::post('settings/storage/free-local', [Admin\SettingsController::class, 'freeLocal']);
            Route::post('events/{event}/stays', [Admin\LogisticsController::class, 'storeStay']);
            Route::patch('events/{event}/stays/{stay}', [Admin\LogisticsController::class, 'updateStay']);
            Route::delete('events/{event}/stays/{stay}', [Admin\LogisticsController::class, 'deleteStay']);
            Route::post('events/{event}/rooms/{room}/allocate', [Admin\LogisticsController::class, 'allocate']);
            Route::post('events/{event}/stays/auto-allocate', [Admin\LogisticsController::class, 'autoAllocate']);
            Route::post('events/{event}/allocations/{allocation}', [Admin\LogisticsController::class, 'stayAction']);
            Route::post('events/{event}/meal-sessions', [Admin\LogisticsController::class, 'storeMeal']);
            Route::delete('events/{event}/meal-sessions/{meal}', [Admin\LogisticsController::class, 'deleteMeal']);
            Route::patch('events/{event}/meal-sessions/{meal}', [Admin\LogisticsController::class, 'updateMeal']);
            Route::post('events/{event}/vehicles', [Admin\LogisticsController::class, 'storeVehicle']);
            Route::delete('events/{event}/vehicles/{vehicle}', [Admin\LogisticsController::class, 'deleteVehicle']);
            Route::get('events/{event}/arrivals', [Admin\LogisticsController::class, 'arrivals']);
            Route::post('events/{event}/arrivals/assign', [Admin\LogisticsController::class, 'assignVehicle']);
            Route::post('events/{event}/arrivals/{travel}/picked-up', [Admin\LogisticsController::class, 'pickedUp']);
            Route::get('events/{event}/departures', [Admin\LogisticsController::class, 'departures']);
            Route::post('events/{event}/departures/{travel}/dropped', [Admin\LogisticsController::class, 'dropped']);
        });
    });
});
