import 'dart:convert';

import '../l10n.dart';

import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart' show XFile;

import '../config.dart';

/// Error returned by the API, with a stable code and a message safe to show.
class ApiException implements Exception {
  ApiException(this.code, this.message, {this.status = 0});
  final String code;
  final String message;
  final int status;

  @override
  String toString() => message;
}

/// Talks to the Laravel API. Responses are { success, data, meta } or
/// { success: false, error: { code, message } }.
class ApiClient {
  ApiClient({http.Client? client, FlutterSecureStorage? storage})
    : _http = client ?? http.Client(),
      _storage = storage ?? const FlutterSecureStorage();

  final http.Client _http;
  final FlutterSecureStorage _storage;
  static const _tokenKey = 'abvp.token';
  String? _token;

  Future<bool> restoreToken() async {
    _token = await _storage.read(key: _tokenKey);
    return _token != null;
  }

  Future<void> saveToken(String token) async {
    _token = token;
    await _storage.write(key: _tokenKey, value: token);
  }

  Future<void> clearToken() async {
    _token = null;
    await _storage.delete(key: _tokenKey);
  }

  Future<String?> readCache(String key) => _storage.read(key: 'cache.$key');
  Future<void> writeCache(String key, String value) =>
      _storage.write(key: 'cache.$key', value: value);

  /// android, ios or web – sent with every request so admins can see where people use the app.
  static final String platform = kIsWeb
      ? 'web'
      : Platform.isIOS
      ? 'ios'
      : Platform.isAndroid
      ? 'android'
      : 'app';

  /// This app's build number (set at start), so the server only offers screens this build has.
  static String build = '';

  /// The version name, e.g. "1.3.8", shown in admin Analysis → App versions.
  static String version = '';

  Map<String, String> get _headers => {
    'Accept': 'application/json',
    'X-Platform': platform,
    if (build.isNotEmpty) 'X-App-Build': build,
    if (version.isNotEmpty) 'X-App-Version': version,
    if (_token != null) 'Authorization': 'Bearer $_token',
  };

  Future<dynamic> get(String path) =>
      _send(() => _http.get(_uri(path), headers: _headers));

  Future<dynamic> post(String path, [Map<String, dynamic>? body]) => _send(
    () => _http.post(
      _uri(path),
      headers: {..._headers, 'Content-Type': 'application/json'},
      body: jsonEncode(body ?? {}),
    ),
  );

  Future<dynamic> patch(String path, Map<String, dynamic> body) => _send(
    () => _http.patch(
      _uri(path),
      headers: {..._headers, 'Content-Type': 'application/json'},
      body: jsonEncode(body),
    ),
  );

  Future<dynamic> put(String path, Map<String, dynamic> body) => _send(
    () => _http.put(
      _uri(path),
      headers: {..._headers, 'Content-Type': 'application/json'},
      body: jsonEncode(body),
    ),
  );

  Future<dynamic> upload(String path, String field, File file) =>
      _send(() async {
        final req = http.MultipartRequest('POST', _uri(path))
          ..headers.addAll(_headers)
          ..files.add(await http.MultipartFile.fromPath(field, file.path));
        return http.Response.fromStream(await _http.send(req));
      });

  /// Multipart form with text fields and any number of files under one field name (e.g. photos[]).
  Future<dynamic> uploadForm(
    String path,
    Map<String, String> fields,
    String fileField,
    List<File> files,
  ) => _send(() async {
    final req = http.MultipartRequest('POST', _uri(path))
      ..headers.addAll(_headers)
      ..fields.addAll(fields);
    for (final f in files) {
      req.files.add(await http.MultipartFile.fromPath(fileField, f.path));
    }
    return http.Response.fromStream(await _http.send(req));
  });

  /// Multipart form from picked files (bytes), so it works on phones and the web build alike.
  /// Photos (and optionally other files, such as one video) in one request. Big uploads get
  /// five minutes instead of the usual 20 seconds.
  Future<dynamic> uploadPicked(
    String path,
    Map<String, String> fields,
    String fileField,
    List<XFile> files, {
    Map<String, XFile> extra = const {},
  }) => _send(() async {
    final req = http.MultipartRequest('POST', _uri(path))
      ..headers.addAll(_headers)
      ..fields.addAll(fields);
    for (final f in files) {
      req.files.add(
        http.MultipartFile.fromBytes(
          fileField,
          await f.readAsBytes(),
          filename: f.name,
        ),
      );
    }
    for (final e in extra.entries) {
      req.files.add(
        await http.MultipartFile.fromPath(
          e.key,
          e.value.path,
          filename: e.value.name,
        ),
      );
    }
    return http.Response.fromStream(await _http.send(req));
  }, timeout: const Duration(minutes: 5));

  Future<dynamic> delete(String path, [Map<String, dynamic>? body]) => _send(
    () => _http.delete(
      _uri(path),
      headers: body == null
          ? _headers
          : {..._headers, 'Content-Type': 'application/json'},
      body: body == null ? null : jsonEncode(body),
    ),
  );

  /// Full envelope (data + meta) for list screens that need counts.
  Future<Map<String, dynamic>> getWithMeta(String path) async {
    final res = await _http
        .get(_uri(path), headers: _headers)
        .timeout(const Duration(seconds: 20));
    final json = jsonDecode(res.body) as Map<String, dynamic>;
    if (json['success'] != true) {
      final e = (json['error'] as Map<String, dynamic>?) ?? {};
      throw ApiException(
        e['code'] as String? ?? 'HTTP_${res.statusCode}',
        e['message'] as String? ?? t('Something went wrong.'),
        status: res.statusCode,
      );
    }
    return json;
  }

  Uri _uri(String path) => Uri.parse('$apiBaseUrl$path');

  Future<dynamic> _send(
    Future<http.Response> Function() call, {
    Duration timeout = const Duration(seconds: 20),
  }) async {
    http.Response res;
    try {
      res = await call().timeout(timeout);
    } on SocketException {
      throw ApiException(
        'NETWORK',
        t('No internet connection. Check your network and try again.'),
      );
    } on Exception {
      throw ApiException(
        'NETWORK',
        t('Could not reach the server. Try again in a moment.'),
      );
    }

    Map<String, dynamic>? json;
    try {
      json = jsonDecode(res.body) as Map<String, dynamic>;
    } catch (_) {
      json = null;
    }

    if (res.statusCode >= 200 &&
        res.statusCode < 300 &&
        json?['success'] == true) {
      return json!['data'];
    }

    final error = (json?['error'] as Map<String, dynamic>?) ?? {};
    throw ApiException(
      error['code'] as String? ?? 'HTTP_${res.statusCode}',
      error['message'] as String? ?? t('Something went wrong. Try again.'),
      status: res.statusCode,
    );
  }
}
