import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:abvp_connect/api/api_client.dart';
import 'package:abvp_connect/models.dart';
import 'package:abvp_connect/screens/conference/conference.dart';
import 'package:abvp_connect/state/session.dart';
import 'package:abvp_connect/theme.dart';
import 'package:abvp_connect/widgets/theme_banner.dart';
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

Session _session() {
  final api = ApiClient(
    client: MockClient((req) async {
      final p = req.url.path;
      Object? data = <dynamic>[];
      if (p.endsWith('/conference')) data = null;
      if (p.endsWith('/me/seva')) {
        data = {
          'places': [
            {
              'role_label': 'Ghat Palak',
              'team': {'id': 1, 'name': 'Karyalaya', 'color': '#e8590c'},
            },
          ],
          'chats': [
            {
              'team_id': 1,
              'name': 'Karyalaya',
              'kind': 'ghat',
              'color': '#e8590c',
            },
          ],
        };
      }
      if (p.endsWith('/thought-for-today')) data = null;
      return http.Response(
        jsonEncode({'success': true, 'data': data, 'meta': {}}),
        200,
        headers: {'content-type': 'application/json'},
      );
    }),
  );
  return Session(api)
    ..me = Me({
      'id': 1,
      'name': 'ABVP Conference Lead',
      'mobile': '+919800000000',
      'is_member': true,
      'roles': <dynamic>[],
      'permissions': <String>[],
      'profile': {
        'member_id': 'ABVP-TS-HYD-000001',
        'full_name': 'ABVP Conference Lead',
        'membership_status': 'approved',
        'org_unit': {
          'id': 5,
          'name': 'Hyderabad',
          'label': 'Telangana › Hyderabad',
        },
        'privacy': <String, dynamic>{},
        'links': <dynamic>[],
      },
    });
}

const _theme = {
  'live': true,
  'image_url': 'https://abvpconnect.org/themes/telangana-sunset-skyline.webp',
  'ratio': 617 / 997,
  'garland': true,
  'garland_url': 'https://abvpconnect.org/themes/telangana-lights.webp',
  'title': 'Swagatam to Bhagyanagar',
  'link': '/guide',
  'top': '#a02000',
  'bottom': '#cc3a03',
  'ground': '#1e0600',
};

void main() {
  for (final themed in [false, true]) {
    testWidgets(
      'home header ${themed ? 'with' : 'without'} the occasion theme',
      (tester) async {
        final shot = Platform.environment['SHOT'];
        final art = <String, ui.Image>{};
        await tester.runAsync(() async {
          {
            await _font('Anek', 'assets/fonts/AnekDevanagari.ttf');
            for (final f in ['Mukta-Bold', 'Mukta-SemiBold', 'Mukta-Regular']) {
              await _font('Mukta', 'assets/fonts/$f.ttf');
            }
            await _font(
              'MaterialIcons',
              '/opt/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
            );
          }
          if (shot != null) {
            for (final f in ['telangana-sunset-skyline', 'telangana-lights']) {
              final c = await ui.instantiateImageCodec(
                File('$shot.dir/$f.png').readAsBytesSync(),
              );
              art[f] = (await c.getNextFrame()).image;
            }
          }
        });
        HomeThemeArt.debugImage = (url, fit) {
          final key = art.keys.firstWhere(url.contains, orElse: () => '');
          return key.isEmpty
              ? const SizedBox(height: 10)
              : RawImage(
                  image: art[key],
                  width: double.infinity,
                  height: fit == BoxFit.cover ? double.infinity : null,
                  fit: fit,
                  alignment: Alignment.bottomCenter,
                );
        };
        addTearDown(() => HomeThemeArt.debugImage = null);
        tester.view.physicalSize = const Size(390, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final s = _session();
        if (themed) s.theme = Map<String, dynamic>.from(_theme);
        final key = GlobalKey();
        await tester.pumpWidget(
          MaterialApp(
            theme: buildTheme(),
            home: RepaintBoundary(
              key: key,
              child: Scaffold(body: ConferenceHome(session: s)),
            ),
          ),
        );
        for (var i = 0; i < 12; i++) {
          await tester.pump(const Duration(milliseconds: 250));
        }
        expect(tester.takeException(), isNull);
        expect(find.text('ABVP Conference Lead'), findsOneWidget);
        expect(
          find.text('Swagatam to Bhagyanagar'),
          themed ? findsOneWidget : findsNothing,
        );
        if (shot != null) {
          await tester.runAsync(() async {
            final b =
                key.currentContext!.findRenderObject()!
                    as RenderRepaintBoundary;
            final img = await b.toImage(pixelRatio: 2);
            final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
            File('$shot-${themed ? 'on' : 'off'}.png')
                .writeAsBytesSync(bytes!.buffer.asUint8List());
          });
        }
      },
    );
  }
}
