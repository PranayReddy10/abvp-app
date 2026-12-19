import 'package:flutter/foundation.dart';
import 'package:in_app_review/in_app_review.dart';
import 'package:url_launcher/url_launcher.dart';

import 'state/session.dart';

/// Rate / review the app on Google Play or the App Store.
///
/// [maybeAsk] shows the store's own review sheet now and then, never to everyone at once:
/// after the 5th day the app is opened, at least 3 days after the first use, and at most once
/// every 90 days. Google Play and Apple also limit how often the sheet really appears.
/// [openStore] is the "Rate the app" item in the menu: it always opens the store page.
class RateApp {
  static const _launches = 'rate.days';
  static const _first = 'rate.first';
  static const _lastDay = 'rate.last_day';
  static const _asked = 'rate.asked';

  static bool get _supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  /// Call once per app start for a signed-in person.
  static Future<void> maybeAsk(Session session) async {
    if (!_supported) return;
    try {
      final api = session.api;
      final now = DateTime.now();
      final today = '${now.year}-${now.month}-${now.day}';
      final first = DateTime.tryParse(await api.readCache(_first) ?? '');
      if (first == null) await api.writeCache(_first, now.toIso8601String());
      // Count days the app was used, not every open.
      var days = int.tryParse(await api.readCache(_launches) ?? '') ?? 0;
      if (await api.readCache(_lastDay) != today) {
        days++;
        await api.writeCache(_launches, '$days');
        await api.writeCache(_lastDay, today);
      }
      final asked = DateTime.tryParse(await api.readCache(_asked) ?? '');
      final ready =
          days >= 5 &&
          first != null &&
          now.difference(first).inDays >= 3 &&
          (asked == null || now.difference(asked).inDays >= 90);
      if (!ready) return;
      final review = InAppReview.instance;
      if (!await review.isAvailable()) return;
      await api.writeCache(_asked, now.toIso8601String());
      // Let the screen settle first, so the sheet does not cover what they opened the app for.
      await Future<void>.delayed(const Duration(seconds: 20));
      await review.requestReview();
    } catch (_) {
      // Never let a review prompt get in the way.
    }
  }

  /// The App Store ID from the iPhone link saved in Admin → Settings → App links.
  static String? _appStoreId(Session session) {
    final ios = session.appLinks?['ios'] as String?;
    return RegExp(r'id(\d{6,})').firstMatch(ios ?? '')?.group(1);
  }

  /// "Rate the app": the store page, where people can rate and write a review.
  static Future<void> openStore(Session session) async {
    final ios = defaultTargetPlatform == TargetPlatform.iOS;
    final id = _appStoreId(session);
    try {
      if (_supported && (!ios || id != null)) {
        await InAppReview.instance.openStoreListing(appStoreId: id);
        return;
      }
    } catch (_) {
      // Fall back to the saved link below.
    }
    final links = session.appLinks ?? const <String, dynamic>{};
    final saved = links[ios ? 'ios' : 'android'] as String?;
    final link =
        saved ??
        'https://play.google.com/store/apps/details?id=com.abvp.connect';
    await launchUrl(Uri.parse(link), mode: LaunchMode.externalApplication);
  }
}
