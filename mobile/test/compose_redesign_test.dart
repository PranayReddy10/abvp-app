import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:abvp_connect/api/api_client.dart';
import 'package:abvp_connect/models.dart';
import 'package:abvp_connect/screens/feed_screen.dart';
import 'package:abvp_connect/state/session.dart';
import 'package:abvp_connect/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image_picker/image_picker.dart';

/// A 1×1 orange PNG.
final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8DwHwAFBQIAX8jx0gAAAABJRU5ErkJggg==',
);

Future<void> _font(String family, String file) async {
  final l = FontLoader(family)
    ..addFont(Future.value(ByteData.view(File(file).readAsBytesSync().buffer)));
  await l.load();
}

Session _session() {
  final api = ApiClient(
    client: MockClient((r) async {
      if (r.url.path.endsWith('/feed/trending')) {
        return http.Response(
          jsonEncode({
            'success': true,
            'data': [
              {'tag': 'ABVP', 'posts': 9},
              {'tag': 'SevaSaptah', 'posts': 5},
              {'tag': 'StudentPower', 'posts': 3},
            ],
          }),
          200,
        );
      }
      return http.Response(jsonEncode({'success': true, 'data': []}), 200);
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
        'org_unit_id': 4,
        'vibhags': <dynamic>[],
      },
    });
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

void main() {
  Future<void> fonts() async {
    await _font('Mukta', 'assets/fonts/Mukta-Bold.ttf');
    await _font('Mukta', 'assets/fonts/Mukta-SemiBold.ttf');
    await _font('Mukta', 'assets/fonts/Mukta-Regular.ttf');
    await _font('Anek', 'assets/fonts/AnekDevanagari.ttf');
    await _font(
      'MaterialIcons',
      '/opt/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    );
  }

  for (final withPhotos in [false, true]) {
    testWidgets('new post screen ${withPhotos ? 'with photos' : 'empty'}', (
      tester,
    ) async {
      final shot = Platform.environment['SHOT'];
      if (shot != null) await tester.runAsync(fonts);
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final dir = Platform.environment['SHOT_IMG'];
      final photos = withPhotos
          ? (dir != null
                ? [
                    XFile('$dir/stage.jpg'),
                    XFile('$dir/youth.jpg'),
                    XFile('$dir/flag.jpg'),
                  ]
                : [
                    XFile.fromData(_png, name: 'a.png'),
                    XFile.fromData(_png, name: 'b.png'),
                  ])
          : null;
      final key = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: MaterialApp(
            theme: buildTheme(),
            debugShowCheckedModeBanner: false,
            home: ComposeScreen(session: _session(), photos: photos),
          ),
        ),
      );
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(
          () => Future.delayed(const Duration(milliseconds: 300)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }

      expect(find.text('Share post'), findsOneWidget);
      expect(find.text('Write a caption…'), findsOneWidget);
      expect(find.text('#ABVP'), findsOneWidget);
      expect(find.text('Tag people'), findsOneWidget);
      expect(find.text('Everyone'), findsOneWidget);
      if (withPhotos) {
        expect(find.text('Reorder'), findsOneWidget);
        expect(find.textContaining('1/'), findsWidgets);
      } else {
        expect(find.text('Add photos or a video'), findsOneWidget);
      }

      // Tapping a trending hashtag adds it to the caption, once.
      await tester.tap(find.text('#ABVP'));
      await tester.pump();
      await tester.tap(find.text('#ABVP'));
      await tester.pump();
      final field = tester.widget<TextField>(find.byType(TextField).first);
      expect(field.controller!.text, '#ABVP ');
      if (withPhotos) {
        await tester.enterText(
          find.byType(TextField).first,
          'Incredible energy at the Prant Abhyas Varg! 🔥 #ABVP ',
        );
        await tester.pump();
      }
      for (var i = 0; i < 4; i++) {
        await tester.runAsync(
          () => Future.delayed(const Duration(milliseconds: 300)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
      await _shot(tester, key, shot == null ? null : '$shot-$withPhotos.png');
    });
  }
}
