<?php

namespace App\Http\Controllers\Api\V1;

use App\Http\Controllers\Controller;
use App\Http\Resources\MeResource;
use App\Models\User;
use App\Services\AdminTwoStep;
use App\Services\AppleIdToken;
use App\Services\GoogleIdToken;
use App\Services\OtpService;
use App\Services\Security;
use App\Services\SignInSettings;
use App\Support\ApiException;
use App\Support\Mobile;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Crypt;
use Illuminate\Support\Facades\Hash;
use Illuminate\Validation\ValidationException;

class AuthController extends Controller
{
    public function __construct(private OtpService $otp) {}

    /** Which sign-in methods are switched on, so the apps show only those. Public. */
    public function options()
    {
        return $this->ok([
            'otp' => SignInSettings::otpEnabled(),
            // New accounts confirm their mobile with an SMS code (also when signing up with Google or Apple).
            'verify_signup' => SignInSettings::signupNeedsCode(),
            'password' => true,
            'google' => SignInSettings::googleEnabled(),
            // Public OAuth client IDs, so the website and app need no rebuild when they change.
            'google_web_client_id' => SignInSettings::googleWebClientId(),
            'google_ios_client_id' => SignInSettings::googleIosClientId(),
            // Sign in with Apple: the iPhone app shows it only on iOS, and only when switched on.
            'apple' => SignInSettings::appleEnabled(),
            // How "Forgot password" can send a code (none: ask the district office or help desk).
            'password_reset' => ['sms' => SignInSettings::smsReady(), 'email' => SignInSettings::mailReady()],
            // "Forgot password?" is shown only when switched on and a code can be sent.
            'forgot' => SignInSettings::forgotEnabled() && (SignInSettings::smsReady() || SignInSettings::mailReady()),
            // A sign-in code can go to the account's email instead of the mobile.
            'email_code' => SignInSettings::otpEnabled() && SignInSettings::mailReady(),
            'verify_contacts' => SignInSettings::verifyContacts(),
            // Where mobile codes go: 'whatsapp' (Settings → Sign-in → WhatsApp) or 'sms'.
            'otp_channel' => SignInSettings::otpChannel(),
        ]);
    }

    /**
     * Forgot password, step 1: send a code by SMS to the account's mobile, or by email to its email
     * address. The answer is the same whether or not an account exists, so numbers cannot be probed.
     */
    public function forgotPassword(Request $request)
    {
        $data = $request->validate(['login' => ['required', 'string', 'max:190'], 'via' => ['nullable', 'in:sms,email']]);
        if (! SignInSettings::forgotEnabled()) {
            throw new ApiException('RESET_OFF', 'Resetting a password here is switched off. Ask your district office or the help desk to set a new password for you.', 403);
        }
        $sms = SignInSettings::smsReady();
        $mail = SignInSettings::mailReady();
        if (! $sms && ! $mail) {
            throw new ApiException('RESET_UNAVAILABLE', 'Password reset by code is not set up yet. Ask your district office or the help desk to set a new password for you.', 503);
        }
        $login = trim($data['login']);
        $mobile = Mobile::normalize($login);
        $user = $mobile ? User::where('mobile', $mobile)->first() : User::where('email', strtolower($login))->first();
        $via = $data['via'] ?? ($mobile && $sms ? 'sms' : 'email');
        if ($via === 'sms' && ! $sms) {
            $via = 'email';
        }
        if ($via === 'email' && ! $mail) {
            $via = 'sms';
        }

        if ($user && $user->status === 'active') {
            if ($via === 'sms') {
                $this->otp->send($user->mobile, force: true);
            } elseif ($user->email) {
                $this->otp->sendByEmail($user->mobile, $user->email, (string) ($user->name ?: 'Karyakarta'));
            }
            Security::recordLogin($request, $user, 'password_reset', true, 'code_sent_'.$via);
        }

        return $this->ok([
            'via' => $via,
            'message' => $via === 'sms'
                ? 'If this number has an account, a 6-digit code has been sent to it '.(SignInSettings::otpChannel() === 'whatsapp' ? 'on WhatsApp.' : 'by SMS.')
                : 'If this has an account with an email address, a 6-digit code has been emailed to it.',
            'expires_in' => config('abvp.otp.ttl_minutes') * 60,
        ]);
    }

