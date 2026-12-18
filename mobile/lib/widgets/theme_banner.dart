import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../l10n.dart';
import '../links.dart';
import '../state/session.dart';
import '../util/open_link.dart';

/// The occasion banner (e.g. the Telangana heritage conference theme) set in admin.
class ThemeBanner extends StatelessWidget {
  const ThemeBanner({super.key, required this.session});
  final Session session;

  Color _hex(Object? v, Color fallback) {
    final s = '${v ?? ''}'.replaceAll('#', '');
    if (s.length != 6) return fallback;
    final n = int.tryParse(s, radix: 16);
    return n == null ? fallback : Color(0xFF000000 | n);
  }

  void _open(BuildContext context, String link) {
    if (link.isEmpty) return;
    final uri = Uri.parse(
      link.startsWith('/') ? 'https://abvpconnect.org$link' : link,
    );
    if (AbvpLinks.open(session, uri, nav: Navigator.of(context))) return;
    openLink(uri.toString());
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: session,
      builder: (context, _) {
        final th = session.theme;
        if (th == null) return const SizedBox.shrink();
        final top = _hex(th['top'], const Color(0xFF7A1F0E));
        final bottom = _hex(th['bottom'], const Color(0xFFD9480F));
        final title = '${th['title'] ?? ''}'.trim();
        final sub = '${th['subtitle'] ?? ''}'.trim();
        final link = '${th['link'] ?? ''}'.trim();
        final label = '${th['link_label'] ?? ''}'.trim();
        return Padding(
          padding: const EdgeInsets.only(bottom: 18),
          child: Material(
            borderRadius: BorderRadius.circular(20),
            clipBehavior: Clip.antiAlias,
            elevation: 3,
            shadowColor: Colors.black26,
            child: InkWell(
              onTap: link.isEmpty ? null : () => _open(context, link),
              child: Ink(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [top, bottom],
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    AspectRatio(
                      aspectRatio: 1500 / 620,
                      child: CachedNetworkImage(
                        imageUrl: '${th['image_url']}',
                        fit: BoxFit.cover,
                        fadeInDuration: const Duration(milliseconds: 200),
                        errorWidget: (_, __, ___) => const SizedBox.shrink(),
                      ),
                    ),
                    if (title.isNotEmpty || sub.isNotEmpty || link.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (title.isNotEmpty)
                                    Text(
                                      title,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.w800,
                                        fontSize: 17,
                                      ),
                                    ),
                                  if (sub.isNotEmpty) ...[
                                    const SizedBox(height: 2),
                                    Text(
                                      sub,
                                      style: TextStyle(
                                        color: Colors.white.withValues(
                                          alpha: 0.88,
                                        ),
                                        fontSize: 13,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            if (link.isNotEmpty) ...[
                              const SizedBox(width: 10),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 7,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  label.isEmpty ? t('Open') : label,
                                  style: TextStyle(
                                    color: top,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 12.5,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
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
