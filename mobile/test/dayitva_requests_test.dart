import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:abvp_connect/api/api_client.dart';
import 'package:abvp_connect/screens/dayitva_requests_screen.dart';
import 'package:abvp_connect/state/session.dart';
import 'package:abvp_connect/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

Future<void> _fonts() async {
  for (final f in ['Bold', 'SemiBold', 'Regular']) {
    final l = FontLoader('Mukta')
      ..addFont(
        Future.value(
          ByteData.view(
            File('assets/fonts/Mukta-$f.ttf').readAsBytesSync().buffer,
          ),
        ),
      );
    await l.load();
  }
  final m = FontLoader('MaterialIcons')
    ..addFont(
      Future.value(
        ByteData.view(
          File(
            '/opt/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
          ).readAsBytesSync().buffer,
        ),
      ),
    );
  await m.load();
}

Future<void> _shot(WidgetTester tester, GlobalKey key, String? path) async {
  if (path == null) return;
  await tester.runAsync(() async {
    final b = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final img = await b.toImage(pixelRatio: 2);
    final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
    File(path).writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

ApiClient _api(List<http.Request> sent) => ApiClient(
  client: MockClient((req) async {
    sent.add(req);
    final p = req.url.path;
    Object data = <dynamic>[];
    if (p.endsWith('/sangathan/requests') && req.method == 'GET') {
      data = [
        {
          'id': 3,
          'kind': 'add',
          'status': 'pending',
          'summary': 'Vibhag Sanyojak · LB Nagar',
          'for_self': true,
          'note': 'Missed in the list',
        },
        {
          'id': 2,
          'kind': 'add',
          'status': 'approved',
          'summary': 'Prant Mantri · Telangana',
          'for_self': false,
          'person': {'name': 'Anusha Rao'},
          'admin_note': 'Added',
        },
        {
          'id': 1,
          'kind': 'correction',
          'status': 'rejected',
          'note': 'My name is spelt wrong',
          'for_self': true,
          'admin_note': 'Please edit your name in your profile',
        },
      ];
    } else if (p.endsWith('/org/units')) {
      data = [
        {'id': 2, 'name': 'Telangana', 'type': 'state', 'children_count': 3},
      ];
    } else if (p.endsWith('/request-options')) {
      data = {
        'kendriya_id': 1,
        'level': 'state',
        'posts': [
          {'id': 10, 'name': 'Prant Mantri'},
        ],
        'teams': [
          {'id': 1, 'name': 'Social Media'},
        ],
      };
    }
    return http.Response(
      jsonEncode({'success': true, 'data': data, 'meta': <String, dynamic>{}}),
      200,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
  }),
);

void main() {
  testWidgets('my requests show status and admin reply', (tester) async {
    final shot = Platform.environment['SHOT'];
    if (shot != null) await tester.runAsync(_fonts);
    tester.view.physicalSize = const Size(400, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final key = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: RepaintBoundary(
          key: key,
          child: DayitvaRequestsScreen(session: Session(_api([]))),
        ),
      ),
    );
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(tester.takeException(), isNull);
    expect(find.text('Waiting'), findsOneWidget);
    expect(find.text('Approved'), findsOneWidget);
    expect(find.text('Not approved'), findsOneWidget);
    expect(
      find.text('Admin: Please edit your name in your profile'),
      findsOneWidget,
    );
    await _shot(tester, key, shot == null ? null : '${shot}_list.png');
  });

  testWidgets('new request: add a prant post sends the right fields', (
    tester,
  ) async {
    final shot = Platform.environment['SHOT'];
    if (shot != null) await tester.runAsync(_fonts);
    tester.view.physicalSize = const Size(400, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final sent = <http.Request>[];
    final key = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: RepaintBoundary(
          key: key,
          child: NewDayitvaRequestScreen(session: Session(_api(sent))),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Choose prant').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Telangana').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choose dayitva').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Prant Mantri').last);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await _shot(tester, key, shot == null ? null : '${shot}_form.png');
    await tester.tap(find.text('Send request'));
    await tester.pump(const Duration(milliseconds: 300));
    final post = sent.lastWhere((r) => r.method == 'POST');
    final body = jsonDecode(post.body) as Map;
    expect(body['kind'], 'add');
    expect(body['org_unit_id'], 2);
    expect(body['post_id'], 10);
  });
}
