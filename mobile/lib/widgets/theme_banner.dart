import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../links.dart';
import '../state/session.dart';
import '../util/open_link.dart';

Color _hex(Object? v, Color fallback) {
  final s = '${v ?? ''}'.replaceAll('#', '');
  if (s.length != 6) return fallback;
  final n = int.tryParse(s, radix: 16);
  return n == null ? fallback : Color(0xFF000000 | n);
}

/// The festival / conference look for the top of home (Admin → Settings → Occasion theme):
/// header colours, a marigold garland along the top and a skyline along the bottom,
/// like shopping apps dress their home for Diwali or Christmas.
class HomeThemeArt {
  HomeThemeArt._(this.json);
  final Map<String, dynamic> json;

  static HomeThemeArt? of(Map<String, dynamic> theme) =>
      '${theme['image_url'] ?? ''}'.startsWith('https://')
      ? HomeThemeArt._(theme)
      : null;

  Color get top => _hex(json['top'], const Color(0xFF7A1F0E));
  Color get bottom => _hex(json['bottom'], const Color(0xFFD9480F));

  /// Colour under the skyline's ground line, so no stripe shows above the first card.
  Color? get ground =>
      json['ground'] == null ? null : _hex(json['ground'], bottom);
  String get imageUrl => '${json['image_url']}';
  String? get garlandUrl {
    final g = '${json['garland_url'] ?? ''}';
    return g.startsWith('https://') ? g : null;
  }

  String get title => '${json['title'] ?? ''}'.trim();
  String get link => '${json['link'] ?? ''}'.trim();

  /// Tests draw local copies of the pictures instead of downloading them.
  @visibleForTesting
  static Widget Function(String url, BoxFit fit)? debugImage;

  static Widget _img(String url, {BoxFit fit = BoxFit.fitWidth}) =>
      debugImage?.call(url, fit) ??
      CachedNetworkImage(
        imageUrl: url,
        fit: fit,
        alignment: Alignment.bottomCenter,
        fadeInDuration: const Duration(milliseconds: 250),
        errorWidget: (_, _, _) => const SizedBox.shrink(),
      );

  /// Height ÷ width of the skyline picture (sent by the server; 1500 × 490 by default).
  double get artRatio {
    final r = json['ratio'];
    return r is num && r > 0.1 && r < 2 ? r.toDouble() : 490 / 1500;
  }

  void open(BuildContext context, Session session) {
    if (link.isEmpty) return;
    final uri = Uri.parse(
      link.startsWith('/') ? 'https://abvpconnect.org$link' : link,
    );
    if (AbvpLinks.open(session, uri, nav: Navigator.of(context))) return;
    openLink(uri.toString());
  }

  /// Pictures behind the header content: garland at the top, skyline at the bottom.
  List<Widget> layers(
    BuildContext context,
    Session session, {
    required double top,
  }) {
    final g = garlandUrl;
    return [
      // Fills the whole header from the top (text sits on the sky and monuments);
      // its dark ground fades into the header colour at the bottom.
      Positioned.fill(
        child: IgnorePointer(
          child: ShaderMask(
            blendMode: BlendMode.dstIn,
            shaderCallback: (r) => const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Colors.black, Colors.black, Colors.transparent],
              stops: [0, 0.78, 1],
            ).createShader(r),
            child: _img(imageUrl, fit: BoxFit.cover),
          ),
        ),
      ),
      if (g != null)
        Positioned(
          left: 0,
          right: 0,
          top: top - 2,
          child: IgnorePointer(child: _img(g)),
        ),
    ];
  }

  /// The festive line and the space that lets the skyline show under the chips.
  Widget footer(BuildContext context, Session session) {
    final w = MediaQuery.sizeOf(context).width;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: link.isEmpty ? null : () => open(context, session),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title.isNotEmpty) ...[
            const SizedBox(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(
                  Icons.auto_awesome,
                  size: 14,
                  color: Color(0xFFFFE8A3),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    title,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontFamily: 'Anek',
                      color: Color(0xFFFFE8A3),
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.3,
                      shadows: [Shadow(color: Colors.black38, blurRadius: 8)],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                const Icon(
                  Icons.auto_awesome,
                  size: 14,
                  color: Color(0xFFFFE8A3),
                ),
              ],
            ),
          ],
          // Room for the monuments; the top of the picture is sky and fades in
          // behind the chips and the festive line.
          SizedBox(height: math.max(24, w * artRatio * 0.42 - 30)),
        ],
      ),
    );
  }
}
