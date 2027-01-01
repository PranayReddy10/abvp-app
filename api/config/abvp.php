<?php

return [
    // Public website and the ads portal (ads.abvpconnect.org), used in links and payment returns.
    'web_url' => env('PUBLIC_WEB_URL', 'https://abvpconnect.org'),
    'ads_url' => env('ADS_URL', 'https://ads.abvpconnect.org'),


    /*
    | One-time passwords sent by SMS for sign-in.
    */
    'otp' => [
        'length' => 6,
        'ttl_minutes' => (int) env('OTP_TTL_MINUTES', 5),
        'max_attempts' => 5,
        // Only honoured when APP_ENV is local or testing. Never set in production.
        'fixed_code' => env('OTP_FIXED_CODE'),
    ],

    'sms' => [
        // "log" writes the message to the Laravel log (development).
        // "msg91" sends through MSG91's Flow API (production, DLT-registered).
        'driver' => env('SMS_DRIVER', 'log'),
        'msg91' => [
            'auth_key' => env('MSG91_AUTH_KEY'),
            'otp_template_id' => env('MSG91_OTP_TEMPLATE_ID'),
        ],
        // "twofactor" sends through 2Factor.in (custom OTP API).
        'twofactor' => [
            'api_key' => env('TWOFACTOR_API_KEY'),
            'template' => env('TWOFACTOR_TEMPLATE'),
        ],
        // "smsalert" sends through SMS Alert (smsalert.co.in).
        'smsalert' => [
            'api_key' => env('SMSALERT_API_KEY'),
            'sender' => env('SMSALERT_SENDER'),
            'text' => env('SMSALERT_TEXT'),
        ],
    ],

    // Disk for member photos and documents. Use "spaces" in production.
    'media_disk' => env('MEDIA_DISK', 'local'),

    // Makes cover pictures for uploaded videos (apt install ffmpeg). Without it videos have no cover.
    'ffmpeg' => env('FFMPEG_PATH', 'ffmpeg'),

    // Secret used to sign member QR tokens. Falls back to APP_KEY.
    'qr_secret' => env('QR_SECRET'),

    /*
    | Access roles. A role is always held inside a scope (an organisational unit
    | and everything below it). "rank" decides who may assign which role:
    | an admin can only assign roles ranked lower than their own.
    */
    'roles' => [
        'super_admin' => ['label' => 'Super Admin', 'rank' => 100],
        'national_admin' => ['label' => 'National Admin', 'rank' => 90],
        'state_admin' => ['label' => 'State Admin', 'rank' => 70],
        'district_admin' => ['label' => 'District Admin', 'rank' => 50],
        'vibhag_admin' => ['label' => 'Vibhag Admin', 'rank' => 40],
        'verification_officer' => ['label' => 'Verification Officer', 'rank' => 30],
    ],

    'permissions' => [
        'admin.access' => ['super_admin', 'national_admin', 'state_admin', 'district_admin', 'vibhag_admin', 'verification_officer'],
        'members.view' => ['super_admin', 'national_admin', 'state_admin', 'district_admin', 'vibhag_admin', 'verification_officer'],
        'members.verify' => ['super_admin', 'national_admin', 'state_admin', 'district_admin'],
        'accounts.manage' => ['super_admin', 'national_admin', 'state_admin', 'district_admin'],
        'feed.moderate' => ['super_admin', 'national_admin', 'state_admin', 'district_admin'],
        // Reading reported private messages: top admins only.
        'chat.reports' => ['super_admin', 'national_admin'],
        'members.review' => ['super_admin', 'national_admin', 'state_admin', 'district_admin', 'verification_officer'],
        'org.manage' => ['super_admin', 'national_admin', 'state_admin'],
        'vibhags.manage' => ['super_admin', 'national_admin'],
        'roles.assign' => ['super_admin', 'national_admin', 'state_admin', 'district_admin'],
        'responsibilities.manage' => ['super_admin', 'national_admin', 'state_admin', 'district_admin'],
        'settings.manage' => ['super_admin'],
        // Phase 2. A role tied to one Vibhag only works for that Vibhag.
        'meetings.schedule' => ['super_admin', 'national_admin', 'state_admin', 'district_admin', 'vibhag_admin'],
        'circulars.issue' => ['super_admin', 'national_admin', 'state_admin', 'district_admin', 'vibhag_admin'],
        'notifications.send' => ['super_admin', 'national_admin', 'state_admin', 'district_admin'],
        'vibhag.post' => ['super_admin', 'national_admin', 'state_admin', 'district_admin', 'vibhag_admin'],
        'reports.view' => ['super_admin', 'national_admin', 'state_admin', 'district_admin', 'vibhag_admin'],
        // Phase 3
        'events.manage' => ['super_admin', 'national_admin', 'state_admin', 'district_admin', 'vibhag_admin'],
        'analytics.view' => ['super_admin', 'national_admin', 'state_admin', 'district_admin', 'vibhag_admin'],
        // Sign-in history, IP addresses and blocking: the whole country, so top roles only.
        'security.view' => ['super_admin', 'national_admin'],
        'security.manage' => ['super_admin', 'national_admin'],
        // Create roles and choose what each can do (Admins and roles → Roles & access).
        'roles.manage' => ['super_admin'],
    ],

    /*
    | What each permission means, for the Roles & access screen. These are the defaults: super admins
    | can change which roles have each permission, and add their own roles, in the admin panel.
    */
    'permission_info' => [
        'admin.access' => ['Admin panel', 'Open the admin panel', 'Sign in to the admin panel and see the dashboard.'],
        'analytics.view' => ['Admin panel', 'Analysis', 'Reports and charts for their area.'],
        'members.view' => ['Members', 'See members', 'Members list, profiles and approvals in their area.'],
        'members.review' => ['Members', 'Review applications', 'Approve, return or reject membership applications.'],
        'members.verify' => ['Members', 'Give the blue tick', 'Verify members.'],
        'accounts.manage' => ['Members', 'Manage accounts', 'Add members, edit details and photos, block and delete accounts.'],
        'feed.moderate' => ['Community', 'Moderate the community', 'Hide, restore and approve posts; post as admin.'],
        'chat.reports' => ['Community', 'Review reported chats', 'Read reported chat messages (with a few messages around them), dismiss reports and turn chat on or off.'],
        'events.manage' => ['Events', 'Manage events', 'Events, conference guide, conference team, duties, logistics and help desk.'],
        'meetings.schedule' => ['Organisation work', 'Schedule meetings', 'Create meetings and invite members.'],
        'circulars.issue' => ['Organisation work', 'Send circulars', 'Send circulars to members.'],
        'notifications.send' => ['Organisation work', 'Send notifications', 'Send a notification (phone push + in-app) to members in their area.'],
        'reports.view' => ['Organisation work', 'See activity reports', 'Read activity reports from units.'],
        'vibhag.post' => ['Organisation work', 'Vibhag updates', 'Post updates to Vibhag spaces.'],
        'org.manage' => ['Setup', 'Manage areas', 'Add and edit states, districts and units.'],
        'vibhags.manage' => ['Setup', 'Manage Vibhags', 'Add and edit the Vibhag list.'],
        'roles.assign' => ['Setup', 'Give roles to people', 'Make someone an admin in their area (only roles below their own).'],
        'responsibilities.manage' => ['Setup', 'Responsibilities', 'Record dayitva (responsibilities) of members.'],
        'security.view' => ['Security', 'Activity & security', 'Sign-in history, IP addresses, active users.'],
        'security.manage' => ['Security', 'Block IPs and sign people out', 'Block or unblock IP addresses, sign accounts out everywhere.'],
        'roles.manage' => ['Security', 'Edit roles and access', 'Create roles and change what each role can do.'],
        'settings.manage' => ['Security', 'Platform settings', 'Sign-in, Google, SMS, storage, website and analytics settings.'],
    ],

    // Look up the city of sign-in IP addresses (ip-api.com) when admins view them.
    'ip_lookup' => env('IP_LOOKUP', true),

    'unit_types' => ['national', 'state', 'vibhag', 'district', 'unit'],

    // Who can see a profile field. Members choose per field.
    'privacy_levels' => ['nobody', 'office_bearers', 'my_unit', 'members'],
    'privacy_defaults' => [
        'mobile' => 'nobody',
        'email' => 'office_bearers',
        'institution' => 'members',
        'date_of_birth' => 'nobody',
    ],

    // Conference guide sections, in the order delegates see them.
    'guide_kinds' => [
        'stay' => ['title' => 'Accommodation', 'hindi' => 'निवास', 'icon' => 'bed'],
        'arrival' => ['title' => 'Transport', 'hindi' => 'यातायात', 'icon' => 'bus'],
        'food' => ['title' => 'Food', 'hindi' => 'भोजन', 'icon' => 'food'],
        'office' => ['title' => 'Offices', 'hindi' => 'कार्यालय', 'icon' => 'office'],
        'session' => ['title' => 'Sessions', 'hindi' => 'बैठक', 'icon' => 'session'],
        // The main team running the conference: Program Head, Co-Program Head… one entry per person.
        'samiti' => ['title' => 'Sanchalan Samiti', 'hindi' => 'संचालन समिति', 'icon' => 'samiti'],
        'exhibit' => ['title' => 'Exhibition', 'hindi' => 'प्रदर्शनी', 'icon' => 'exhibit'],
        'facility' => ['title' => 'Campus', 'hindi' => 'परिसर', 'icon' => 'parking'],
        'tourist' => ['title' => 'Tourist places', 'hindi' => 'पर्यटन', 'icon' => 'tourist'],
        'emergency' => ['title' => 'Emergency', 'hindi' => 'आपातकाल', 'icon' => 'emergency'],
        'gallery' => ['title' => 'Gallery', 'hindi' => 'चित्र दीर्घा', 'icon' => 'gallery'],
        // ABVP's magazine: one article a day – headline, photos, the story; newest first.
        'magazine' => ['title' => 'Chhatra Shakti', 'hindi' => 'छात्रशक्ति', 'icon' => 'magazine'],
    ],

    // ABVP prants (organisational states) offered when adding accommodation. Edit to match the
    // national office's current list; any other name typed in the admin panel is accepted too.
    'prants' => [
        'Andaman & Nicobar', 'Andhra Pradesh', 'Arunachal Pradesh', 'Uttar Assam', 'Dakshin Assam', 'Dakshin Bihar', 'Uttar Bihar',
        'Chhattisgarh', 'Delhi', 'Goa', 'Gujarat', 'Haryana', 'Himachal Pradesh', 'Jammu Kashmir', 'Ladakh', 'Jharkhand',
        'Karnataka Uttar', 'Karnataka Dakshin', 'Kerala', 'Madhya Bharat', 'Mahakoshal', 'Malwa', 'Konkan (Mumbai)',
        'Paschim Maharashtra', 'Devgiri', 'Vidarbha', 'Manipur', 'Meghalaya', 'Mizoram', 'Nagaland', 'Odisha', 'Punjab',
        'Jaipur', 'Jodhpur', 'Chittor', 'Sikkim', 'Uttar Tamil Nadu', 'Dakshin Tamil Nadu', 'Telangana', 'Tripura',
        'Uttarakhand', 'Meerut', 'Braj', 'Kanpur', 'Awadh', 'Kashi', 'Gorakshprant', 'Uttar Banga', 'Dakshin Banga',
    ],
];
