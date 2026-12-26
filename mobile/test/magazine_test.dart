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

Map<String, dynamic> _p(int id, String title, String day, String body) => {
  'id': id,
  'kind': 'magazine',
  'title': title,
  'subtitle': null,
  'description': body,
  'starts_at': '${day}T03:30:00Z',
  'contacts': <dynamic>[],
  'photo_urls': <dynamic>[],
  'photos': <dynamic>[],
};

void main() {
  testWidgets('chhatra shakti: latest article and earlier list lay out', (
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
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final items = [
      _p(
        3,
        'Day 3: Shobha Yatra fills the streets of Bhagyanagar',
        '2026-12-26',
        'Thousands of students walked through the old city carrying the national flag. The yatra began at Charminar and ended at the venue with a public meeting.',
      ),
      _p(
        2,
        'Day 2: Resolutions on education and the youth',
        '2026-12-25',
        'Delegates discussed the new education policy.',
      ),
      _p(
        1,
        'Day 1: 72nd National Conference inaugurated',
        '2026-12-24',
        'The conference began with Vande Mataram.',
      ),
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
            kind: 'magazine',
            title: 'Chhatra Shakti',
            hindi: 'छात्रशक्ति',
          ),
        ),
      ),
    );
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    expect(tester.takeException(), isNull);
    expect(
      find.text('Day 3: Shobha Yatra fills the streets of Bhagyanagar'),
      findsOneWidget,
    );
    expect(find.text('Latest'), findsOneWidget);
    expect(find.text('Earlier articles'), findsOneWidget);
    if (shot != null) {
      await tester.runAsync(() async {
        final b =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final img = await b.toImage(pixelRatio: 2);
        final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
        File(shot).writeAsBytesSync(bytes!.buffer.asUint8List());
      });
    }
    await tester.tap(
      find.text('Day 2: Resolutions on education and the youth'),
    );
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(ArticleScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
