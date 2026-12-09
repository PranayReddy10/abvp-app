import 'dart:convert';

import 'package:abvp_connect/api/api_client.dart';
import 'package:abvp_connect/screens/sign_in_screen.dart';
import 'package:abvp_connect/state/session.dart';
import 'package:abvp_connect/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _Api extends ApiClient {
  _Api(bool otp)
    : super(
        client: MockClient(
          (req) async => http.Response(
            jsonEncode({
              'success': true,
              'data': req.url.path.endsWith('/auth/options')
                  ? {'otp': otp, 'password': true, 'google': false}
                  : [],
              'meta': {},
            }),
            200,
            headers: {'content-type': 'application/json'},
          ),
        ),
      );
  @override
  Future<String?> readCache(String key) async => null;
  @override
  Future<void> writeCache(String key, String value) async {}
}

Future<Session> _open(WidgetTester tester, {required bool otp}) async {
  final s = Session(_Api(otp));
  await tester.pumpWidget(
    MaterialApp(
      theme: buildTheme(),
      home: SignInScreen(session: s),
    ),
  );
  return s;
}

void main() {
  testWidgets('switching to Create account while typing keeps one keyboard', (
    tester,
  ) async {
    await _open(tester, otp: false);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(TextField).first);
    await tester.pump();
    await tester.tap(find.byType(TextButton).last);
    await tester.pump(const Duration(milliseconds: 60));
    // Tap a field of the new form while the old one is still sliding out.
    await tester.tap(find.byType(TextField).last, warnIfMissed: false);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('options arriving while typing in the code form', (tester) async {
    final s = Session(_Api(true));
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: SignInScreen(session: s),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(TextField).first);
    await tester.pump();
    // Admin switched codes off: the form changes to password while focused.
    s.otpEnabled = false;
    s.notifyListeners();
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tap(find.byType(TextField).last, warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
