import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../l10n.dart';

import 'package:google_sign_in/google_sign_in.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

import '../api/api_client.dart';
import '../config.dart';
import '../models.dart';
import '../analytics.dart';
import 'location_sharer.dart';
import '../push.dart';
import '../brand.dart';
import '../rate_app.dart';

enum SessionStage {
  loading,
  signedOut,
  completing,
  applying,
  waiting,
  member,
  guest,
  account,
}

/// Who is signed in and where they are in the membership journey.
class Session extends ChangeNotifier {
  Session(this.api) : location = LocationSharer(api);

  /// The conference guide opens by itself once per app launch.
  bool guideLandingShown = false;

  final ApiClient api;
  final LocationSharer location;
  Me? me;
  bool _loading = true;
  bool editingApplication = false;

  SessionStage get stage {
    if (_loading) return SessionStage.loading;
    final m = me;
    if (m == null) return SessionStage.signedOut;
    // Name, gender or area missing (for example after Google sign-up): ask once, first.
    if (m.missing.isNotEmpty) return SessionStage.completing;
    if (m.isMember) return SessionStage.member;
    if (editingApplication) return SessionStage.applying;
    // Everyone else uses the app straight away: community, events, the guide and passes.
    // Membership is applied for from the Me tab when they are ready.
    return SessionStage.account;
  }

  /// Sign-in methods switched on by the super admin (Settings → Sign-in).
  bool otpEnabled = true;
  bool googleEnabled = false;

  /// Sign in with Apple: switched on in the admin panel, shown on iPhone only.
  bool appleEnabled = false;

  /// New accounts confirm their mobile with an SMS code (admin: Settings → Sign-in).
  bool verifySignup = false;

  /// Forgot password works when the server can send a code (SMS or email).
  bool passwordResetEnabled = false;

  /// A sign-in code can be sent to the account's email instead (typed in the same field).
  bool emailCode = false;

  /// Codes for a mobile number arrive on WhatsApp (admin: Settings → Sign-in → WhatsApp) instead of SMS.
  bool whatsappCode = false;
  String? googleWebClientId;
  String? googleIosClientId;

  /// Whether the sign-in options have come from the server (or its last copy).
  bool optionsLoaded = false;

  void _applyOptions(Map<String, dynamic> o) {
    otpEnabled = o['otp'] != false;
    googleWebClientId = o['google_web_client_id'] as String?;
    googleIosClientId = o['google_ios_client_id'] as String?;
    // On iPhone Google needs its own client ID (and the matching URL scheme in
    // ios/Flutter/Google.xcconfig); without it the button would only show an error.
    googleEnabled =
        o['google'] == true &&
        (kIsWeb ||
            defaultTargetPlatform != TargetPlatform.iOS ||
            (googleIosClientId ?? '').isNotEmpty);
    appleEnabled = o['apple'] == true;
    verifySignup = o['verify_signup'] == true;
    final reset = o['password_reset'];
    passwordResetEnabled =
        o['forgot'] != false &&
        reset is Map &&
        (reset['sms'] == true || reset['email'] == true);
    emailCode = o['email_code'] == true;
    whatsappCode = o['otp_channel'] == 'whatsapp';
    optionsLoaded = true;
    notifyListeners();
  }

  /// Sign-in options from the admin panel. A fresh iPhone install often has no
  /// network for its very first request, so this tries a few times and falls
  /// back to the copy saved last time.
  Future<void> loadOptions({int tries = 3}) async {
    for (var i = 0; i < tries; i++) {
      try {
        final o = await api.get('/auth/options') as Map<String, dynamic>;
        _applyOptions(o);
        try {
          await api.writeCache('auth.options', jsonEncode(o));
        } catch (_) {}
        return;
      } catch (_) {
        if (i == 0 && !optionsLoaded) {
          try {
            final saved = await api.readCache('auth.options');
            if (saved != null) {
              _applyOptions(jsonDecode(saved) as Map<String, dynamic>);
            }
          } catch (_) {}
        }
        if (i < tries - 1) {
          await Future<void>.delayed(Duration(seconds: 2 * (i + 1)));
        }
      }
    }
    // Still offline: keep the saved copy, or codes on. The sign-in screen asks again.
  }

