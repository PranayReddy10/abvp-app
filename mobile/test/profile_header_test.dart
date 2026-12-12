import 'dart:convert';

import 'package:abvp_connect/api/api_client.dart';
import 'package:abvp_connect/screens/feed_screen.dart' show MemberProfileScreen;
import 'package:abvp_connect/state/session.dart';
import 'package:abvp_connect/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  testWidgets('profile: username on top, member number under name, '
      'Following on one line', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = ApiClient(
      client: MockClient((req) async {
        final Object data = req.url.path.endsWith('/posts')
            ? <dynamic>[]
            : {
                'member_id': 'ABVP-IN-000007',
                'username': 'sumanth.neriya',
                'full_name': 'SUMANTH NERIYA',
                'verified': false,
                'photo_url': null,
                'org_unit': 'Karnataka Dakshin',
                'bio': null,
                'mobile': '+919000000000',
                'email': null,
                'vibhags': <String>[],
                'responsibilities': <dynamic>[],
                'social': {
                  'posts': 4,
                  'followers': 2,
                  'following': 0,
                  'is_following': true,
                },
              };
        return http.Response(
          jsonEncode({'success': true, 'data': data, 'meta': {}}),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: MemberProfileScreen(
          session: Session(api),
          memberId: 'ABVP-IN-000007',
        ),
      ),
    );
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(tester.takeException(), isNull);
    expect(find.text('sumanth.neriya'), findsOneWidget);
    // One pull-to-refresh spinner, not two.
    expect(find.byType(RefreshIndicator), findsOneWidget);
    expect(find.text('@sumanth.neriya'), findsNothing);
    expect(find.text('ABVP-IN-000007'), findsOneWidget);
    final following = find.text('Following').last;
    // One line: about one line of text tall.
    expect(tester.getSize(following).height, lessThan(30));
  });
}