    /** Forgot password, step 2: the code and a new password. Signs out every other device and signs in. */
    public function resetPassword(Request $request)
    {
        $data = $request->validate([
            'login' => ['required', 'string', 'max:190'],
            'code' => ['required', 'digits:'.config('abvp.otp.length')],
            'password' => ['required', 'string', 'min:8', 'max:200', 'confirmed'],
            'device_name' => ['nullable', 'string', 'max:60'],
        ]);
        $login = trim($data['login']);
        $mobile = Mobile::normalize($login);
        $user = $mobile ? User::where('mobile', $mobile)->first() : User::where('email', strtolower($login))->first();
        if (! $user) {
            throw new ApiException('OTP_INVALID', 'That code is not correct. Check the SMS or email and try again.');
        }
        try {
            $this->otp->verify($user->mobile, $data['code'], force: true);
        } catch (ApiException $e) {
            Security::recordLogin($request, $user, 'password_reset', false, strtolower($e->errorCode));
            throw $e;
        }
        if ($user->status !== 'active') {
            throw new ApiException('ACCOUNT_SUSPENDED', 'This account is suspended. Contact your district office.', 403);
        }
        $user->forceFill(['password' => $data['password'], 'password_set_at' => now()])->save();
        $user->tokens()->delete();

        // A code sent by SMS also proves the mobile number.
        return $this->issue($request, $user, false, ['password_reset' => true], verified: $mobile !== null, method: 'password_reset');
    }

    public function sendOtp(Request $request)
    {
        $request->validate([
            'mobile' => ['required', 'string', 'max:20'],
            // 'signup': the code that confirms the mobile of a new account.
            'purpose' => ['nullable', 'in:signin,signup'],
        ]);
        // Signing in with an email address: the code goes to that email (existing accounts only).
        if (str_contains((string) $request->input('mobile'), '@')) {
            return $this->sendEmailCode($request);
        }
        $mobile = $this->mobile($request);

        // A sign-up code works even with sign-in by code switched off, when the admin wants mobiles verified.
        $this->otp->send($mobile, force: $request->input('purpose') === 'signup' && SignInSettings::signupNeedsCode());

        return $this->ok([
            'mobile' => Mobile::mask($mobile),
            'expires_in' => config('abvp.otp.ttl_minutes') * 60,
            'resend_after' => 30,
        ]);
    }

    /** "Sign in with a code" typed with an email: the same answer whether or not an account uses it. */
    private function sendEmailCode(Request $request)
    {
        $email = strtolower(trim((string) $request->input('mobile')));
        if (! filter_var($email, FILTER_VALIDATE_EMAIL)) {
            throw new ApiException('INVALID_LOGIN', 'Enter your mobile number or a valid email address.');
        }
        if (! SignInSettings::otpEnabled()) {
            throw new ApiException('OTP_DISABLED', 'Sign-in with a code is switched off. Use your password.', 403);
        }
        if (! SignInSettings::mailReady()) {
            throw new ApiException('EMAIL_CODE_UNAVAILABLE', 'Codes cannot be sent by email yet. Sign in with your mobile number.', 503);
        }
        $user = User::where('email', $email)->first();
        if (! $user) {
            // The app and website open sign-up with this email filled in.
            throw new ApiException('ACCOUNT_NOT_FOUND', 'No account uses this email. Create one to continue.', 404);
        }
        if ($user->mobile && $user->status === 'active') {
            $this->otp->sendByEmail($user->mobile, $email, $user->profile?->full_name ?: ($user->name ?: 'friend'), 'sign in');
        }

        return $this->ok([
            'email' => self::maskEmail($email),
            'via' => 'email',
            'expires_in' => config('abvp.otp.ttl_minutes') * 60,
            'resend_after' => 30,
        ]);
    }