  Future<void> _signedIn(Map<String, dynamic> data) async {
    await api.saveToken(data['token'] as String);
    me = Me(data['user'] as Map<String, dynamic>);
    notifyListeners();
  }

  /// Mobile number (or email) and password.
  Future<void> passwordLogin(String login, String password) async {
    await _signedIn(
      await api.post('/auth/password', {
        'login': login,
        'password': password,
        'device_name': ApiClient.platform,
      }) as Map<String, dynamic>,
    );
    Analytics.login('password');
  }

  /// New account with a password, used when sign-in codes are switched off.
  Future<void> registerWithPassword({
    required String name,
    required String mobile,
    String? password,
    String? googleLinkToken,
    String linkVia = 'google',
    String? email,
    String? gender,
    int? orgUnitId,
    String? code,
  }) async {
    await _signedIn(
      await api.post('/auth/register', {
        'code': ?code,
        'name': name,
        'mobile': mobile,
        'password': ?password,
        'password_confirmation': ?password,
        'email': ?email,
        'gender': ?gender,
        'org_unit_id': ?orgUnitId,
        'device_name': ApiClient.platform,
        'google_link_token': ?googleLinkToken,
      }) as Map<String, dynamic>,
    );
    Analytics.signUp(googleLinkToken == null ? 'mobile' : linkVia);
  }

  /// Set a password, or change it (then [current] is required). Signs out other devices.
  Future<void> setPassword(String password, {String? current}) async {
    await api.put('/me/password', {
      'current_password': ?current,
      'password': password,
      'password_confirmation': password,
    });
    await refresh();
  }

  /// On the Maintenance page, "Admin sign-in" shows the sign-in screen.
  bool adminSignIn = false;

  void showAdminSignIn() {
    adminSignIn = true;
    notifyListeners();
  }

  /// Live / maintenance / coming soon (Admin → Settings → Site status).
  Map<String, dynamic>? siteStatus;

  /// Play Store / App Store links from Admin → Settings → App links (for "Rate the app").
  Map<String, dynamic>? appLinks;

  /// The admin's pinned message for the top of the home screen (Admin → Settings → Banner & status).
  Map<String, dynamic>? announcement;

  /// YouTube live stream set in Admin → Settings → Website (null when off).
  Map<String, dynamic>? live;

  /// Occasion banner (festival / conference theme) from Admin → Settings → Occasion theme.
  Map<String, dynamic>? theme;

  /// Admin → Settings → Website → Features: whether "My ABVP journey" is shown.
  bool journeyOn = true;

  /// Picture for the top of each Guide section (section kind → URL), from /site.
  Map<String, String> guideImages = const {};

  /// True when people should see the Maintenance / Coming soon screen instead of the app.
  bool get closed {
    final s = siteStatus;
    if (s == null || s['mode'] == 'live' || s['app'] == false) return false;
    return !(me?.isAdmin ?? false);
  }

  Future<void> loadSiteStatus() async {
    try {
      final site = await api.get('/site') as Map<String, dynamic>;
      siteStatus = (site['status'] as Map?)?.cast<String, dynamic>();
      appLinks = (site['apps'] as Map?)?.cast<String, dynamic>();
      final a = (site['announcement'] as Map?)?.cast<String, dynamic>();
      announcement = a != null && a['app'] != false ? a : null;
      Brand.apply((site['brand'] as Map?)?.cast<String, dynamic>());
      live = (site['live'] as Map?)?.cast<String, dynamic>();
      journeyOn = (site['features'] as Map?)?['journey'] != false;
      guideImages = {
        for (final e in ((site['guide_images'] as Map?) ?? {}).entries)
          if ('${e.value}'.startsWith('https://')) '${e.key}': '${e.value}',
      };
      final th = (site['theme'] as Map?)?.cast<String, dynamic>();
      theme =
          th != null &&
              th['live'] == true &&
              th['app'] != false &&
              '${th['image_url'] ?? ''}'.startsWith('https://')
          ? th
          : null;
      notifyListeners();
    } catch (_) {
      // Offline: keep the app open.
    }
  }

