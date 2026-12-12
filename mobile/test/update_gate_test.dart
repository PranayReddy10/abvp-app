import 'dart:convert';

import 'package:abvp_connect/api/api_client.dart';
import 'package:abvp_connect/theme.dart';
import 'package:abvp_connect/widgets/update_gate.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

ApiClient _api(Map<String, dynamic> android, {bool allowSkip = true}) =>
    ApiClient(
      client: MockClient(
        (req) async => http.Response(
          jsonEncode({
            'success': true,
            'data': {
              'android': android,
              'ios': {'min': null, 'latest': null, 'url': null},
              'message': null,
              'allow_skip': allowSkip,
            },
            'meta': {},
          }),
          200,
          headers: {'content-type': 'application/json'},
        ),
      ),
    );

Future<void> _pump(WidgetTester tester, ApiClient api, String version) async {
  final nav = GlobalKey<NavigatorState>();
  await tester.pumpWidget(
    MaterialApp(
      navigatorKey: nav,
      theme: buildTheme(),
      home: UpdateGate(
        api: api,
        navigatorKey: nav,
        version: version,
        platform: 'android',
        child: const Scaffold(body: Text('HOME')),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test('compares versions number by number, ignoring the build', () {
    expect(compareVersions('1.2.0', '1.10.0') < 0, isTrue);
    expect(compareVersions('1.1.5+15', '1.1.5'), 0);
    expect(compareVersions('2.0', '1.9.9') > 0, isTrue);
    expect(compareVersions('1.1', '1.1.1') < 0, isTrue);
  });

  testWidgets('older than the minimum: the app is blocked', (tester) async {
    await _pump(
      tester,
      _api({'min': '1.2.0', 'latest': '1.2.0', 'url': 'https://example.com'}),
      '1.1.5',
    );
    expect(find.text('HOME'), findsNothing);
    expect(find.text('Update required'), findsOneWidget);
    expect(find.text('Update now'), findsOneWidget);
    // "Not now" lets them in for this time.
    await tester.tap(find.text('Not now'));
    await tester.pump();
    expect(find.text('Update required'), findsNothing);
    expect(find.text('HOME'), findsOneWidget);
  });

  testWidgets('Not now switched off in admin: a real block', (tester) async {
    await _pump(
      tester,
      _api({
        'min': '1.2.0',
        'latest': '1.2.0',
        'url': 'https://example.com',
      }, allowSkip: false),
      '1.1.5',
    );
    expect(find.text('Update required'), findsOneWidget);
    expect(find.text('Not now'), findsNothing);
    expect(find.text('HOME'), findsNothing);
  });

  testWidgets('older than the latest: a skippable prompt', (tester) async {
    await _pump(
      tester,
      _api({'min': '1.0.0', 'latest': '1.2.0', 'url': 'https://example.com'}),
      '1.1.5',
    );
    expect(find.text('HOME'), findsOneWidget);
    expect(find.text('New version available'), findsOneWidget);
    await tester.tap(find.text('Later'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('New version available'), findsNothing);
    expect(find.text('HOME'), findsOneWidget);
  });

  testWidgets('up to date: nothing shows', (tester) async {
    await _pump(
      tester,
      _api({'min': '1.1.0', 'latest': '1.1.5', 'url': 'https://example.com'}),
      '1.1.5',
    );
    expect(find.text('HOME'), findsOneWidget);
    expect(find.text('New version available'), findsNothing);
    expect(find.text('Update required'), findsNothing);
  });
}