    public static function maskEmail(string $email): string
    {
        [$name, $domain] = explode('@', $email, 2);

        return mb_substr($name, 0, 2).str_repeat('•', max(1, mb_strlen($name) - 2)).'@'.$domain;
    }

    public function verifyOtp(Request $request)
    {
        $request->validate([
            'mobile' => ['required', 'string', 'max:20'],
            'code' => ['required', 'digits:'.config('abvp.otp.length')],
            'device_name' => ['nullable', 'string', 'max:60'],
            'google_link_token' => ['nullable', 'string', 'max:2000'],
            'link_token' => ['nullable', 'string', 'max:2000'],
        ]);
        $byEmail = null;
        if (str_contains((string) $request->input('mobile'), '@')) {
            // An emailed code belongs to the account's mobile; an unknown email fails like a wrong code.
            $byEmail = User::where('email', strtolower(trim((string) $request->input('mobile'))))->whereNotNull('mobile')->first()
                ?? throw new ApiException('OTP_INVALID', 'This code is not right. Check it and try again.');
            $request->merge(['mobile' => $byEmail->mobile]);
        }
        $mobile = $this->mobile($request);
        $google = $this->linkFrom($request);

        try {
            $this->otp->verify($mobile, $request->string('code'));
        } catch (ApiException $e) {
            Security::recordLogin($request, User::where('mobile', $mobile)->first(), 'sms_code', false, strtolower($e->errorCode), $mobile);
            throw $e;
        }

        $user = User::firstOrCreate(['mobile' => $mobile]);
        $isNew = $user->wasRecentlyCreated;
        if ($byEmail && ! $user->email_verified_at) {
            $user->forceFill(['email_verified_at' => now()])->save(); // the emailed code proves the email
        }

        if ($user->status !== 'active') {
            Security::recordLogin($request, $user, 'sign_in', false, 'suspended');
            throw new ApiException('ACCOUNT_SUSPENDED', 'This account is suspended. Contact your district office.', 403);
        }

        // Signed in with Google or Apple before and verified this mobile now: remember that account.
        if ($google) {
            $this->applyLink($user, $google, fillProfile: true);
        }

        return $this->issue($request, $user, $isNew, $this->linkedFlags($google), method: 'sms_code');
    }