  Future<void> start() async {
    await Future.wait([loadOptions(), loadSiteStatus()]);
    if (await api.restoreToken()) {
      try {
        await refresh();
      } on ApiException catch (e) {
        if (e.status == 401) await api.clearToken();
      }
    }
    _loading = false;
    notifyListeners();
    // Push notifications follow the signed-in person (registered again after each sign-in).
    addListener(() {
      if (me != null && !_pushDone) {
        _pushDone = true;
        PushNotifications.register(this);
      }
      if (me == null) _pushDone = false;
    });
    if (me != null) {
      _pushDone = true;
      PushNotifications.register(this);
      // Now and then, ask happy regular users to rate the app.
      RateApp.maybeAsk(this);
    }
  }

  bool _pushDone = false;

  /// [signup]: the code that confirms a new account's mobile.
  Future<String> sendOtp(String mobile, {bool signup = false}) async {
    final data = await api.post('/auth/send-otp', {
      'mobile': mobile.trim(),
      if (signup) 'purpose': 'signup',
    });
    return (data['email'] ?? data['mobile']) as String;
  }

  Future<void> verifyOtp(
    String mobile,
    String code, {
    String? googleLinkToken,
  }) async {
    final data = await api.post('/auth/verify-otp', {
      'mobile': mobile.trim(),
      'code': code,
      'device_name': ApiClient.platform,
      'google_link_token': ?googleLinkToken,
    });
    await api.saveToken(data['token'] as String);
    me = Me(data['user'] as Map<String, dynamic>);
    notifyListeners();
    Analytics.login('sms_code');
  }

  bool _googleReady = false;

  /// The last Google refusal, shown on the sign-in screen with this app's SHA-1 for setup.
  String? lastGoogleError;

  /// The client ID the app sent to Google as the server client (from Admin → Settings).
  String? get googleClientIdInUse => googleServerClientId.isNotEmpty
      ? googleServerClientId
      : googleWebClientId;

  /// Google sign-in. Returns null when signed in; otherwise the link token and email to
  /// carry into the one-time mobile verification that links this Google account.
  Future<({String linkToken, String email, String? name})?>
  signInWithGoogle() async {
    final g = GoogleSignIn.instance;
    // The Web client ID comes from the server; make sure it is here before asking Google.
    if ((googleWebClientId ?? '').isEmpty && googleServerClientId.isEmpty) {
      await loadOptions();
    }
    if (!_googleReady) {
      // Client IDs come from the admin panel (Settings → Google sign-in); a build value wins.
      final server = googleServerClientId.isNotEmpty
          ? googleServerClientId
          : googleWebClientId;
      await g.initialize(
        clientId: defaultTargetPlatform == TargetPlatform.iOS
            ? googleIosClientId
            : null,
        serverClientId: server == null || server.isEmpty ? null : server,
      );
      _googleReady = true;
    }
    if (!g.supportsAuthenticate()) {
      throw ApiException(
        'GOOGLE_UNSUPPORTED',
        t(
          'Google sign-in works in the Android and iPhone app. Use your mobile number here.',
        ),
      );
    }
    final GoogleSignInAccount account;
    try {
      account = await g.authenticate();
    } on GoogleSignInException catch (e) {
      // Keep a trace of the real reason (e.g. "[16] Account reauth failed" = SHA-1 not added).
      Analytics.event('google_sign_in_failed', {
        'code': e.code.name,
        'reason': (e.description ?? '').substring(
          0,
          (e.description ?? '').length.clamp(0, 90),
        ),
      });
      debugPrint('Google sign-in failed: ${e.code} ${e.description}');
      lastGoogleError = '${e.code.name}: ${e.description ?? ''}';
      rethrow;
    }
    final idToken = account.authentication.idToken;
    if (idToken == null) {
      throw ApiException(
        'GOOGLE_NO_TOKEN',
        t(
          'Google did not return a sign-in token. Try again or use your mobile number.',
        ),
      );
    }
    final data = await api.post('/auth/google', {
      'id_token': idToken,
      'device_name': ApiClient.platform,
    });
    if (data['linked'] == true) {
      Analytics.login('google');
      await api.saveToken(data['token'] as String);
      me = Me(data['user'] as Map<String, dynamic>);
      notifyListeners();
      return null;
    }
    return (
      linkToken: data['link_token'] as String,
      email: (data['email'] as String?) ?? account.email,
      name: (data['name'] as String?) ?? account.displayName,
    );
  }

