import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:abvp_connect/api/api_client.dart';
import 'package:abvp_connect/screens/search_screen.dart';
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
  testWidgets('search shows recent posts small before typing, results after', (
    tester,
  ) async {
    final shot = Platform.environment['SHOT'];
    await tester.runAsync(() async {
      for (final f in ['Mukta-Bold', 'Mukta-SemiBold', 'Mukta-Regular']) {
        await _font('Mukta', 'assets/fonts/$f.ttf');
      }
      await _font(
        'MaterialIcons',
        '/opt/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
      );
    });
    tester.view.physicalSize = const Size(390, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = ApiClient(
      client: MockClient((req) async {
        Object? data = <dynamic>[];
        if (req.url.path.endsWith('/feed')) {
          data = [
            for (var i = 1; i <= 7; i++)
              {
                'id': i,
                'body':
                    'Post number $i from the unit: tree plantation and a seminar on campus.',
                'photo_urls': <String>[],
                'videos': i == 3
                    ? [
                        {'path': 'x'},
                      ]
                    : <dynamic>[],
              },
          ];
        }
        if (req.url.path.endsWith('/search')) {
          data = {
            'members': [
              {
                'name': 'Ravi Kumar',
                'member_id': 'ABVP-TS-000001',
                'place': 'Hyderabad',
              },
            ],
            'posts': <dynamic>[],
          };
        }
        return http.Response(
          jsonEncode({'success': true, 'data': data, 'meta': {}}),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          theme: buildTheme(),
          home: SearchScreen(session: Session(api)),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));
    expect(tester.takeException(), isNull);
    expect(find.text('Explore'), findsOneWidget);
    expect(find.textContaining('Post number 1'), findsOneWidget);
    if (shot != null) {
      await tester.runAsync(() async {
        final b =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final img = await b.toImage(pixelRatio: 2);
        final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
        File(shot).writeAsBytesSync(bytes!.buffer.asUint8List());
      });
    }
    await tester.enterText(find.byType(TextField), 'ravi');
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Explore'), findsNothing);
    expect(find.text('Ravi Kumar'), findsOneWidget);
  });

  test('Explore opens the tapped post, then related ones, then the rest', () {
    Map<String, dynamic> p(int id, String body, [String who = 'A']) => {
      'id': id,
      'body': body,
      'author': {'member_id': who},
    };
    final posts = [
      p(1, 'Seminar today', 'B'),
      p(2, 'Rally #abvp #Telangana', 'C'),
      p(3, 'Tree plantation', 'D'),
      p(4, 'Another #telangana day', 'E'),
      p(5, 'Hello', 'C'),
    ];
    final ids = ExplorePostsScreen.ordered(
      posts,
      1,
    ).map((x) => x['id']).toList();
    expect(ids, [2, 4, 5, 1, 3]);
  });
}