    /**
     * Sign up from the website or app: basic details plus the SMS code. Works for anyone –
     * conference guests included. Becoming a member is a separate application.
     */
    public function register(Request $request)
    {
        $otpOn = SignInSettings::otpEnabled();
        // The mobile is confirmed with an SMS code: always with sign-in by code, or when the admin asks for it.
        $codeNeeded = SignInSettings::signupNeedsCode();
        $data = $request->validate([
            'mobile' => ['required', 'string', 'max:20'],
            // With codes switched off (Settings → Sign-in) the account is protected by a password instead.
            'code' => [$codeNeeded ? 'required' : 'nullable', 'digits:'.config('abvp.otp.length')],
            // Google sign-up needs no password: they sign in with Google every time.
            'password' => [$otpOn || $request->filled('google_link_token') || $request->filled('link_token') ? 'nullable' : 'required', 'string', 'min:8', 'max:200', 'confirmed'],
            'name' => ['required', 'string', 'min:2', 'max:100'],
            'email' => ['nullable', 'email', 'max:190'],
            'gender' => ['nullable', 'in:male,female,other'],
            'prant' => ['nullable', 'string', 'max:80'],
            // The area from the admin panel's Areas (state, or a district inside it).
            'org_unit_id' => ['nullable', 'integer', \Illuminate\Validation\Rule::exists('org_units', 'id')->where('is_active', true)],
            'institution' => ['nullable', 'string', 'max:150'],
            'occupation' => ['nullable', 'string', 'max:80'],
            'device_name' => ['nullable', 'string', 'max:60'],
            'google_link_token' => ['nullable', 'string', 'max:2000'],
            'link_token' => ['nullable', 'string', 'max:2000'],
        ]);
        $unit = ! empty($data['org_unit_id']) ? \App\Models\OrgUnit::find($data['org_unit_id']) : null;
        if ($unit && empty($data['prant'])) {
            $data['prant'] = ($unit->type === 'state' ? $unit : $unit->ancestorOfType('state'))?->name;
        }
        $mobile = $this->mobile($request);
        $google = $this->linkFrom($request);

        if ($codeNeeded) {
            $this->otp->verify($mobile, $request->string('code'), force: true);
        }
        if ($otpOn) {
            $user = User::firstOrCreate(['mobile' => $mobile]);
        } else {
            // Without a code nobody has proved they own this number, so never take over an existing
            // account – except to link Google to it with that account's own password.
            $existing = User::where('mobile', $mobile)->first();
            if ($existing) {
                // The code proves the number is theirs: Google or Apple can be linked to it.
                $linking = $google && ($codeNeeded || ($existing->password !== null && ! empty($data['password'])
                    && Hash::check($data['password'], $existing->password)));
                // Added by an admin (or put on a team, or invited) and never used: the person signing
                // up with this number takes it over, keeping their member ID, area and roles.
                $claiming = self::unclaimed($existing) && ($google || ! empty($data['password']));
                if (! $linking && ! $claiming) {
                    throw new ApiException(
                        $google ? 'ACCOUNT_EXISTS_LINK' : 'ACCOUNT_EXISTS',
                        $google
                            ? ($existing->password === null
                                ? 'This mobile number already has an account. Sign in with it once (mobile code or ask the help desk for a password), then use Google.'
                                : (empty($data['password']) ? 'This mobile number already has an account. Enter its password once to link Google.' : 'That password is not right.'))
                            : 'This mobile number already has an account. Sign in with your password.',
                        $google && ! empty($data['password']) && $existing->password !== null ? 422 : 409,
                    );
                }
                $user = $existing;
            } else {
                $user = User::create(['mobile' => $mobile]);
            }
        }
        $isNew = $user->wasRecentlyCreated;
        $claimed = ! $isNew && self::unclaimed($user);
        if (! empty($data['password']) && ($isNew || $claimed || ($otpOn && $user->password === null))) {
            $user->forceFill(['password' => $data['password'], 'password_set_at' => now()]);
        }
        if ($user->status !== 'active') {
            Security::recordLogin($request, $user, 'sign_in', false, 'suspended');
            throw new ApiException('ACCOUNT_SUSPENDED', 'This account is suspended. Contact your district office.', 403);
        }
        // Someone who already had an account keeps their details; only empty fields are filled.
        foreach (['name', 'email', 'gender', 'prant', 'institution', 'occupation'] as $field) {
            if (! empty($data[$field]) && ($isNew || empty($user->{$field}))) {
                $user->{$field} = $data[$field];
            }
        }
        if ($google) {
            $this->applyLink($user, $google);
        }

        if ($unit) {
            $user->save();
            $profile = \App\Models\MemberProfile::firstOrNew(['user_id' => $user->id]);
            if (! $profile->exists || ! $profile->org_unit_id) {
                $profile->user_id = $user->id;
                $profile->full_name = $profile->full_name ?: (string) $user->name;
                $profile->org_unit_id = $unit->id;
                $profile->gender ??= $data['gender'] ?? null;
                $profile->save();
                $user->setRelation('profile', $profile);
            }
        }

        return $this->issue($request, $user, $isNew, $this->linkedFlags($google) + ['linked_existing' => $claimed], verified: $codeNeeded, method: 'signup');
    }

