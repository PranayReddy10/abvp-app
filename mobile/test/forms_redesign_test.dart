import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:abvp_connect/api/api_client.dart';
import 'package:abvp_connect/models.dart';
import 'package:abvp_connect/screens/complete_profile_screen.dart';
import 'package:abvp_connect/screens/edit_profile_screen.dart';
import 'package:abvp_connect/screens/journey_screen.dart';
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

Map<String, dynamic> _me({Map<String, dynamic>? journey}) => {
  'id': 1,
  'name': 'Shyam Kiran',
  'mobile': '+919390650690',
  'email': 'shyam@example.com',
  'email_verified': true,
  'mobile_verified': false,
  'verify_contacts': true,
  'gender': 'male',
  'is_member': true,
  'has_password': true,
  'locale': 'en',
  'missing': ['area'],
  'profile': {
    'member_id': 'ABVP-IN-000009',
    'username': 'shyam.kiran',
    'full_name': 'Shyam Kiran',
    'gender': 'male',
    'org_unit': null,
    'languages': ['Telugu', 'Hindi'],
    'skills': ['Public speaking'],
    'links': <dynamic>[],
    'privacy': <String, dynamic>{},
    'membership_status': 'approved',
    'social': {'followers': 0, 'following': 0, 'posts': 0},
    'vibhags': <dynamic>[],
    'responsibilities': <dynamic>[],
    'journey': journey,
    'journey_summary': journey == null
        ? null
        : 'Former karyakarta · joined 2008 · Prant Sah Mantri (2014–2016)',
  },
  'roles': <dynamic>[],
  'permissions': <String>[],
};

final _states = [
  for (final (i, n) in [
    'Andhra Pradesh',
    'Assam',
    'Bihar',
    'Delhi',
    'Gujarat',
    'Karnataka',
    'Kerala',
    'Maharashtra',
    'Tamil Nadu',
    'Telangana',
    'Uttar Pradesh',
  ].indexed)
    {'id': i + 1, 'name': n},
];

Session _session(Map<String, dynamic> me) {
  final api = ApiClient(
    client: MockClient((req) async {
      final path = req.url.path;
      final Object data = path.endsWith('/org/units')
          ? (req.url.queryParameters['parent_id'] == null
                ? _states
                : [
                    {'id': 101, 'name': 'Bhagyanagar', 'type': 'vibhag'},
                    {'id': 102, 'name': 'Warangal', 'type': 'vibhag'},
                  ])
          : <dynamic>[];
      return http.Response(
        jsonEncode({'success': true, 'data': data, 'meta': {}}),
        200,
        headers: {'content-type': 'application/json'},
      );
    }),
  );
  return Session(api)..me = Me(me);
}

Future<void> _shot(WidgetTester tester, GlobalKey key, String name) async {
  final dir = Platform.environment['SHOT'];
  if (dir == null) return;
  await tester.runAsync(() async {
    final b = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final img = await b.toImage(pixelRatio: 2);
    final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
    File('$dir/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

Future<void> _pump(
  WidgetTester tester,
  GlobalKey key,
  Widget screen, {
  double height = 2600,
}) async {
  if (Platform.environment['SHOT'] != null) {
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
  tester.view.physicalSize = Size(360, height);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    RepaintBoundary(
      key: key,
      child: MaterialApp(theme: buildTheme(), home: screen),
    ),
  );
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

void main() {
  testWidgets(
    'complete profile: cards, gender pills and a searchable state list',
    (tester) async {
      final key = GlobalKey();
      await _pump(
        tester,
        key,
        CompleteProfileScreen(session: _session(_me())),
        height: 1400,
      );
      expect(tester.takeException(), isNull);
      expect(find.text('About you'), findsOneWidget);
      expect(find.text('Male'), findsOneWidget);
      await _shot(tester, key, 'complete');

      await tester.tap(find.text('Choose your prant'));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('Search prants'), findsOneWidget);
      await tester.enterText(find.byType(TextField).last, 'tel');
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('Telangana'), findsOneWidget);
      expect(find.text('Assam'), findsNothing);
      await _shot(tester, key, 'state_sheet');
      await tester.tap(find.text('Telangana'));
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(tester.takeException(), isNull);
      expect(find.text('Telangana'), findsOneWidget);
      expect(find.text('Choose your vibhag'), findsOneWidget);
    },
  );

  testWidgets('edit profile: all sections fit a small phone', (tester) async {
    final key = GlobalKey();
    await _pump(
      tester,
      key,
      EditProfileScreen(
        session: _session(
          _me(
            journey: {
              'status': 'former',
              'joined_year': 2008,
              'roles': <dynamic>[],
              'can_help': <dynamic>[],
            },
          ),
        ),
      ),
      height: 3400,
    );
    expect(tester.takeException(), isNull);
    for (final x in [
      'Basic details',
      'Contact',
      'Your area',
      'Study and work',
      'About you',
      'My ABVP journey',
      'Social links',
      'Privacy',
    ]) {
      expect(find.text(x), findsOneWidget, reason: x);
    }
    expect(find.text('ABVP-IN-000009'), findsOneWidget);
    await _shot(tester, key, 'edit_profile');
  });

  testWidgets('journey: status, years and responsibilities', (tester) async {
    final key = GlobalKey();
    await _pump(
      tester,
      key,
      JourneyScreen(
        session: _session(
          _me(
            journey: {
              'status': 'former',
              'joined_year': 2008,
              'joined_place': 'Osmania University',
              'roles': [
                {
                  'title': 'Prant Sah Mantri',
                  'level': 'prant',
                  'place': 'Telangana',
                  'from': 2014,
                  'to': 2016,
                },
              ],
              'now_doing': 'job',
              'now_details': 'Software engineer',
              'now_city': 'Bengaluru',
              'can_help': ['mentor', 'speak'],
            },
          ),
        ),
      ),
      height: 2800,
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Prant Sah Mantri'), findsOneWidget);
    expect(find.text('Former karyakarta'), findsOneWidget);
    await tester.tap(find.text('Add another'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.takeException(), isNull);
    expect(find.text('Responsibility'), findsWidgets);
    await _shot(tester, key, 'journey');
  });
}
