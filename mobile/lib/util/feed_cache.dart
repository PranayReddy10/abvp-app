import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// The first page of the feed, saved on the phone, so the feed shows at once
/// when the app opens (like Instagram) and refreshes in the background.
/// One file per member and tab, so another account never sees it.
class FeedCache {
  static Future<File?> _file(String key) async {
    try {
      final dir = await getApplicationCacheDirectory();
      final safe = key.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
      return File('${dir.path}/feed_$safe.json');
    } catch (_) {
      return null; // tests and unsupported platforms: no cache
    }
  }

  static Future<List<Map<String, dynamic>>?> read(String key) async {
    try {
      final f = await _file(key);
      if (f == null || !await f.exists()) return null;
      final data = jsonDecode(await f.readAsString());
      return (data as List).cast<Map<String, dynamic>>();
    } catch (_) {
      return null;
    }
  }

  static Future<void> write(
    String key,
    List<Map<String, dynamic>> posts,
  ) async {
    try {
      final f = await _file(key);
      await f?.writeAsString(jsonEncode(posts.take(20).toList()));
    } catch (_) {
      // A cache that cannot be written is simply skipped.
    }
  }
}
