import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:abvp_connect/api/api_client.dart';
import 'package:abvp_connect/screens/sangathan_screen.dart';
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

void main() {
  testWidgets('sangathan: kendriya team, your prant, teams; no phone buttons', (
    tester,
  ) async {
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
    tester.view.physicalSize = const Size(400, 1300);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = ApiClient(
      client: MockClient(
        (_) async => http.Response(
          jsonEncode({
            'success': true,
            'data': {
              'term': '2026-27',
              'home': [
                {'id': 2, 'name': 'Telangana', 'type': 'state'},
              ],
              'kendriya': {
                'unit': {'id': 1, 'name': 'Bharat', 'type': 'national'},
                'trail': [
                  {'id': 1, 'name': 'Bharat', 'type': 'national'},
                ],
                'people': [
                  {
                    'name': 'Rajesh Sharma',
                    'username': 'rajesh',
                    'post': 'Rashtriya Adhyaksh',
                  },
                  {
                    'name': 'Anil Verma',
                    'member_id': 'M2',
                    'post': 'Rashtriya Mahamantri',
                  },
                  {
                    'name': 'Suresh Iyer',
                    'username': 'suresh',
                    'post': 'Rashtriya Sangathan Mantri',
                  },
                ],
                'teams': [
                  {
                    'id': 1,
                    'name': 'Social Media',
                    'people': [
                      {
                        'name': 'Kavya Rao',
                        'username': 'kavya',
                        'role': 'head',
                      },
                      {
                        'name': 'Rohit Jain',
                        'username': 'rohit',
                        'role': 'member',
                      },
                    ],
                  },
                ],
                'children': [
                  {
                    'id': 2,
                    'name': 'Telangana',
                    'type': 'state',
                    'people': 12,
                    'has_children': true,
                  },
                ],
              },
            },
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
          child: SangathanScreen(session: Session(api)),
        ),
      ),
    );
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    expect(tester.takeException(), isNull);
    expect(find.text('Rajesh Sharma'), findsOneWidget);
    expect(find.text('Rashtriya Adhyaksh'), findsOneWidget);
    expect(find.text('Team head'), findsOneWidget);
    expect(find.text('Your prant'), findsOneWidget);
    expect(find.byIcon(Icons.call_rounded), findsNothing);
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
