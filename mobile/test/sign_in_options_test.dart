import 'dart:convert';

import 'package:abvp_connect/api/api_client.dart';
import 'package:abvp_connect/state/session.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// No network, but the options saved from the last good answer.
class _Offline extends ApiClient {
  _Offline(this.saved)
    : super(client: MockClient((_) async => throw http.ClientException('off')));
  final String? saved;
  final writes = <String, String>{};
  @override
  Future<String?> readCache(String key) async => saved;
  @override
  Future<void> writeCache(String key, String value) async =>
      writes[key] = value;
}

void main() {
  const options = {
    'otp': false,
    'password': true,
    'google': true,
    'google_web_client_id': 'w',
    'google_ios_client_id': 'i',
    'apple': true,
    'password_reset': {'sms': true, 'email': false},
  };

  test('with no network the saved sign-in options are used', () async {
    final s = Session(_Offline(jsonEncode(options)));
    await s.loadOptions(tries: 1);
    expect(s.optionsLoaded, isTrue);
    expect(s.otpEnabled, isFalse);
    expect(s.googleEnabled, isTrue);
    expect(s.appleEnabled, isTrue);
    expect(s.passwordResetEnabled, isTrue);
  });

  test('with no network and nothing saved, codes stay on', () async {
    final s = Session(_Offline(null));
    await s.loadOptions(tries: 1);
    expect(s.optionsLoaded, isFalse);
    expect(s.otpEnabled, isTrue);
  });

  test('a good answer is saved for next time', () async {
    final api = _Cached(
      MockClient(
        (_) async => http.Response(
          jsonEncode({'success': true, 'data': options, 'meta': {}}),
          200,
          headers: {'content-type': 'application/json'},
        ),
      ),
    );
    final s = Session(api);
    await s.loadOptions(tries: 1);
    expect(s.otpEnabled, isFalse);
    expect(jsonDecode(api.writes['auth.options']!)['apple'], isTrue);
  });
}

class _Cached extends ApiClient {
  _Cached(http.Client c) : super(client: c);
  final writes = <String, String>{};
  @override
  Future<String?> readCache(String key) async => null;
  @override
  Future<void> writeCache(String key, String value) async =>
      writes[key] = value;
}
