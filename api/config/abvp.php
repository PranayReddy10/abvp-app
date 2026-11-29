<?php

return [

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
    ],

    // Disk for member photos and documents. Use "spaces" in production.
    'media_disk' => env('MEDIA_DISK', 'local'),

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
        'members.review' => ['super_admin', 'national_admin', 'state_admin', 'district_admin', 'verification_officer'],
        'org.manage' => ['super_admin', 'national_admin', 'state_admin'],
        'vibhags.manage' => ['super_admin', 'national_admin'],
        'roles.assign' => ['super_admin', 'national_admin', 'state_admin', 'district_admin'],
        'responsibilities.manage' => ['super_admin', 'national_admin', 'state_admin', 'district_admin'],
        'settings.manage' => ['super_admin'],
        // Phase 2. A role tied to one Vibhag only works for that Vibhag.
        'meetings.schedule' => ['super_admin', 'national_admin', 'state_admin', 'district_admin', 'vibhag_admin'],
        'circulars.issue' => ['super_admin', 'national_admin', 'state_admin', 'district_admin', 'vibhag_admin'],
        'vibhag.post' => ['super_admin', 'national_admin', 'state_admin', 'district_admin', 'vibhag_admin'],
        'reports.view' => ['super_admin', 'national_admin', 'state_admin', 'district_admin', 'vibhag_admin'],
        // Phase 3
        'events.manage' => ['super_admin', 'national_admin', 'state_admin', 'district_admin', 'vibhag_admin'],
        'analytics.view' => ['super_admin', 'national_admin', 'state_admin', 'district_admin', 'vibhag_admin'],
        // Sign-in history, IP addresses and blocking: the whole country, so top roles only.
        'security.view' => ['super_admin', 'national_admin'],
        'security.manage' => ['super_admin', 'national_admin'],
    ],

    // Look up the city of sign-in IP addresses (ip-api.com) when admins view them.
    'ip_lookup' => env('IP_LOOKUP', true),

    'unit_types' => ['national', 'state', 'district', 'unit'],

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
        'exhibit' => ['title' => 'Exhibition', 'hindi' => 'प्रदर्शनी', 'icon' => 'exhibit'],
        'facility' => ['title' => 'Campus', 'hindi' => 'परिसर', 'icon' => 'parking'],
        'tourist' => ['title' => 'Tourist places', 'hindi' => 'पर्यटन', 'icon' => 'tourist'],
        'emergency' => ['title' => 'Emergency', 'hindi' => 'आपातकाल', 'icon' => 'emergency'],
        'gallery' => ['title' => 'Gallery', 'hindi' => 'चित्र दीर्घा', 'icon' => 'gallery'],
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
