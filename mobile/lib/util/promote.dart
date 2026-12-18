import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../ads.dart';
import '../api/api_client.dart';
import '../l10n.dart';
import '../screens/promote_screen.dart';
import '../state/session.dart';

/// Paid promotions are bought on ads.abvpconnect.org. On iPhone the button
/// shows only when admin allows it (Apple rules on outside payments).
Future<bool> promotionsOpen(Session session) async {
  final c = await Ads.load(session);
  final p = (c.json['promotions'] as Map?)?.cast<String, dynamic>();
  if (p == null || p['enabled'] != true) return false;
  if (!kIsWeb && Platform.isIOS && p['ios_button'] != true) return false;
  return true;
}

/// Opens ads.abvpconnect.org already signed in. [to] is a page there, e.g.
/// `/new?kind=post&post=12`.
Future<void> openPromote(
  BuildContext context,
  Session session, {
  String? to,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    final d = await session.api.post('/auth/handoff') as Map;
    var url = d['url'] as String;
    if (to != null) url += '&next=${Uri.encodeComponent(to)}';
    if (!kIsWeb && Platform.isAndroid) {
      if (!context.mounted) return;
      await Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => PromoteScreen(url: url)));
      return;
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
        gradient: const LinearGradient(
          colors: [Color(0xFFFFE7D4), Color(0xFFFFF4EA)],
        ),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: const Color(0xFFFFD4B3)),
      ),
      child: Text(
        text,
        style: const TextStyle(
          color: Color(0xFFB84D0C),
          fontWeight: FontWeight.w700,
          fontSize: 12,
        ),
      ),
    );
  }
}
