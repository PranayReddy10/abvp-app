import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:abvp_connect/api/api_client.dart';
import 'package:abvp_connect/models.dart';
import 'package:abvp_connect/screens/profile_screen.dart';
import 'package:abvp_connect/state/session.dart';
import 'package:abvp_connect/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

Future<void> _font(String family, String file) async {
  final l = FontLoader(family)
    ..addFont(Future.value(ByteData.view(File(file).readAsBytesSync().buffer)));
  await l.load();
}

Map<String, dynamic> _me({required bool member}) => {
  'id': 1,
  'name': 'Fresh Person',
  'mobile': '+919800000000',
  'email': null,
  'prant': null,
  'institution': null,
  'occupation': null,
  'gender': null,
  'is_member': member,
  'has_password': true,
  'locale': 'en',
  'profile': {
    'member_id': 'ABVP-IN-000001',
    'full_name': 'Fresh Person',
    'gender': null,
    'date_of_birth': '2003-03-03',
    'photo_url': null,
    'org_unit': {
      'id': 5,
      'name': 'Hyderabad',
      'label': 'Telangana › Hyderabad',
    },
    'institution': null,
    'course': null,
    'study_year': null,
    'bio': null,
    'languages': <String>[],
    'skills': <String>[],
    'links': <dynamic>[],
    'privacy': {
      'mobile': 'nobody',
      'email': 'office_bearers',
      'institution': 'members',
      'date_of_birth': 'nobody',
    },
    'membership_status': member ? 'approved' : 'draft',
    'verified': false,
    'social': {'followers': 0, 'following': 0, 'posts': 0},
    'verified_at': null,
    'approved_at': member ? '2026-11-25T10:00:00+00:00' : null,
    'vibhags': <dynamic>[],
    'responsibilities': <dynamic>[],
  },
  'application': null,
  'roles': <dynamic>[],
  'is_guest': false,
  'can_check_in': false,
  'permissions': <String>[],
};

void main() {
  testWidgets('settings: grouped sections fit a small phone', (tester) async {
    final shot = Platform.environment['SHOT'];
    if (shot != null) {
      await tester.runAsync(() async {
        await _font('Mukta', 'assets/fonts/Mukta-Bold.ttf');
        await _font('Mukta', 'assets/fonts/Mukta-SemiBold.ttf');
        await _font('Mukta', 'assets/fonts/Mukta-Regular.ttf');
        await _font(
          'MaterialIcons',
          '/opt/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
        );
      });
    }
    tester.view.physicalSize = Size(shot != null ? 400 : 320, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = ApiClient(
      client: MockClient(
        (req) async => http.Response(
          jsonEncode({'success': true, 'data': <dynamic>[], 'meta': {}}),
          200,
          headers: {'content-type': 'application/json'},
        ),
      ),
    );
    final json = _me(member: true);
    (json['profile'] as Map)['username'] = 'fresh.person';
    final s = Session(api)..me = Me(json);
    final key = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: RepaintBoundary(
          key: key,
          child: SettingsScreen(session: s),
        ),
      ),
    );
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    expect(tester.takeException(), isNull);
    expect(find.text('@fresh.person'), findsOneWidget);
    for (final x in ['ACCOUNT', 'ACTIVITY', 'PRIVACY', 'APP', 'Sign out']) {
      await tester.scrollUntilVisible(find.text(x), 200);
      expect(find.text(x), findsOneWidget, reason: x);
    }
    await tester.scrollUntilVisible(find.text('ACCOUNT'), -200);
    if (shot != null) {
      await tester.runAsync(() async {
        final b =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final img = await b.toImage(pixelRatio: 2);
        final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
        File(shot).writeAsBytesSync(bytes!.buffer.asUint8List());
      });
    }
  });

  testWidgets('settings: Theme lets you choose light, dark or the phone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(() {
      appThemeMode.value = 'system';
      AppColors.dark = false;
    });
    final api = ApiClient(
      client: MockClient(
        (req) async => http.Response(
          jsonEncode({'success': true, 'data': <dynamic>[], 'meta': {}}),
          200,
          headers: {'content-type': 'application/json'},
        ),
      ),
    );
    final s = Session(api)..me = Me(_me(member: true));
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: SettingsScreen(session: s),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.scrollUntilVisible(find.text('Theme'), 200);
    expect(find.text('Same as phone'), findsOneWidget);
    await tester.tap(find.text('Theme'));
    await tester.pumpAndSettle();
    expect(find.text('Light'), findsOneWidget);
    await tester.tap(find.text('Dark'));
    await tester.pumpAndSettle();
    expect(appThemeMode.value, 'dark');
    expect(find.text('Dark'), findsOneWidget);
  });
}
