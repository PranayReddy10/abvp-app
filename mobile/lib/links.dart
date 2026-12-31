import 'dart:async';

import 'dart:io' show Platform;

import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import 'push.dart' show navigatorKey;
import 'screens/edit_profile_screen.dart';
import 'screens/guide/guide_hub.dart';
import 'screens/events_screen.dart';
import 'screens/feed_screen.dart';
import 'screens/journey_screen.dart';
import 'screens/notifications_screen.dart';
import 'screens/promote/new_promotion_screen.dart';
import 'screens/promote/promotions_screen.dart';
import 'screens/qr_screen.dart';
import 'screens/reels_screen.dart';
import 'state/session.dart';

/// abvpconnect.org links that open inside the app, like WhatsApp: a member's profile
/// (/@username, /people/ABVP-…), a post (/community/post/12) or an event (/events/3).
/// Tapped in WhatsApp or a browser, or scanned from a member's QR code.
class AbvpLinks {
  static final _hosts = {'abvpconnect.org', 'www.abvpconnect.org'};
  static StreamSubscription<Uri>? _sub;
  static Uri? _waiting;

  /// The screen for an abvpconnect.org link, or null when the app has no screen for it.
  static Widget? screenFor(Session session, Uri uri) {
    if (!(uri.scheme == 'https' || uri.scheme == 'http') ||
        !_hosts.contains(uri.host.toLowerCase())) {
      return null;
    }
    final parts = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    if (parts.length == 1 &&
        RegExp(r'^@[A-Za-z0-9._]{3,30}$').hasMatch(parts[0])) {
      return MemberProfileScreen(session: session, memberId: parts[0]);
    }
    if (parts.length == 2 && parts[0] == 'people') {
      return MemberProfileScreen(session: session, memberId: parts[1]);
    }
    if (parts.length == 3 && parts[0] == 'community' && parts[1] == 'post') {
      final id = int.tryParse(parts[2]);
      if (id != null) return PostScreen(session: session, id: id);
    }
    if (parts.length == 2 && parts[0] == 'events') {
      final id = int.tryParse(parts[1]);
      if (id != null) return EventScreen(session: session, id: id);
    }
    // The conference guide, or one section of it (a notification can open these).
    if (parts.length >= 2 && parts[0] == 'guide') {
      final id = int.tryParse(parts[1]);
      if (id != null && parts.length == 2) {
        return GuideHub(session: session, eventId: id);
      }
      if (id != null &&
          parts.length == 3 &&
          RegExp(r'^[a-z_]+$').hasMatch(parts[2])) {
        return GuideSectionLink(session: session, eventId: id, kind: parts[2]);
      }
    }
    // Pages an ad's button can open (admin → Ads → "A page in ABVP Connect").
    final path = parts.join('/');
    if (path == 'promote') {
      // Buying happens only in the Android app (Apple rules on paying outside the app).
      if (kIsWeb || !Platform.isAndroid) return null;
      final kind = uri.queryParameters['kind'];
      return kind == null
          ? PromotionsScreen(session: session)
          : NewPromotionScreen(session: session, kind: kind);
    }
    final signedIn = session.stage == SessionStage.member;
    switch (path) {
      case 'community':
        return FeedScreen(session: session, standalone: true);
      case 'community/new':
        return signedIn ? ComposeScreen(session: session) : null;
      case 'reels':
        return ReelsScreen(session: session);
      case 'events':
        return AllEventsScreen(session: session);
      case 'live':
        final live = session.live;
        final id = live?['video_id'] as String?;
        return id == null
            ? null
            : YouTubeScreen(id: id, url: live!['url'] as String, live: true);
      case 'me/edit':
        return signedIn ? EditProfileScreen(session: session) : null;
      case 'me/journey':
        return signedIn && session.journeyOn
            ? JourneyScreen(session: session)
            : null;
      case 'me/qr':
        return signedIn ? MyQrScreen(session: session) : null;
      case 'notifications':
        return signedIn ? NotificationsScreen(session: session) : null;
    }
    return null;
  }

  /// Opens [uri] in the app. True when it was an abvpconnect.org page the app knows.
  static bool open(Session session, Uri uri, {NavigatorState? nav}) {
    final w = screenFor(session, uri);
    if (w == null) return false;
    final n = nav ?? navigatorKey.currentState;
    if (n == null) return false;
    n.push(MaterialPageRoute(builder: (_) => w));
    return true;
  }

  static bool _ready(Session s) =>
      s.stage == SessionStage.member ||
      s.stage == SessionStage.guest ||
      s.stage == SessionStage.account;

  /// Listens for links opening the app. A link that arrives before sign-in waits until then.
  static Future<void> start(Session session) async {
    if (_sub != null) return;
    void handle(Uri uri) {
      if (screenFor(session, uri) == null) return;
      if (_ready(session) && navigatorKey.currentState != null) {
        open(session, uri);
      } else {
        _waiting = uri;
      }
    }

    session.addListener(() {
      final w = _waiting;
      if (w != null && _ready(session)) {
        _waiting = null;
        // After the home screen has been built.
        WidgetsBinding.instance.addPostFrameCallback((_) => open(session, w));
      }
    });
    try {
      final links = AppLinks();
      final first = await links.getInitialLink();
      if (first != null) handle(first);
      _sub = links.uriLinkStream.listen(handle, onError: (_) {});
    } catch (_) {
      // Not available (tests, web): links simply open the website.
    }
  }
}