    /**
     * Sign in with Google. A Google account linked to a member signs in straight away. The first
     * time, the member verifies their mobile once (identity in ABVP Connect is the mobile number);
     * we return a short-lived link token that verify-otp uses to link the two.
     */
    public function google(Request $request, GoogleIdToken $google)
    {
        $request->validate(['id_token' => ['required', 'string', 'max:4096'], 'device_name' => ['nullable', 'string', 'max:60']]);
        $g = $google->verify($request->string('id_token'));

        $user = User::where('google_id', $g['sub'])->first();
        if ($user) {
            if ($user->status !== 'active') {
                Security::recordLogin($request, $user, 'sign_in', false, 'suspended');
            throw new ApiException('ACCOUNT_SUSPENDED', 'This account is suspended. Contact your district office.', 403);
            }

            return $this->issue($request, $user, false, ['linked' => true], method: 'google');
        }

        return $this->ok([
            'linked' => false,
            'email' => $g['email'],
            'name' => $g['name'],
            'link_token' => Crypt::encryptString(json_encode(['provider' => 'google', 'sub' => $g['sub'], 'email' => $g['email'], 'name' => $g['name'] ?? null, 'exp' => now()->addMinutes(15)->timestamp])),
            'message' => 'Verify your mobile number once to link this Google account.',
        ]);
    }

    /**
     * Sign in with Apple (iPhone app, when switched on in Settings → Sign-in). Works like Google:
     * a linked Apple account signs in at once; the first time, the person verifies or signs up with
     * their mobile number once, using the link token. Apple gives the name only to the app, so the
     * app sends it along.
     */
    public function apple(Request $request, AppleIdToken $apple)
    {
        $request->validate([
            'identity_token' => ['required', 'string', 'max:4096'],
            'name' => ['nullable', 'string', 'max:100'],
            'device_name' => ['nullable', 'string', 'max:60'],
        ]);
        $a = $apple->verify($request->string('identity_token'));

        $user = User::where('apple_id', $a['sub'])->first();
        if ($user) {
            if ($user->status !== 'active') {
                Security::recordLogin($request, $user, 'sign_in', false, 'suspended');
                throw new ApiException('ACCOUNT_SUSPENDED', 'This account is suspended. Contact your district office.', 403);
            }

            return $this->issue($request, $user, false, ['linked' => true], method: 'apple');
        }
        $name = trim((string) $request->input('name')) ?: null;

        return $this->ok([
            'linked' => false,
            // A "Hide my email" relay address is not shown as the person's email.
            'email' => $a['private_email'] ? null : ($a['email'] ?: null),
            'name' => $name,
            'link_token' => Crypt::encryptString(json_encode(['provider' => 'apple', 'sub' => $a['sub'], 'email' => $a['email'], 'private_email' => $a['private_email'], 'name' => $name, 'exp' => now()->addMinutes(15)->timestamp])),
            'message' => 'Verify your mobile number once to link your Apple ID.',
        ]);
    }

    /** @return ?array{provider: string, sub: string, email: string, name: ?string, private_email: bool} */
    private function linkFrom(Request $request): ?array
    {
        $token = $request->input('link_token') ?: $request->input('google_link_token');

        return $token ? $this->readLinkToken((string) $token) : null;
    }

    /** Remember the Google or Apple account on this member. */
    private function applyLink(User $user, array $link, bool $fillProfile = false): void
    {
        $apple = $link['provider'] === 'apple';
        $col = $apple ? 'apple_id' : 'google_id';
        if (User::where($col, $link['sub'])->whereKeyNot($user->id)->exists()) {
            throw new ApiException($apple ? 'APPLE_ALREADY_LINKED' : 'GOOGLE_ALREADY_LINKED',
                ($apple ? 'This Apple ID' : 'This Google account').' is already linked to another mobile number.', 409);
        }
        $user->forceFill($apple ? ['apple_id' => $link['sub'], 'apple_email' => $link['email'] ?: null] : ['google_id' => $link['sub'], 'google_email' => $link['email']]);
        if (! $fillProfile) {
            return;
        }
        // A new account starts with the name and email given; the person checks them next.
        $email = ($link['private_email'] ?? false) ? null : ($link['email'] ?: null);
        if (empty($user->email) && $email && ! User::where('email', $email)->whereKeyNot($user->id)->exists()) {
            $user->email = $email;
        }
        if (empty($user->name) && $link['name']) {
            $user->name = $link['name'];
        }
    }

