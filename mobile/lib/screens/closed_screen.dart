import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../l10n.dart';
import '../state/session.dart';
import '../theme.dart';
import 'guide/guide_widgets.dart' show FloatingOrbs;

/// Maintenance or Coming soon, set in Admin → Settings → Site status. Admins still get in.
class ClosedScreen extends StatefulWidget {
  const ClosedScreen({super.key, required this.session});
  final Session session;

  @override
  State<ClosedScreen> createState() => _ClosedScreenState();
}

class _ClosedScreenState extends State<ClosedScreen> {
  late final Timer _tick;
  late final Timer _poll;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
    // Opens by itself when the admin sets it back to Live.
    _poll = Timer.periodic(
      const Duration(minutes: 1),
      (_) => widget.session.loadSiteStatus(),
    );
  }

  @override
  void dispose() {
    _tick.cancel();
    _poll.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.session.siteStatus ?? const {};
    final soon = s['mode'] == 'coming_soon';
    final until = s['until'] == null
        ? null
        : DateTime.tryParse(s['until'] as String);
    final left = until == null
        ? Duration.zero
        : until.difference(DateTime.now());
    final title = (s['title'] as String?)?.isNotEmpty == true
        ? s['title'] as String
        : soon
        ? t('ABVP Connect is coming soon')
        : t('We are making ABVP Connect better');
    final message = (s['message'] as String?)?.isNotEmpty == true
        ? s['message'] as String
        : soon
        ? t(
            'Delegate registration, the conference guide and the members community open soon.',
          )
        : t('We will be back shortly. Thank you for your patience.');
    Widget box(int v, String label) => Container(
      width: 70,
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white24,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          Text(
            v.toString().padLeft(2, '0'),
            style: const TextStyle(
              color: Colors.white,
              fontSize: 26,
              fontWeight: FontWeight.w800,
            ),
          ),
          Text(
            label,
            style: const TextStyle(color: Colors.white70, fontSize: 11),
          ),
        ],
      ),
    );
    return Scaffold(
      body: Container(
        width: double.infinity,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFFF6A04D), AppColors.saffronDeep, AppColors.ink],
          ),
        ),
        child: Stack(
          children: [
            const Positioned.fill(child: FloatingOrbs()),
            SafeArea(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(28),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(6),
                        decoration: const BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                        ),
                        child: Image.asset(
                          'assets/brand/emblem.png',
                          width: 80,
                          height: 80,
                          errorBuilder: (_, _, _) =>
                              const SizedBox(width: 80, height: 80),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white24,
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Text(
                          soon
                              ? '🚀 ${t('Coming soon')}'
                              : '🛠 ${t('Maintenance')}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        title,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white,
                          fontFamily: 'Anek',
                          fontSize: 30,
                          fontWeight: FontWeight.w800,
                          height: 1.15,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        message,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          height: 1.4,
                        ),
                      ),
                      if (until != null && left > Duration.zero) ...[
                        const SizedBox(height: 22),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          alignment: WrapAlignment.center,
                          children: [
                            if (left.inDays > 0) box(left.inDays, t('days')),
                            box(left.inHours % 24, t('hours')),
                            box(left.inMinutes % 60, t('minutes')),
                            box(left.inSeconds % 60, t('seconds')),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Text(
                          DateFormat('EEEE, d MMMM · h:mm a')
                              .format(until.toLocal()),
                          style: const TextStyle(color: Colors.white70),
                        ),
                      ],
                      const SizedBox(height: 26),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          side: const BorderSide(color: Colors.white54),
                        ),
                        onPressed: () => widget.session.loadSiteStatus(),
                        icon: const Icon(Icons.refresh_rounded),
                        label: Text(t('Check again')),
                      ),
                      if (widget.session.me == null)
                        TextButton(
                          onPressed: widget.session.showAdminSignIn,
                          child: Text(
                            t('Admin sign-in'),
                            style: const TextStyle(color: Colors.white70),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
