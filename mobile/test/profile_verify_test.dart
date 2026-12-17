import 'dart:convert';

import 'package:abvp_connect/api/api_client.dart';
import 'package:abvp_connect/models.dart';
import 'package:abvp_connect/screens/edit_profile_screen.dart';
import 'package:abvp_connect/state/session.dart';
import 'package:abvp_connect/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  testWidgets('profile: the mobile code box shows with a Confirm button', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = ApiClient(
      client: MockClient((req) async {
        final data = req.url.path.endsWith('/me/verify/send')
            ? {'to': '+91 93xxx xx690'}
            : <dynamic>[];
        return http.Response(
          jsonEncode({'success': true, 'data': data, 'meta': {}}),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    final s = Session(api)
      ..me = Me({
        'id': 1,
        'name': 'Shyam Kiran',
        'mobile': '+919390650690',
        'email': 'a@b.co',
        'email_verified': true,
        'mobile_verified': false,
        'verify_contacts': true,
        'is_member': true,
        'has_password': true,
        'locale': 'en',
        'profile': {
          'member_id': 'ABVP-IN-000009',
          'username': 'shyam.kiran',
          'full_name': 'Shyam Kiran',
          'org_unit': {'id': 5, 'name': 'Hyderabad', 'label': 'Telangana'},
          'languages': <String>[],
          'skills': <String>[],
          'links': <dynamic>[],
          'privacy': <String, dynamic>{},
          'membership_status': 'approved',
          'social': {'followers': 0, 'following': 0, 'posts': 0},
          'vibhags': <dynamic>[],
          'responsibilities': <dynamic>[],
        },
        'roles': <dynamic>[],
        'permissions': <String>[],
      });
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: EditProfileScreen(session: s),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
    final verify = find.text('Verify');
    expect(verify, findsOneWidget);
    await tester.ensureVisible(verify);
    await tester.tap(verify);
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(tester.takeException(), isNull);
    expect(find.text('Code sent to +91 93xxx xx690'), findsOneWidget);
    expect(find.text('••••••'), findsOneWidget);
    final confirm = find.widgetWithText(FilledButton, 'Confirm');
    expect(confirm, findsOneWidget);
    expect(tester.getSize(confirm).width, greaterThan(80));
  });
}
