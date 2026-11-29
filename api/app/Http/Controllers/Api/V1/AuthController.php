<?php

namespace App\Http\Controllers\Api\V1;

use App\Http\Controllers\Controller;
use App\Http\Resources\MeResource;
use App\Models\User;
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
            'password' => true,
            'google' => SignInSettings::googleEnabled(),
            // Public OAuth client IDs, so the website and app need no rebuild when they change.
            'google_web_client_id' => SignInSettings::googleWebClientId(),
            'google_ios_client_id' => SignInSettings::googleIosClientId(),
        ]);
    }

    public function sendOtp(Request $request)
    {
        $request->validate(['mobile' => ['required', 'string', 'max:20']]);
        $mobile = $this->mobile($request);

        $this->otp->send($mobile);

        return $this->ok([
            'mobile' => Mobile::mask($mobile),
            'expires_in' => config('abvp.otp.ttl_minutes') * 60,
            'resend_after' => 30,
        ]);
    }

    public function verifyOtp(Request $request)
    {
        $request->validate([
            'mobile' => ['required', 'string', 'max:20'],
            'code' => ['required', 'digits:'.config('abvp.otp.length')],
            'device_name' => ['nullable', 'string', 'max:60'],
            'google_link_token' => ['nullable', 'string', 'max:2000'],
        ]);
        $mobile = $this->mobile($request);
        $google = $request->filled('google_link_token') ? $this->readLinkToken($request->string('google_link_token')) : null;

        try {
            $this->otp->verify($mobile, $request->string('code'));
        } catch (ApiException $e) {
            Security::recordLogin($request, User::where('mobile', $mobile)->first(), 'sms_code', false, strtolower($e->errorCode), $mobile);
            throw $e;
        }

        $user = User::firstOrCreate(['mobile' => $mobile]);
        $isNew = $user->wasRecentlyCreated;

        if ($user->status !== 'active') {
            Security::recordLogin($request, $user, 'sign_in', false, 'suspended');
            throw new ApiException('ACCOUNT_SUSPENDED', 'This account is suspended. Contact your district office.', 403);
        }

        // Signed in with Google before and verified this mobile now: remember the Google account.
        if ($google) {
            if (User::where('google_id', $google['sub'])->whereKeyNot($user->id)->exists()) {
                throw new ApiException('GOOGLE_ALREADY_LINKED', 'This Google account is already linked to another mobile number.', 409);
            }
            $user->forceFill(['google_id' => $google['sub'], 'google_email' => $google['email']]);
            // A new account starts with the name and email Google gave; the person checks them next.
            if (empty($user->email) && $google['email'] && ! User::where('email', $google['email'])->whereKeyNot($user->id)->exists()) {
                $user->email = $google['email'];
            }
            if (empty($user->name) && $google['name']) {
                $user->name = $google['name'];
            }
        }

        return $this->issue($request, $user, $isNew, ['google_linked' => (bool) $google], method: 'sms_code');
    }

    /**
     * Sign up from the website or app: basic details plus the SMS code. Works for anyone –
     * conference guests included. Becoming a member is a separate application.
     */
    public function register(Request $request)
    {
        $otpOn = SignInSettings::otpEnabled();
        $data = $request->validate([
            'mobile' => ['required', 'string', 'max:20'],
            // With codes switched off (Settings → Sign-in) the account is protected by a password instead.
            'code' => [$otpOn ? 'required' : 'nullable', 'digits:'.config('abvp.otp.length')],
            // Google sign-up needs no password: they sign in with Google every time.
            'password' => [$otpOn || $request->filled('google_link_token') ? 'nullable' : 'required', 'string', 'min:8', 'max:200', 'confirmed'],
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
        ]);
        $unit = ! empty($data['org_unit_id']) ? \App\Models\OrgUnit::find($data['org_unit_id']) : null;
        if ($unit && empty($data['prant'])) {
            $data['prant'] = ($unit->type === 'state' ? $unit : $unit->ancestorOfType('state'))?->name;
        }
        $mobile = $this->mobile($request);
        $google = $request->filled('google_link_token') ? $this->readLinkToken($request->string('google_link_token')) : null;

        if ($otpOn) {
            $this->otp->verify($mobile, $request->string('code'));
            $user = User::firstOrCreate(['mobile' => $mobile]);
        } else {
            // Without a code nobody has proved they own this number, so never take over an existing
            // account – except to link Google to it with that account's own password.
            $existing = User::where('mobile', $mobile)->first();
            if ($existing) {
                $linking = $google && $existing->password !== null && ! empty($data['password'])
                    && Hash::check($data['password'], $existing->password);
                if (! $linking) {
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
        if (! empty($data['password']) && ($isNew || ($otpOn && $user->password === null))) {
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
            if (User::where('google_id', $google['sub'])->whereKeyNot($user->id)->exists()) {
                throw new ApiException('GOOGLE_ALREADY_LINKED', 'This Google account is already linked to another mobile number.', 409);
            }
            $user->forceFill(['google_id' => $google['sub'], 'google_email' => $google['email']]);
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

        $response = $this->issue($request, $user, $isNew, ['google_linked' => (bool) $google], verified: $otpOn, method: 'signup');
        if ($isNew) {
        }

        return $response;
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
            'link_token' => Crypt::encryptString(json_encode(['sub' => $g['sub'], 'email' => $g['email'], 'name' => $g['name'] ?? null, 'exp' => now()->addMinutes(15)->timestamp])),
            'message' => 'Verify your mobile number once to link this Google account.',
        ]);
    }

    private function issue(Request $request, User $user, bool $isNew, array $extra = [], bool $verified = true, string $method = 'sms_code')
    {
        Security::recordLogin($request, $user, $isNew ? 'signup' : $method);
        $user->forceFill([
            'mobile_verified_at' => $user->mobile_verified_at ?? ($verified ? now() : null),
            'last_login_at' => now(),
        ])->save();
        // Extras that must never stop someone signing in: a problem here is logged, not shown.
        rescue(fn () => app(\App\Services\AccountIds::class)->ensure($user), null, true);
        rescue(fn () => \App\Models\EventTeamMember::linkUser($user), null, true); // conference roles entered by phone
        $token = $user->createToken($request->input('device_name', 'app'), ['*'], now()->addDays(60));

        return $this->ok([
            'token' => $token->plainTextToken,
            'is_new_user' => $isNew,
            'user' => new MeResource($user->load('profile.orgUnit', 'vibhags', 'responsibilities', 'application.events', 'application.orgUnit')),
        ] + $extra);
    }

    /** @return array{sub: string, email: string, name: ?string} */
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

        return ['sub' => (string) $data['sub'], 'email' => (string) ($data['email'] ?? ''), 'name' => $data['name'] ?? null];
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
