import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:abvp_connect/api/api_client.dart';
import 'package:abvp_connect/screens/feed_screen.dart' show PostCard;
import 'package:abvp_connect/state/session.dart';
import 'package:abvp_connect/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

Map<String, dynamic> _post() => {
  'id': 7,
  'author': {
    'name': 'Ravi Kumar',
    'member_id': 'ABVP-IN-000001',
    'username': 'ravi',
    'verified': false,
    'place': 'Hyderabad',
    'photo_url': null,
  },
  'body': 'Rally day',
  'audience': 'members',
  'audience_label': 'All members',
  'photo_urls': <dynamic>[],
  'thumb_urls': <dynamic>[],
  'videos': <dynamic>[],
  'share_url': 'https://abvpconnect.org/community/post/7',
  'views': 0,
  'likes': 0,
  'comments': 0,
  'reposts': 0,
  'liked': false,
  'reposted': false,
  'is_mine': false,
  'following_author': false,
  'people': [
    {'member_id': 'ABVP-IN-000002', 'username': 'sita', 'name': 'Sita Devi'},
    {'member_id': 'ABVP-IN-000003', 'username': 'arjun', 'name': 'Arjun'},
  ],
  'my_tag': 'pending',
  'boosted': true,
  'hidden': false,
  'pending': false,
  'status': 'live',
  'status_reason': null,
  'at': DateTime.now().toIso8601String(),
  'repost_of': null,
};

Future<void> _font(String family, String file) async {
  final l = FontLoader(family)
    ..addFont(Future.value(ByteData.view(File(file).readAsBytesSync().buffer)));
  await l.load();
}

void main() {
  testWidgets('a post shows who is tagged and asks me to approve my tag', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final calls = <String>[];
    final api = ApiClient(
      client: MockClient((req) async {
        calls.add('${req.method} ${req.url.path}');
        return http.Response(
          jsonEncode({
            'success': true,
            'data': {'my_tag': 'approved'},
            'meta': {},
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );
    final shot = Platform.environment['SHOT'];
    if (shot != null) {
      await _font('Anek', 'assets/fonts/AnekDevanagari.ttf');
      for (final f in ['Mukta-Regular', 'Mukta-SemiBold', 'Mukta-Bold']) {
        await _font('Mukta', 'assets/fonts/$f.ttf');
      }
    }
    final key = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: RepaintBoundary(
              key: key,
              child: PostCard(session: Session(api), post: _post()),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Boosted'), findsOneWidget);
    expect(
      find.text('Ravi Kumar with Sita Devi and Arjun', findRichText: true),
      findsOneWidget,
    );
    expect(find.textContaining('tagged you'), findsOneWidget);
    if (shot != null) {
      await tester.runAsync(() async {
        final b =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final img = await b.toImage(pixelRatio: 2);
        final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
        File(shot).writeAsBytesSync(bytes!.buffer.asUint8List());
      });
    }
    await tester.tap(find.text('Approve'));
    await tester.pump();
    await tester.pump();
    expect(calls, contains('POST /api/v1/posts/7/tag'));
    expect(find.textContaining('tagged you'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('three or more tagged people read "and N others"', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = ApiClient(
      client: MockClient((_) async => http.Response('', 404)),
    );
    final post = _post()
      ..['my_tag'] = null
      ..['people'] = [
        {
          'member_id': 'ABVP-IN-000002',
          'username': 'sita',
          'name': 'Sita Devi',
        },
        {'member_id': 'ABVP-IN-000003', 'username': 'arjun', 'name': 'Arjun'},
        {'member_id': 'ABVP-IN-000004', 'username': 'meena', 'name': 'Meena'},
      ];
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: PostCard(session: Session(api), post: post),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(
      find.text('Ravi Kumar with Sita Devi and 2 others', findRichText: true),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}
