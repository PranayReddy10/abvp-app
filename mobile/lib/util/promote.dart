import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../ads.dart';
import '../api/api_client.dart';
import '../l10n.dart';
import '../screens/promote/new_promotion_screen.dart';
import '../screens/promote/promotions_screen.dart';
import '../state/session.dart';
import '../theme.dart';

/// Paid promotions are bought on ads.abvpconnect.org. On iPhone the button
/// shows only when admin allows it (Apple rules on outside payments).
Future<bool> promotionsOpen(Session session) async {
  final c = await Ads.load(session);
  final p = (c.json['promotions'] as Map?)?.cast<String, dynamic>();
  if (p == null || p['enabled'] != true) return false;
  if (!kIsWeb && Platform.isIOS && p['ios_button'] != true) return false;
  return true;
}

/// Opens Promote: on Android the app's own screens (already signed in),
/// elsewhere ads.abvpconnect.org. [kind]/[postId] jump straight to creating
/// one, e.g. boosting a post.
Future<void> openPromote(
  BuildContext context,
  Session session, {
  String? kind,
  int? postId,
}) async {
  if (!kIsWeb && Platform.isAndroid) {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => kind == null
            ? PromotionsScreen(session: session)
            : NewPromotionScreen(session: session, kind: kind, postId: postId),
      ),
    );
    return;
  }
  final messenger = ScaffoldMessenger.of(context);
  try {
    final d = await session.api.post('/auth/handoff') as Map;
    var url = d['url'] as String;
    if (kind != null) {
      url +=
          '&next=${Uri.encodeComponent('/new?kind=$kind${postId != null ? '&post=$postId' : ''}')}';
    }
    final ok = await launchUrl(
      Uri.parse(url),
      mode: LaunchMode.inAppBrowserView,
    );
    if (!ok) {
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    }
  } on ApiException catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(e.message)));
  } catch (_) {
    messenger.showSnackBar(
      SnackBar(content: Text(t('Could not open ABVP Connect Ads.'))),
    );
  }
}

/// The paid tag under a member's name, e.g. "🎓 State topper 2026".
class PromoTagChip extends StatelessWidget {
  const PromoTagChip(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 4),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [AppColors.soft(0xFFFFE7D4), AppColors.soft(0xFFFFF4EA)],
        ),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: AppColors.soft(0xFFFFD4B3)),
      ),
      child: Text(
        text,
        style: const TextStyle(
          color: Color(0xFFB84D0C),
          fontWeight: FontWeight.w700,
          fontSize: AppText.label,
        ),
      ),
    );
  }
}
