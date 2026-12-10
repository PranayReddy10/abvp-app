import 'dart:async';
import 'dart:convert';

import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'api/api_client.dart';

/// Google Analytics for the app, through Firebase.
///
/// Switched off until the Firebase project's values are given when the app is built:
///   flutter build apk --dart-define=FIREBASE_API_KEY=... --dart-define=FIREBASE_PROJECT_ID=...
///     --dart-define=FIREBASE_SENDER_ID=... --dart-define=FIREBASE_ANDROID_APP_ID=...
///     (--dart-define=FIREBASE_IOS_APP_ID=... for iPhone)
/// Or – simpler – paste google-services.json in the admin panel (Settings → Website → App analytics):
/// the app reads the values from the server, no new build needed.
/// No google-services.json is needed in the code. Without values nothing is sent and nothing breaks.
/// Only screen names and kinds of action are sent – never names, mobiles or messages.
class Analytics {
  static const _apiKey = String.fromEnvironment('FIREBASE_API_KEY');
  static const _projectId = String.fromEnvironment('FIREBASE_PROJECT_ID');
  static const _senderId = String.fromEnvironment('FIREBASE_SENDER_ID');
  static const _androidAppId = String.fromEnvironment(
    'FIREBASE_ANDROID_APP_ID',
  );
  static const _iosAppId = String.fromEnvironment('FIREBASE_IOS_APP_ID');
  static const _webAppId = String.fromEnvironment('FIREBASE_WEB_APP_ID');
  static const _measurementId = String.fromEnvironment(
    'FIREBASE_MEASUREMENT_ID',
  );

  static FirebaseAnalytics? _fa;
  static bool get enabled => _fa != null;

  static String get _appId {
    if (kIsWeb) return _webAppId;
    return switch (defaultTargetPlatform) {
      TargetPlatform.iOS => _iosAppId,
      TargetPlatform.android => _androidAppId,
      _ => '',
    };
  }

  /// Switches analytics on: build values first; otherwise the values saved in the admin panel
  /// (Settings → Website → App analytics), cached so the next start does not wait for the network.
  static Future<void> init(ApiClient api) async {
    if (_apiKey.isNotEmpty &&
        _projectId.isNotEmpty &&
        _senderId.isNotEmpty &&
        _appId.isNotEmpty) {
      await _start(_apiKey, _appId, _senderId, _projectId, _measurementId);
      return;
    }
    if (kIsWeb) return; // the website has its own Google Analytics
    try {
      final cached = await api.readCache('firebase');
      if (cached != null) {
        await _fromJson(jsonDecode(cached) as Map<String, dynamic>);
      }
    } catch (_) {}
    // Refresh from the server in the background.
    unawaited(() async {
      try {
        final site = await api.get('/site') as Map<String, dynamic>;
        final fb = site['firebase'] as Map<String, dynamic>?;
        if (fb == null) return;
        await api.writeCache('firebase', jsonEncode(fb));
        if (_fa == null) await _fromJson(fb);
      } catch (_) {}
    }());
  }

  /// Make sure Firebase is started (for push notifications), using the same settings as analytics.
  static Future<bool> ensureFirebase(ApiClient api) async {
    if (Firebase.apps.isNotEmpty) return true;
    try {
      final site = await api.get('/site') as Map<String, dynamic>;
      final fb = site['firebase'] as Map<String, dynamic>?;
      if (fb == null) return false;
      await api.writeCache('firebase', jsonEncode(fb));
      await _fromJson(fb);
    } catch (_) {}
    return Firebase.apps.isNotEmpty;
  }

  static Future<void> _fromJson(Map<String, dynamic> fb) async {
    final appId =
        (defaultTargetPlatform == TargetPlatform.iOS
                ? fb['ios_app_id']
                : fb['android_app_id'])
            as String? ??
        '';
    // The iPhone app has its own key (GoogleService-Info.plist); Android uses api_key.
    final iosKey = fb['ios_api_key'] as String? ?? '';
    final key = defaultTargetPlatform == TargetPlatform.iOS && iosKey.isNotEmpty
        ? iosKey
        : fb['api_key'] as String? ?? '';
    final sender = fb['sender_id'] as String? ?? '';
    final project = fb['project_id'] as String? ?? '';
    if (appId.isEmpty || key.isEmpty || sender.isEmpty || project.isEmpty) {
      // No app ID for this phone in the admin panel: use the Firebase file built
      // into the app (GoogleService-Info.plist / google-services.json), if any.
      try {
        if (Firebase.apps.isEmpty) await Firebase.initializeApp();
        _fa = FirebaseAnalytics.instance;
      } catch (e) {
        debugPrint('Firebase not set up for this phone: $e');
      }
      return;
    }
    await _start(
      key,
      appId,
      sender,
      project,
      fb['measurement_id'] as String? ?? '',
    );
  }

  static Future<void> _start(
    String apiKey,
    String appId,
    String senderId,
    String projectId,
    String measurementId,
  ) async {
    if (_fa != null) return;
    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp(
          options: FirebaseOptions(
            apiKey: apiKey,
            appId: appId,
            messagingSenderId: senderId,
            projectId: projectId,
            measurementId: measurementId.isEmpty ? null : measurementId,
          ),
        );
      }
      _fa = FirebaseAnalytics.instance;
      await _fa!.setAnalyticsCollectionEnabled(true);
      await _fa!.logAppOpen();
    } catch (e) {
      debugPrint('Analytics off: $e');
      _fa = null;
    }
  }

  /// A screen was opened (Home, Community, Guide, Delegate form, Volunteer, Help, Search…).
  static void screen(String name) {
    _fa?.logScreenView(screenName: name, screenClass: name).catchError((_) {});
  }

  static void login(String method) =>
      _fa?.logLogin(loginMethod: method).catchError((_) {});
  static void signUp(String method) =>
      _fa?.logSignUp(signUpMethod: method).catchError((_) {});

  /// Other actions: delegate_register, post_create, help_request, search (never the words typed).
  static void event(String name, [Map<String, Object>? params]) {
    _fa?.logEvent(name: name, parameters: params).catchError((_) {});
  }
}

/// Logs a screen view once when a screen is first shown.
mixin TrackScreen<T extends StatefulWidget> on State<T> {
  String get screenName;

  @override
  void initState() {
    super.initState();
    Analytics.screen(screenName);
  }
}
