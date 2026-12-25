import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'analytics.dart';
import 'l10n.dart';
import 'screens/notifications_screen.dart';
import 'state/session.dart';

/// Lets push notifications open screens and show banners from anywhere.
final navigatorKey = GlobalKey<NavigatorState>();
final messengerKey = GlobalKey<ScaffoldMessengerState>();

/// Firebase push notifications: the phone's token is sent to the server after sign-in, so
/// announcements, team chat, help replies and the rest arrive with the app closed. Uses the same
/// Firebase project as app analytics (Admin → Settings), so no rebuild is needed to turn it on.
class PushNotifications {
  static String? _token;
  static bool _listening = false;

  /// Call after sign-in and on every start while signed in. Safe to call often.
  static Future<void> register(Session session) async {
    if (kIsWeb) return;
    try {
      if (!await Analytics.ensureFirebase(session.api)) return;
      final fm = FirebaseMessaging.instance;
      final perm = await fm.requestPermission();
      if (perm.authorizationStatus == AuthorizationStatus.denied) return;
      final ios = defaultTargetPlatform == TargetPlatform.iOS;
      if (ios) {
        // iPhone: show the banner from the top even while the app is open.
        await fm.setForegroundNotificationPresentationOptions(
          alert: true,
          badge: true,
          sound: true,
        );
        // Apple's address for this phone comes first; Firebase's token needs it.
        String? apns;
        for (var i = 0; i < 10 && apns == null; i++) {
          apns = await fm.getAPNSToken();
          if (apns == null) {
            await Future<void>.delayed(const Duration(seconds: 1));
          }
        }
        if (apns == null) {
          debugPrint('push: no APNs token (Push Notifications capability?)');
          return;
        }
      }
      final token = await fm.getToken();
      if (token == null) return;
      if (token != _token) {
        await session.api.post('/me/devices', {
          'token': token,
          'platform': defaultTargetPlatform == TargetPlatform.iOS
              ? 'ios'
              : 'android',
        });
        _token = token;
      }
      if (_listening) return;
      _listening = true;
      fm.onTokenRefresh.listen((t) async {
        try {
          await session.api.post('/me/devices', {'token': t});
          _token = t;
        } catch (_) {}
      });
      // In the app: a banner at the top, with "View".
      FirebaseMessaging.onMessage.listen((m) {
        final n = m.notification;
        // On iPhone the system banner already shows at the top.
        if (n == null || ios) return;
        messengerKey.currentState
          ?..hideCurrentMaterialBanner()
          ..showMaterialBanner(
            MaterialBanner(
              leading: const Icon(Icons.notifications_active_rounded),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    n.title ?? '',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  if ((n.body ?? '').isNotEmpty)
                    Text(n.body!, maxLines: 2, overflow: TextOverflow.ellipsis),
                  if (m.data['image'] is String)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: Image.network(
                          m.data['image'] as String,
                          height: 120,
                          width: double.infinity,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => const SizedBox.shrink(),
                        ),
                      ),
                    ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () =>
                      messengerKey.currentState?.hideCurrentMaterialBanner(),
                  child: Text(t('Close')),
                ),
                TextButton(
                  onPressed: () {
                    messengerKey.currentState?.hideCurrentMaterialBanner();
                    _open(session, m.data);
                  },
                  child: Text(t('View')),
                ),
              ],
            ),
          );
        Timer(
          const Duration(seconds: 6),
          () => messengerKey.currentState?.hideCurrentMaterialBanner(),
        );
      });
      // Tapped in the phone's notification shade: open the notifications list.
      // Tapped: open the post, profile or page it is about (or the notifications list).
      FirebaseMessaging.onMessageOpenedApp.listen(
        (m) => _open(session, m.data),
      );
      final first = await fm.getInitialMessage();
      if (first != null) _open(session, first.data);
    } catch (e) {
      debugPrint('push: $e');
    }
  }

  /// On sign-out: this phone stops getting the person's notifications.
  static Future<void> unregister(Session session) async {
    final token = _token;
    _token = null;
    if (token == null || Firebase.apps.isEmpty) return;
    try {
      await session.api.delete('/me/devices', {'token': token});
    } catch (_) {}
    try {
      await FirebaseMessaging.instance.deleteToken();
    } catch (_) {}
  }

  static void _open(Session session, Map<String, dynamic> data) {
    final nav = navigatorKey.currentState;
    if (nav == null) return;
    openNotification(nav, session, data, fallbackToList: true);
  }
}