    private function linkedFlags(?array $link): array
    {
        return ['google_linked' => ($link['provider'] ?? null) === 'google', 'apple_linked' => ($link['provider'] ?? null) === 'apple'];
    }

    private function issue(Request $request, User $user, bool $isNew, array $extra = [], bool $verified = true, string $method = 'sms_code', bool $secondStepDone = false)
    {
        // Two-step sign-in for admins: a password/Google/Apple sign-in to the admin panel asks for a code first.
        // Elsewhere (the app, the website) the token simply cannot use admin routes.
        $needsCode = ! $secondStepDone && in_array($method, AdminTwoStep::NEEDS_CODE, true) && AdminTwoStep::appliesTo($user);
        if ($needsCode && $request->input('device_name') === 'admin-web' && ($channels = AdminTwoStep::channels($user)) !== []) {
            return $this->twoStepChallenge($request, $user, $method, $channels);
        }
        Security::recordLogin($request, $user, $isNew ? 'signup' : $method);
        $user->forceFill([
            'mobile_verified_at' => $user->mobile_verified_at ?? ($verified ? now() : null),
            'last_login_at' => now(),
        ])->save();
        // Extras that must never stop someone signing in: a problem here is logged, not shown.
        rescue(fn () => app(\App\Services\AccountIds::class)->ensure($user), null, true);
        rescue(fn () => \App\Models\EventTeamMember::linkUser($user), null, true); // conference roles entered by phone
        $token = $user->createToken($request->input('device_name', 'app'), $needsCode ? ['member'] : ['*'], now()->addDays(60));

        return $this->ok([
            'token' => $token->plainTextToken,
            'is_new_user' => $isNew,
            'user' => new MeResource($user->load('profile.orgUnit', 'vibhags', 'responsibilities', 'application.events', 'application.orgUnit')),
        ] + $extra);
    }

    /**
     * An account an admin made for someone (Accounts → Add, a guest invite, the conference team)
     * that nobody has signed in to yet: no password, no Google or Apple, never signed in, no admin role.
     */
    public static function unclaimed(User $user): bool
    {
        return $user->password === null && $user->google_id === null && $user->apple_id === null
            && $user->last_login_at === null && ! $user->tokens()->exists() && ! $user->roleAssignments()->exists();
    }

    /** @return array{provider: string, sub: string, email: string, name: ?string, private_email: bool} */
    private function readLinkToken(string $token): array
    {
        try {
            $data = json_decode(Crypt::decryptString($token), true, 512, JSON_THROW_ON_ERROR);
        } catch (\Throwable) {
            throw new ApiException('GOOGLE_LINK_INVALID', 'The Google link has expired. Sign in with Google again.', 422);
        }
        if (($data['exp'] ?? 0) < time()) {
            throw new ApiException('GOOGLE_LINK_INVALID', 'The Google link has expired. Sign in with Google again.', 422);
        }

        return ['provider' => ($data['provider'] ?? 'google') === 'apple' ? 'apple' : 'google', 'sub' => (string) $data['sub'],
            'email' => (string) ($data['email'] ?? ''), 'name' => $data['name'] ?? null, 'private_email' => (bool) ($data['private_email'] ?? false)];
    }