  /// Sign in with Apple (iPhone). Returns null when signed in; otherwise the link token
  /// (and email, when Apple shares a real one) for the one-time mobile verification.
  /// Throws [SignInWithAppleAuthorizationException] with code canceled when closed.
  Future<({String linkToken, String email, String? name})?>
  signInWithApple() async {
    final c = await SignInWithApple.getAppleIDCredential(
      scopes: [
        AppleIDAuthorizationScopes.email,
        AppleIDAuthorizationScopes.fullName,
      ],
    );
    final token = c.identityToken;
    if (token == null) {
      throw ApiException(
        'APPLE_NO_TOKEN',
        t(
          'Apple did not return a sign-in token. Try again or use your mobile number.',
        ),
      );
    }
    // Apple gives the name only the first time; the server keeps it in the link.
    final name = [
      c.givenName,
      c.familyName,
    ].where((x) => (x ?? '').trim().isNotEmpty).join(' ');
    final data = await api.post('/auth/apple', {
      'identity_token': token,
      'name': ?(name.isEmpty ? null : name),
      'device_name': ApiClient.platform,
    });
    if (data['linked'] == true) {
      Analytics.login('apple');
      await api.saveToken(data['token'] as String);
      me = Me(data['user'] as Map<String, dynamic>);
      notifyListeners();
      return null;
    }
    return (
      linkToken: data['link_token'] as String,
      email: (data['email'] as String?) ?? '',
      name: (data['name'] as String?) ?? (name.isEmpty ? null : name),
    );
  }

  /// Forgot password: sends a 6-digit code by SMS (or email). Returns the server's message.
  Future<String> forgotPassword(String login) async {
    final data = await api.post('/auth/forgot-password', {'login': login});
    return (data['message'] as String?) ?? '';
  }

  /// Sets a new password with the code, then signs in (other devices are signed out).
  Future<void> resetPassword(String login, String code, String password) async {
    await _signedIn(
      await api.post('/auth/reset-password', {
        'login': login,
        'code': code,
        'password': password,
        'password_confirmation': password,
        'device_name': ApiClient.platform,
      }) as Map<String, dynamic>,
    );
    Analytics.login('password_reset');
  }

  Future<void> refresh() async {
    me = Me(await api.get('/auth/me') as Map<String, dynamic>);
    notifyListeners();
  }

  void editApplication(bool editing) {
    editingApplication = editing;
    notifyListeners();
  }

  /// Delete my account for good (password, or the word DELETE when there is none), then sign out here.
  Future<void> deleteAccount({String? password, String? confirm}) async {
    await api.delete('/me', {'password': ?password, 'confirm': ?confirm});
    await location.stop();
    await api.clearToken();
    me = null;
    editingApplication = false;
    notifyListeners();
  }

  Future<void> signOut() async {
    await PushNotifications.unregister(this);
    try {
      await api.post('/auth/logout');
    } catch (_) {
      // Token may already be invalid; sign out locally anyway.
    }
    await location.stop();
    await api.clearToken();
    me = null;
    editingApplication = false;
    // Settings and other screens are pushed on top of the home screen: close them all, so the
    // sign-in screen shows instead of the page the person tapped Sign out on.
    navigatorKey.currentState?.popUntil((r) => r.isFirst);
    notifyListeners();
  }
}
