import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:abvp_connect/api/api_client.dart';
import 'package:abvp_connect/screens/guide/guide_sections.dart';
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

Map<String, dynamic> _s(
  int id,
  String title,
  String from,
  String? to, {
  List<Map<String, String>> speakers = const [],
  String? where,
}) => {
  'id': id,
  'kind': 'session',
  'title': title,
  'subtitle': null,
  'starts_at': from,
  'ends_at': to,
  'speakers': speakers,
  'location': where,
  'color': null,
  'contacts': <dynamic>[],
  'photos': <dynamic>[],
};

void main() {
  testWidgets('sessions: day tabs fit, ticket cards lay out', (tester) async {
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
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final items = [
      _s(
        1,
        'Inaugural session',
        '2027-12-24T03:30:00Z',
        '2027-12-24T06:45:00Z',
        speakers: [
          {
            'name': 'Balakrishna ji',
            'role': 'All India joint organising secretary',
          },
        ],
        where: 'Main hall',
      ),
      _s(
        2,
        'Lunch break',
        '2027-12-24T06:45:00Z',
        '2027-12-24T08:00:00Z',
        where: 'Dining hall 2',
      ),
      _s(3, 'Day 2 session', '2027-12-25T03:30:00Z', null),
      _s(4, 'Day 3 session', '2027-12-26T03:30:00Z', null),
      _s(5, 'Day 4 session', '2027-12-27T03:30:00Z', null),
    ];
    final api = ApiClient(
      client: MockClient(
        (_) async => http.Response(
          jsonEncode({
            'success': true,
            'data': items,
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
          child: GuideSectionScreen(
            session: Session(api),
            event: const {'id': 9},
            kind: 'session',
            title: 'Sessions',
            hindi: 'बैठक',
          ),
        ),
      ),
    );
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    expect(tester.takeException(), isNull);
    expect(find.text('Inaugural session'), findsOneWidget);
    expect(find.textContaining('2 sessions'), findsOneWidget);
    // White time and battery over the coloured header.
    expect(SystemChrome.latestStyle?.statusBarIconBrightness, Brightness.light);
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
