import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Facts about this installed copy of the app, for setting up Google sign-in.
class AppInfo {
  static const packageName = 'com.abvp.connect';
  static const _channel = MethodChannel('abvp/app');

  /// SHA-1 fingerprints of the key that signed this install (Android only).
  static Future<List<String>> signingSha1() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return [];
    try {
      final r = await _channel.invokeMethod<List<dynamic>>('signingSha1');
      return (r ?? []).cast<String>();
    } catch (_) {
      return [];
    }
  }
}
