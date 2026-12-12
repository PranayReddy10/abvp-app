import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../l10n.dart';
import '../links.dart';
import '../state/session.dart';

/// The admin's pinned message at the top of the app, e.g. "Bus 4 leaves at 6 pm from Gate 2"
/// (Admin → Settings → Banner & status). Closing it hides it until the message changes.
class AnnouncementBanner extends StatefulWidget {
  const AnnouncementBanner({super.key, required this.session, this.visible});
  final Session session;

  /// Set to true while the banner shows, so the screen below can drop its own top padding.
  final ValueNotifier<bool>? visible;

  @override
  State<AnnouncementBanner> createState() => _AnnouncementBannerState();
}

class _AnnouncementBannerState extends State<AnnouncementBanner> {
  String? _closed;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    widget.session.api.readCache('ann_closed').then((v) {
      if (mounted)
        setState(() {
          _closed = v;
          _loaded = true;
        });
    });
  }

  Future<void> _open(String link) async {
    final uri = link.startsWith('/')
        ? Uri.parse('https://abvpconnect.org$link')
        : Uri.tryParse(link);
    if (uri == null) return;
    // Our own pages open in the app when it has them; everything else in the browser.
    if (!AbvpLinks.open(widget.session, uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.session,
      builder: (context, _) {
        final a = widget.session.announcement;
        final id = a?['id']?.toString();
        final text = (a?['text'] as String?)?.trim() ?? '';
        final show = _loaded && a != null && text.isNotEmpty && id != _closed;
        final v = widget.visible;
        if (v != null && v.value != show) {
          WidgetsBinding.instance.addPostFrameCallback((_) => v.value = show);
        }
        if (!show) return const SizedBox.shrink();
        final level = a['level'] as String? ?? 'info';
        final color = switch (level) {
          'urgent' => const Color(0xFFB91C1C),
          'good' => const Color(0xFF15803D),
          _ => const Color(0xFF1E3A8A),
        };
        final link = a['link'] as String?;
        return Material(
          color: color,
          child: SafeArea(
            bottom: false,
            child: InkWell(
              onTap: link == null ? null : () => _open(link),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 8, 4, 8),
                child: Row(
                  children: [
                    Icon(
                      level == 'urgent'
                          ? Icons.warning_amber_rounded
                          : level == 'good'
                          ? Icons.check_circle_outline_rounded
                          : Icons.campaign_outlined,
                      color: Colors.white,
                      size: 20,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        text,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          height: 1.3,
                        ),
                      ),
                    ),
                    if (link != null)
                      Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: Text(
                          '${a['link_label'] as String? ?? t('Open')} ›',
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                            decoration: TextDecoration.underline,
                            decorationColor: Colors.white,
                          ),
                        ),
                      ),
                    IconButton(
                      tooltip: t('Close'),
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(
                        Icons.close_rounded,
                        color: Colors.white,
                      ),
                      onPressed: () {
                        setState(() => _closed = id);
                        widget.session.api.writeCache('ann_closed', id ?? '');
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
