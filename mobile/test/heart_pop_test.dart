import 'dart:convert';

import 'package:abvp_connect/api/api_client.dart';
import 'package:abvp_connect/screens/feed_screen.dart' show PostCard;
import 'package:abvp_connect/state/session.dart';
import 'package:abvp_connect/theme.dart';
import 'package:abvp_connect/widgets/heart_pop.dart';
import 'package:flutter/material.dart';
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

void main() {
  testWidgets(
    'double-tapping a photo likes the post with a heart, never unlikes',
    (tester) async {
      tester.view.physicalSize = const Size(360, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final haptics = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'HapticFeedback.vibrate') {
            haptics.add(call.arguments as String);
          }
          return null;
        },
      );
      var likes = 0;
      final api = ApiClient(
        client: MockClient((req) async {
          if (req.url.path.endsWith('/like')) likes++;
          return http.Response(
            jsonEncode({
              'success': true,
              'data': {'liked': true, 'likes_count': 1},
              'meta': {},
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      );
      final post = _post()
        ..['photo_urls'] = ['https://example.invalid/a.jpg']
        ..['thumb_urls'] = ['https://example.invalid/a.jpg']
        ..['people'] = <dynamic>[]
        ..['my_tag'] = null
        ..['boosted'] = false;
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
      final photo = find.byType(HeartPop);
      expect(photo, findsOneWidget);

      Future<void> doubleTap() async {
        await tester.tap(photo, warnIfMissed: false);
        await tester.pump(const Duration(milliseconds: 60));
        await tester.tap(photo, warnIfMissed: false);
        // First frame starts the animation; the next one shows the heart.
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));
      }

      await doubleTap();
      // The big heart is showing, the post is liked, and the phone gave a light tap.
      expect(find.byIcon(Icons.favorite_rounded), findsOneWidget);
      expect(find.byIcon(Icons.favorite), findsOneWidget);
      expect(haptics, contains('HapticFeedbackType.lightImpact'));
      await tester.pump(const Duration(seconds: 1));
      expect(find.byIcon(Icons.favorite_rounded), findsNothing);
      expect(likes, 1);

      // A second double-tap shows the heart again but does not unlike.
      await doubleTap();
      await tester.pump(const Duration(seconds: 1));
      expect(likes, 1);
      expect(find.byIcon(Icons.favorite), findsOneWidget);
    },
  );
}
