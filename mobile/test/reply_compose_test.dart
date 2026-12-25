import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:abvp_connect/api/api_client.dart';
import 'package:abvp_connect/models.dart';
import 'package:abvp_connect/screens/comments_sheet.dart';
import 'package:abvp_connect/screens/feed_screen.dart';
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

Session _session(Map<String, dynamic> post) {
  final api = ApiClient(
    client: MockClient((r) async {
      if (r.method == 'POST' && r.url.path.endsWith('/comments')) {
        return http.Response(
          jsonEncode({
            'success': true,
            'data': {
              'id': 99,
              'body': jsonDecode(r.body)['body'],
              'is_mine': true,
              'at': DateTime.now().toUtc().toIso8601String(),
              'author': {
                'name': 'Pranay Reddy',
                'member_id': 'M9',
                'verified': true,
              },
            },
          }),
          201,
        );
      }
      return http.Response(jsonEncode({'success': true, 'data': post}), 200);
    }),
  );
  return Session(api)
    ..me = Me({
      'id': 9,
      'name': 'Pranay Reddy',
      'roles': <String>[],
      'profile': {
        'full_name': 'Pranay Reddy',
        'membership_status': 'approved',
        'member_id': 'M9',
        'vibhags': <dynamic>[],
      },
    });
}

Map<String, dynamic> _post() => {
  'id': 3,
  'body': 'Rally today',
  'comments': 2,
  'is_mine': false,
  'author': {'name': 'Ravi Kumar', 'member_id': 'M1'},
  'replies': [
    {
      'id': 1,
      'body': 'Count me in for the rally!',
      'is_mine': false,
      'at': DateTime.now()
          .subtract(const Duration(minutes: 30))
          .toUtc()
          .toIso8601String(),
      'author': {'name': 'Lakshmi Devi', 'member_id': 'M2', 'verified': true},
    },
    {
      'id': 2,
      'body':
          'Great work by the unit, see you all at 10 am near the college gate.',
      'is_mine': true,
      'at': DateTime.now()
          .subtract(const Duration(minutes: 30))
          .toUtc()
          .toIso8601String(),
      'author': {'name': 'Pranay Reddy', 'member_id': 'M9'},
    },
  ],
};

Future<void> _shot(WidgetTester tester, GlobalKey key, String? shot) async {
  if (shot != null) {
    await tester.runAsync(() async {
      final b =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final img = await b.toImage(pixelRatio: 2);
      final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
      File(shot).writeAsBytesSync(bytes!.buffer.asUint8List());
    });
  }
}

void main() {
  testWidgets('comments sheet: lists replies and posts a new one', (
    tester,
  ) async {
    final shot = Platform.environment['SHOT'];
    if (shot != null) {
      await tester.runAsync(() async {
        await _font('Mukta', 'assets/fonts/Mukta-Bold.ttf');
        await _font('Mukta', 'assets/fonts/Mukta-SemiBold.ttf');
        await _font('Mukta', 'assets/fonts/Mukta-Regular.ttf');
        await _font('Anek', 'assets/fonts/AnekDevanagari.ttf');
        await _font(
          'MaterialIcons',
          '/opt/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
        );
      });
    }
    tester.view.physicalSize = const Size(400, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final s = _session(_post());
    final key = GlobalKey();
    var count = 0;
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          theme: buildTheme(),
          home: Builder(
            builder: (ctx) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () =>
                      openComments(ctx, s, 3, onCount: (n) => count = n),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(tester.takeException(), isNull);
    expect(
      find.textContaining('Lakshmi Devi', findRichText: true),
      findsWidgets,
    );
    await tester.enterText(find.byType(TextField), 'Jai ho');
    await tester.pump();
    await tester.tap(find.text('Post'));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(count, 3);
    expect(find.textContaining('Jai ho', findRichText: true), findsWidgets);
    await _shot(tester, key, Platform.environment['SHOT']);
  });

  testWidgets('new post screen lays out', (tester) async {
    final shot = Platform.environment['SHOT2'];
    if (shot != null) {
      await tester.runAsync(() async {
        await _font('Mukta', 'assets/fonts/Mukta-Bold.ttf');
        await _font('Mukta', 'assets/fonts/Mukta-SemiBold.ttf');
        await _font('Mukta', 'assets/fonts/Mukta-Regular.ttf');
        await _font('Anek', 'assets/fonts/AnekDevanagari.ttf');
        await _font(
          'MaterialIcons',
          '/opt/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
        );
      });
    }
    tester.view.physicalSize = const Size(400, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final s = _session(_post());
    final key = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: RepaintBoundary(
          key: key,
          child: ComposeScreen(session: s),
        ),
      ),
    );
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(tester.takeException(), isNull);
    expect(find.text('New post'), findsOneWidget);
    expect(find.text('Everyone'), findsOneWidget);
    await tester.enterText(
      find.byType(TextField).first,
      'Membership drive at Osmania University today #ABVP',
    );
    await tester.pump(const Duration(milliseconds: 200));
    await _shot(tester, key, shot);
  });
}
