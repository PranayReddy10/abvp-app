import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_dynamic_icon_plus/flutter_dynamic_icon_plus.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

/// The logo admins upload in admin → Settings → Logo & app icon (null = the built-in emblem).
/// Saved on the phone, so the opening screen shows it straight away next time.
final ValueNotifier<Uint8List?> brandLogo = ValueNotifier(null);

const _builtIn = 'assets/brand/emblem.png';

/// The home-screen icon admin picked (saved on the phone), so the opening
/// screen can match it: the conference icon shows the conference badge.
final ValueNotifier<String> brandIcon = ValueNotifier('default');

/// Opening-screen artwork for icons that are not the plain ABVP emblem.
const splashArt = {'adhiveshan': 'assets/brand/splash_adhiveshan.png'};

/// Home-screen icons built into the app (see AndroidManifest activity-alias and
/// ios/Runner/Assets.xcassets/AppIcon-*.appiconset). Admin picks one of these.
const appIcons = ['default', 'night', 'tiranga', 'utsav', 'adhiveshan'];

class Brand {
  static Future<File?> _file(String name) async {
    try {
      final dir = await getApplicationSupportDirectory();
      return File('${dir.path}/$name');
    } catch (_) {
      return null;
    }
  }

  /// Before the first screen: show the logo saved last time.
  static Future<void> restore() async {
    if (kIsWeb) return;
    try {
      final f = await _file('brand_logo.img');
      if (f != null && await f.exists())
        brandLogo.value = await f.readAsBytes();
    } catch (_) {}
    try {
      final f = await _file('brand_icon.txt');
      if (f != null && await f.exists()) {
        final v = (await f.readAsString()).trim();
        if (appIcons.contains(v)) brandIcon.value = v;
      }
    } catch (_) {}
  }

  /// Follows `brand` from GET /site: downloads a new logo, drops a removed one,
  /// and switches the home-screen icon.
  static Future<void> apply(Map<String, dynamic>? brand) async {
    if (brand == null || kIsWeb) return;
    await _applyLogo(
      brand['logo_url'] as String?,
      brand['logo_version']?.toString(),
    );
    await _applyIcon((brand['app_icon'] ?? 'default').toString());
  }

  static Future<void> _applyLogo(String? url, String? version) async {
    try {
      final img = await _file('brand_logo.img');
      final ver = await _file('brand_logo.ver');
      if (img == null || ver == null) return;
      if (url == null || version == null) {
        if (await img.exists()) await img.delete();
        if (await ver.exists()) await ver.delete();
        brandLogo.value = null;
        return;
      }
      final have = await ver.exists() ? await ver.readAsString() : null;
      if (have == version && brandLogo.value != null) return;
      final res = await http.get(Uri.parse(url));
      final type = res.headers['content-type'] ?? '';
      if (res.statusCode != 200 || !type.startsWith('image/')) return;
      await img.writeAsBytes(res.bodyBytes, flush: true);
      await ver.writeAsString(version, flush: true);
      brandLogo.value = res.bodyBytes;
    } catch (_) {
      // Offline: keep whatever is showing.
    }
  }

  static Future<void> _applyIcon(String icon) async {
    if (!appIcons.contains(icon)) return;
    brandIcon.value = icon;
    try {
      final f = await _file('brand_icon.txt');
      await f?.writeAsString(icon, flush: true);
    } catch (_) {}
    if (defaultTargetPlatform != TargetPlatform.android &&
        defaultTargetPlatform != TargetPlatform.iOS) {
      return;
    }
    try {
      if (!await FlutterDynamicIconPlus.supportsAlternateIcons) return;
      final ios = defaultTargetPlatform == TargetPlatform.iOS;
      // Android: activity-alias ".night"; iPhone: icon set "AppIcon-night"; null = default.
      final want = icon == 'default' ? null : (ios ? 'AppIcon-$icon' : icon);
      final now = await FlutterDynamicIconPlus.alternateIconName;
      String? norm(String? n) => n == null || n.isEmpty || n.endsWith('DEFAULT')
          ? null
          : n.split('.').last;
      if (norm(now) == norm(want)) return;
      await FlutterDynamicIconPlus.setAlternateIconName(iconName: want);
    } catch (_) {
      // Some launchers do not allow it: keep the current icon.
    }
  }
}

/// The ABVP logo: the one uploaded in admin if there is one, otherwise the built-in emblem.
class BrandLogo extends StatelessWidget {
  const BrandLogo({super.key, this.size, this.fit = BoxFit.contain});

  final double? size;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Uint8List?>(
      valueListenable: brandLogo,
      builder: (context, bytes, _) {
        final fallback = Image.asset(
          _builtIn,
          width: size,
          height: size,
          fit: fit,
          errorBuilder: (_, _, _) => SizedBox(width: size, height: size),
        );
        if (bytes == null) return fallback;
        return ClipOval(
          child: Image.memory(
            bytes,
            width: size,
            height: size,
            fit: BoxFit.cover,
            gaplessPlayback: true,
            errorBuilder: (_, _, _) => fallback,
          ),
        );
      },
    );
  }
}

/// For places that need an [ImageProvider] (the QR code centre).
ImageProvider brandLogoImage() {
  final bytes = brandLogo.value;
  return bytes == null ? const AssetImage(_builtIn) : MemoryImage(bytes);
}
