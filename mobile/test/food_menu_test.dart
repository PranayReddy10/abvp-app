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

Map<String, dynamic> _meal(
  String name,
  int day,
  int h,
  int m,
  List<String> menu,
) {
  // India time → UTC.
  final s = DateTime.utc(
    2027,
    1,
    10 + day,
    h,
    m,
  ).subtract(const Duration(hours: 5, minutes: 30));
  return {
    'id': day * 10 + h,
    'name': name,
    'starts_at': s.toIso8601String(),
    'ends_at': s.add(const Duration(hours: 2)).toIso8601String(),
    'place': 'Annapurna Hall',
    'menu': menu,
  };
}

void main() {
  testWidgets('food: day-by-day menu lays out', (tester) async {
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
    final items = [
      {
        'id': 1,
        'kind': 'food',
        'title': 'Annapurna Hall',
        'photo_urls': <dynamic>[],
        'photos': <dynamic>[],
        'contacts': <dynamic>[],
        'meals': <dynamic>[],
        'tags': <dynamic>[],
      },
    ];
    final menu = [
      _meal('Day 1 Breakfast', 0, 7, 30, [
        'Idli',
        'Sambar',
        'Coconut chutney',
        'Tea',
      ]),
      _meal('Day 1 Lunch', 0, 12, 30, [
        'Rice',
        'Dal',
        'Bagara baingan',
        'Curd',
        'Papad',
        'Sweet',
      ]),
      _meal('Day 1 Evening snacks', 0, 16, 30, ['Mirchi bajji', 'Tea']),
      _meal('Day 1 Dinner', 0, 19, 30, []),
      _meal('Day 2 Breakfast', 1, 7, 30, ['Upma', 'Coffee']),
    ];
    final api = ApiClient(
      client: MockClient(
        (_) async => http.Response(
          jsonEncode({
            'success': true,
            'data': items,
            'meta': {'menu': menu},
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
            kind: 'food',
            title: 'Food',
            hindi: 'भोजन',
          ),
        ),
      ),
    );
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    expect(tester.takeException(), isNull);
    expect(find.text('Day 1 Breakfast'), findsOneWidget);
    expect(find.text('Bagara baingan'), findsOneWidget);
    expect(find.text('Menu will be shared soon'), findsOneWidget);
    // Day 2 is a tap away.
    expect(find.text('Upma'), findsNothing);
    await tester.tap(find.text('Mon 11 Jan'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Upma'), findsOneWidget);
    await tester.tap(find.text('Sun 10 Jan'));
    await tester.pump(const Duration(milliseconds: 400));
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
