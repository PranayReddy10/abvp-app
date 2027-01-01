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
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

final _post = <String, dynamic>{
  'id': 7,
  'author': {
    'name': 'ABVP Connect',
    'member_id': 'M9',
    'username': 'abvpconnect',
    'verified': true,
    'place': 'Bharat',
    'photo_url': null,
  },
  'body': '#abvp',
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
  'is_mine': true,
  'following_author': false,
  'people': <dynamic>[],
  'boosted': false,
  'hidden': false,
  'pending': false,
  'status': 'live',
  'status_reason': null,
  'at': DateTime.now().toIso8601String(),
  'repost_of': null,
  'replies': <dynamic>[],
};

Session _session() =>
    Session(
        ApiClient(
          client: MockClient(
            (r) async => http.Response(
              jsonEncode({
                'success': true,
                'data': r.url.path.endsWith('/posts/7') ? _post : <dynamic>[],
              }),
              200,
            ),
          ),
        ),
      )
      ..me = Me({
        'id': 9,
        'name': 'ABVP Connect',
        'roles': <String>[],
        'profile': {
          'full_name': 'ABVP Connect',
          'membership_status': 'approved',
          'member_id': 'M9',
          'vibhags': <dynamic>[],
        },
      });

Future<void> _wait(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.runAsync(
      () => Future.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  testWidgets('edit text sheet sits above the keyboard on the post screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          theme: buildTheme(),
          home: PostScreen(session: _session(), id: 7),
        ),
      ),
    );
    await _wait(tester);
    await tester.tap(find.byIcon(Icons.more_horiz).first);
    await _wait(tester);
    await tester.tap(find.text('Edit text'));
    await _wait(tester);
    // The keyboard comes up (iPhone keyboard ≈ 336 pt).
    tester.view.viewInsets = const FakeViewPadding(bottom: 336 * 3);
    await _wait(tester);

    final field = find.descendant(
      of: find.byType(BottomSheet),
      matching: find.byType(TextField),
    );
    expect(field, findsOneWidget);
    final box = tester.getRect(field);
    final save = tester.getRect(find.text('Save'));
    final shot = Platform.environment['SHOT'];
    if (shot != null) {
      await tester.runAsync(() async {
        final b =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final img = await b.toImage(pixelRatio: 1);
        final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
        File(shot).writeAsBytesSync(bytes!.buffer.asUint8List());
      });
    }
    // Both the text box and Save must be above the keyboard (844 − 336 = 508).
    expect(box.bottom, lessThanOrEqualTo(508));
    expect(save.bottom, lessThanOrEqualTo(508));
  });
}