    /** Password (or Google/Apple) was right: send the code and hand back a short-lived challenge. */
    private function twoStepChallenge(Request $request, User $user, string $method, array $channels)
    {
        $via = $channels[0];
        $sentTo = AdminTwoStep::send($user, $via);
        Security::recordLogin($request, $user, $method, true, 'two_step_code_sent_'.$via);

        return $this->ok([
            'two_step' => true,
            'challenge' => Crypt::encryptString(json_encode(['uid' => $user->id, 'method' => $method, 'exp' => now()->addMinutes(10)->timestamp])),
            'via' => $via,
            'sent_to' => $sentTo,
            'channels' => $channels,
            'message' => 'Enter the 6-digit code we sent to '.$sentTo.'.',
        ]);
    }

    /** @return array{0: User, 1: string} */
    private function readChallenge(Request $request): array
    {
        $data = rescue(fn () => json_decode(Crypt::decryptString((string) $request->input('challenge')), true), null, false);
        if (! is_array($data) || ($data['exp'] ?? 0) < now()->timestamp) {
            throw new ApiException('TWO_STEP_EXPIRED', 'This sign-in has expired. Sign in again.', 422);
        }
        $user = User::find($data['uid'] ?? 0);
        if (! $user || $user->status !== 'active') {
            throw new ApiException('TWO_STEP_EXPIRED', 'This sign-in has expired. Sign in again.', 422);
        }

        return [$user, (string) ($data['method'] ?? 'password')];
    }

    /** Second step: the code from SMS or email. */
    public function twoStep(Request $request)
    {
        $request->validate([
            'challenge' => ['required', 'string', 'max:2000'],
            'code' => ['required', 'digits:'.config('abvp.otp.length')],
            'device_name' => ['nullable', 'string', 'max:60'],
        ]);
        [$user, $method] = $this->readChallenge($request);
        try {
            $this->otp->verify($user->mobile, (string) $request->input('code'), force: true);
        } catch (ApiException $e) {
            Security::recordLogin($request, $user, $method, false, 'two_step_'.strtolower($e->errorCode));
            throw $e;
        }

        return $this->issue($request, $user, false, verified: false, method: $method.'_two_step', secondStepDone: true);
    }

    /** Send the code again, or the other way (SMS ↔ email). */
    public function twoStepResend(Request $request)
    {
        $request->validate(['challenge' => ['required', 'string', 'max:2000'], 'via' => ['nullable', 'in:sms,email']]);
        [$user] = $this->readChallenge($request);
        $channels = AdminTwoStep::channels($user);
        $via = in_array($request->input('via'), $channels, true) ? $request->input('via') : ($channels[0] ?? null);
        if (! $via) {
            throw new ApiException('TWO_STEP_UNAVAILABLE', 'No way to send a code is set up. Ask a super admin.', 503);
        }
        $sentTo = AdminTwoStep::send($user, $via);

        return $this->ok(['via' => $via, 'sent_to' => $sentTo, 'channels' => $channels, 'message' => 'A new code was sent to '.$sentTo.'.']);
    }

    /** Mobile (or email) and password. Only accounts that have set a password; mainly admins in the admin panel. */
    public function passwordLogin(Request $request)
    {
        $request->validate([
            'login' => ['required', 'string', 'max:120'],
            'password' => ['required', 'string', 'max:200'],
            'device_name' => ['nullable', 'string', 'max:60'],
        ]);
        $login = trim((string) $request->input('login'));
        $mobile = Mobile::normalize($login);
        $user = $mobile
            ? User::where('mobile', $mobile)->first()
            : User::whereNotNull('password')->where('email', strtolower($login))->first();

        // No account with this mobile or email: the app and website open sign-up with it filled in.
        if (! $user && ($mobile || filter_var($login, FILTER_VALIDATE_EMAIL)) && ! ($mobile === null && User::where('email', strtolower($login))->exists())) {
            Security::recordLogin($request, null, 'password', false, 'unknown_account', $login);
            throw new ApiException('ACCOUNT_NOT_FOUND', 'No account uses this '.($mobile ? 'mobile number' : 'email').'. Create one to continue.', 404);
        }
        if (! $user || $user->password === null || ! Hash::check($request->string('password'), $user->password)) {
            Security::recordLogin($request, $user, 'password', false, $user ? 'wrong_password' : 'unknown_account', $login);
            throw new ApiException('WRONG_PASSWORD', 'Mobile number or password is wrong. You can also sign in with a code on your mobile.', 422);
        }
        if ($user->status !== 'active') {
            Security::recordLogin($request, $user, 'sign_in', false, 'suspended');
            throw new ApiException('ACCOUNT_SUSPENDED', 'This account is suspended. Contact your district office.', 403);
        }

        return $this->issue($request, $user, false, verified: false, method: 'password');
    }

