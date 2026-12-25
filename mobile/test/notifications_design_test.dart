import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:abvp_connect/api/api_client.dart';
import 'package:abvp_connect/screens/notifications_screen.dart';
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

String _ago(Duration d) => DateTime.now().subtract(d).toUtc().toIso8601String();

void main() {
  testWidgets('notifications: grouped, filtered list lays out', (tester) async {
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
    tester.view.physicalSize = const Size(400, 1500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final rows = [
      {
        'id': 1,
        'type': 'new_follower',
        'title': 'Ravi Kumar started following you',
        'body': null,
        'data': {'member_id': 'M1'},
        'is_read': false,
        'at': _ago(const Duration(minutes: 5)),
        'actor': {'name': 'Ravi Kumar', 'photo_url': null},
      },
      {
        'id': 2,
        'type': 'post_comment',
        'title': 'Lakshmi replied to your post',
        'body': 'Count me in for the rally!',
        'data': {'post_id': 3},
        'is_read': false,
        'at': _ago(const Duration(hours: 1)),
        'actor': {'name': 'Lakshmi', 'photo_url': null},
      },
      {
        'id': 3,
        'type': 'broadcast',
        'title': 'Day 1 highlights are up',
        'body': 'See the photos from the inaugural session.',
        'data': {'broadcast_id': 1},
        'is_read': true,
        'at': _ago(const Duration(hours: 3)),
      },
      {
        'id': 4,
        'type': 'meeting_invite',
        'title': 'Prant baithak on Sunday',
        'body': '10 am at the karyalay',
        'data': {},
        'is_read': true,
        'at': _ago(const Duration(days: 1, hours: 2)),
      },
      {
        'id': 5,
        'type': 'stay_allocated',
        'title': 'Your room is ready',
        'body': 'Hostel B, room 204',
        'data': {},
        'is_read': true,
        'at': _ago(const Duration(days: 3)),
      },
      {
        'id': 6,
        'type': 'security_new_sign_in',
        'title': 'New sign-in on Android',
        'body': null,
        'data': {},
        'is_read': true,
        'at': _ago(const Duration(days: 12)),
      },
    ];
    final api = ApiClient(
      client: MockClient(
        (_) async => http.Response(
          jsonEncode({
            'success': true,
            'data': rows,
            'meta': <String, dynamic>{},
          }),
          200,
        ),
      ),
    );
    final key = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: RepaintBoundary(
          key: key,
          child: NotificationsScreen(session: Session(api)),
        ),
      ),
    );
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    expect(tester.takeException(), isNull);
    expect(find.text('Ravi Kumar started following you'), findsOneWidget);
    expect(find.text('New'), findsOneWidget);
    expect(find.text('Yesterday'), findsOneWidget);
    await tester.tap(find.text('Events'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Lakshmi replied to your post'), findsNothing);
    expect(find.text('Your room is ready'), findsOneWidget);
    await tester.tap(find.textContaining('All'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 400));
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
}
