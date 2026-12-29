import 'dart:convert';

import 'package:abvp_connect/api/api_client.dart';
import 'package:abvp_connect/screens/feed_screen.dart';
import 'package:abvp_connect/state/session.dart';
import 'package:abvp_connect/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

Map<String, dynamic> _post(int id, String body) => {
  'id': id,
  'author': {
    'name': 'Ravi Kumar',
    'member_id': 'ABVP-IN-000001',
    'username': 'ravi',
    'verified': false,
    'place': 'Hyderabad',
    'photo_url': null,
  },
  'body': body,
  'audience': 'members',
  'audience_label': 'All members',
  'photo_urls': <dynamic>[],
  'thumb_urls': <dynamic>[],
  'videos': <dynamic>[],
  'share_url': 'https://abvpconnect.org/community/post/$id',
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

void main() {
  testWidgets('with ads on, an ad page comes between posts', (tester) async {
    tester.view.physicalSize = const Size(390, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final bodies = {
      1: 'First post #abvp',
      2: 'Second post #abvp',
      3: 'Third post',
    };
    final api = ApiClient(
      client: MockClient((req) async {
        final path = req.url.path;
        Object? data = <dynamic>[];
        final m = RegExp(r'/posts/(\d+)$').firstMatch(path);
        if (m != null) {
          final id = int.parse(m.group(1)!);
          data = {..._post(id, bodies[id]!), 'replies': <dynamic>[]};
        } else if (path.endsWith('/ads')) {
          data = {
            'enabled': true,
            'feed_every': 1,
            'reels_every': 4,
            'ads': <dynamic>[],
          };
        } else if (path.endsWith('/feed')) {
          data = [
            for (final id in [3, 2, 1]) _post(id, bodies[id]!),
          ];
        }
        return http.Response(
          jsonEncode({'success': true, 'data': data}),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: PostScreen(session: Session(api), id: 1),
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.textContaining('First post'), findsOneWidget);
    expect(find.textContaining('Next post'), findsOneWidget);

    // Drag up past the end: the related post (same #abvp) comes next, full screen.
    for (var k = 0; k < 4; k++) {
      await tester.drag(find.byType(ListView).first, const Offset(0, -500));
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.text('Sponsored'), findsOneWidget);
    await tester.tap(find.text('Next post'));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.textContaining('Second post'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