    /** Set or change your password. Changing needs the current one; other signed-in devices are signed out. */
    public function setPassword(Request $request)
    {
        $user = $request->user();
        $request->validate([
            'current_password' => [$user->password ? 'required' : 'nullable', 'string', 'max:200'],
            'password' => ['required', 'string', 'min:8', 'max:200', 'confirmed'],
        ]);
        if ($user->password && ! Hash::check($request->string('current_password'), $user->password)) {
            throw ValidationException::withMessages(['current_password' => 'Your current password is wrong.']);
        }
        $user->forceFill(['password' => $request->string('password')->toString(), 'password_set_at' => now()])->save();
        $current = $user->currentAccessToken();
        $user->tokens()->when($current?->id, fn ($q, $id) => $q->whereKeyNot($id))->delete();

        return $this->ok(['has_password' => true]);
    }

    /**
     * Delete my own account (Google Play requires this in the app and on the web).
     * With a password set it must be typed; without one the person types DELETE.
     */
    public function deleteMe(Request $request)
    {
        $user = $request->user();
        $data = $request->validate([
            'password' => ['nullable', 'string', 'max:200'],
            'confirm' => ['nullable', 'string', 'max:20'],
        ]);
        if ($user->password) {
            if (empty($data['password']) || ! Hash::check($data['password'], $user->password)) {
                throw ValidationException::withMessages(['password' => 'The password is not right.']);
            }
        } elseif (strtoupper(trim($data['confirm'] ?? '')) !== 'DELETE') {
            throw ValidationException::withMessages(['confirm' => 'Type DELETE to confirm.']);
        }
        if ($user->roleAssignments()->exists()) {
            throw new ApiException('HAS_ADMIN_ROLE', 'You have an admin role. Ask a super admin to remove it first, then delete your account.', 403);
        }

        \App\Services\AccountEraser::erase($user);

        return $this->ok(['deleted' => true]);
    }

    /** My signed-in devices. */
    public function sessions(Request $request)
    {
        $current = $request->user()->currentAccessToken()?->id;

        return $this->ok($request->user()->tokens()->orderByDesc('last_used_at')->get()->map(fn ($t) => [
            'id' => $t->id, 'device' => $t->name, 'this_device' => $t->id === $current,
            'created_at' => $t->created_at?->toIso8601String(), 'last_used_at' => $t->last_used_at?->toIso8601String(),
        ]));
    }

    /** Sign out every other device (keeps this one). */
    public function signOutOthers(Request $request)
    {
        $current = $request->user()->currentAccessToken()?->id;
        $n = $request->user()->tokens()->where('id', '!=', $current)->delete();

        return $this->ok(['signed_out' => $n]);
    }

    public function me(Request $request)
    {
        return $this->ok(new MeResource($request->user()->load('profile.orgUnit', 'vibhags', 'responsibilities', 'application.events', 'application.orgUnit')));
    }

    public function logout(Request $request)
    {
        $request->user()->currentAccessToken()?->delete();

        return $this->ok(['signed_out' => true]);
    }

    private function mobile(Request $request): string
    {
        return Mobile::normalize($request->input('mobile'))
            ?? throw new ApiException('INVALID_MOBILE', 'Enter a valid 10-digit Indian mobile number.');
    }
}
