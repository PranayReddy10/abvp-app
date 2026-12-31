import 'dart:convert';

import 'package:abvp_connect/api/api_client.dart';
import 'package:abvp_connect/models.dart';
import 'package:abvp_connect/screens/feed_screen.dart';
import 'package:abvp_connect/screens/notifications_screen.dart';
import 'package:abvp_connect/state/session.dart';
import 'package:abvp_connect/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

Session _session() {
  final api = ApiClient(
    client: MockClient(
      (r) async =>
          http.Response(jsonEncode({'success': true, 'data': []}), 200),
    ),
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
        'vibhags': <dynamic>[],
      },
    });
}

void main() {
  testWidgets(
    'a notification linking to Community opens a full page with a back button',
    (tester) async {
      final session = _session();
      final nav = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: nav,
          theme: buildTheme(),
          home: const Scaffold(body: Text('home')),
        ),
      );
      openNotification(nav.currentState!, session, {
        'link': 'https://abvpconnect.org/community',
      });
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }

      expect(find.byType(FeedScreen), findsOneWidget);
      // Drawn inside its own page (no black background, no yellow underlines).
      expect(
        find.ancestor(
          of: find.byType(FeedScreen),
          matching: find.byType(Scaffold),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: find.byType(FeedScreen),
          matching: find.byType(Scaffold),
        ),
        findsOneWidget,
      );
      expect(find.byTooltip('Back'), findsOneWidget);

      await tester.tap(find.byTooltip('Back'));
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      expect(find.text('home'), findsOneWidget);
    },
  );
}
