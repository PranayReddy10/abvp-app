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

Map<String, dynamic> _p(int id, String name, String role, {String? phone}) => {
  'id': id,
  'kind': 'samiti',
  'title': name,
  'subtitle': role,
  'contacts': [
    if (phone != null) {'name': name, 'role': role, 'phone': phone},
  ],
  'photo_urls': <dynamic>[],
  'photos': <dynamic>[],
};

void main() {
  testWidgets('sanchalan samiti: main team cards lay out', (tester) async {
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
      _p(1, 'Shri Suresh Rao', 'Program Head', phone: '9848012345'),
      _p(2, 'Ravi Kumar', 'Co-Program Head', phone: '9848012346'),
      _p(3, 'Lakshmi Prasanna', 'Co-Program Head'),
      _p(4, 'Venkatesh Goud', 'Office Head', phone: '9848012347'),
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
            kind: 'samiti',
            title: 'Sanchalan Samiti',
            hindi: 'संचालन समिति',
          ),
        ),
      ),
    );
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    expect(tester.takeException(), isNull);
    expect(find.text('Shri Suresh Rao'), findsOneWidget);
    expect(find.text('Program Head'), findsOneWidget);
    expect(find.text('Co-Program Head'), findsNWidgets(2));
    expect(find.byIcon(Icons.call_rounded), findsNWidgets(3));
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
