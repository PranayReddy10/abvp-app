import 'dart:convert';

import 'package:abvp_connect/api/api_client.dart';
import 'package:abvp_connect/screens/promote/new_promotion_screen.dart';
import 'package:abvp_connect/screens/promote/promotions_screen.dart';
import 'package:abvp_connect/state/session.dart';
import 'package:abvp_connect/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

Map<String, dynamic> _kind(String k, String label, int cpm, int min) => {
  'key': k,
  'label': label,
  'about': 'About $label',
  'enabled': true,
  'cpm': cpm,
  'min_per_day': min,
};

final _options = {
  'enabled': true,
  'payments_ready': false,
  'mode': 'sandbox',
  'max_days': 30,
  'kinds': [
    _kind('post', 'Boost a post or reel', 50, 50),
    _kind('profile', 'Boost your profile', 50, 50),
    _kind('tag', 'Profile tag', 0, 20),
    _kind('business', 'Business promotion', 80, 100),
  ],
  'ctas': ['Learn more', 'Register', 'Visit'],
  'states': ['Andhra Pradesh', 'Telangana'],
  'me': {
    'name': 'Ravi',
    'username': 'ravi',
    'member_id': 'ABVP-IN-1',
    'photo_url': null,
    'has_mobile': true,
  },
  'posts': [
    {
      'id': 7,
      'body': 'Rally day',
      'thumb': null,
      'is_video': false,
      'at': '2026-12-01T10:00:00Z',
    },
  ],
};

Future<Session> _session(List<String> calls) async {
  final api = ApiClient(
    client: MockClient((req) async {
      calls.add('${req.method} ${req.url.path}');
      if (req.url.path.endsWith('/promotions/options')) {
        return http.Response(
          jsonEncode({'success': true, 'data': _options}),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.Response(
        jsonEncode({
          'success': true,
          'data': {'id': 1},
        }),
        200,
        headers: {'content-type': 'application/json'},
      );
    }),
  );
  return Session(api);
}

Future<void> _open(WidgetTester tester, Session s) async {
  tester.view.physicalSize = const Size(360, 760);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: buildTheme(),
      home: NewPromotionScreen(session: s),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  for (final kind in [
    'Boost a post or reel',
    'Boost your profile',
    'Profile tag',
    'Business promotion',
  ]) {
    testWidgets('$kind: details can be filled and Next goes on', (
      tester,
    ) async {
      final calls = <String>[];
      await _open(tester, await _session(calls));
      await tester.tap(find.text(kind));
      await tester.pumpAndSettle();
      if (kind.startsWith('Boost a post')) {
        await tester.tap(find.text('Rally day'));
      } else if (kind == 'Profile tag') {
        await tester.enterText(find.byType(TextField).first, '🎓 Topper');
      } else if (kind == 'Business promotion') {
        final fields = find.byType(TextField);
        await tester.enterText(fields.at(0), 'Sai Coaching');
        await tester.enterText(fields.at(1), 'New batch');
        await tester.enterText(fields.at(2), 'https://example.com');
      }
      await tester.pumpAndSettle();
      final next = find.widgetWithText(FilledButton, 'Next');
      expect(
        tester.widget<FilledButton>(next).onPressed,
        isNotNull,
        reason: 'Next enabled on details',
      );
      await tester.tap(next);
      await tester.pumpAndSettle();
      expect(find.text('Budget and dates'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Next'));
      await tester.pumpAndSettle();
      expect(find.text('Review'), findsOneWidget);
      final save = find.widgetWithText(FilledButton, 'Save promotion');
      expect(tester.widget<FilledButton>(save).onPressed, isNotNull);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'my promotions list and an unpaid promotion show without errors',
    (tester) async {
      tester.view.physicalSize = const Size(360, 760);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final row = {
        'id': 1,
        'kind': 'business',
        'kind_label': 'Business promotion',
        'status': 'unpaid',
        'review_status': 'unpaid',
        'review_note': null,
        'payment_status': 'unpaid',
        'tag_text': null,
        'per_day': 100,
        'days': 3,
        'amount_rupees': 300,
        'audience_states': null,
        'views_total': 3750,
        'impressions': 0,
        'clicks': 0,
        'spent_rupees': null,
        'starts_at': null,
        'ends_at': null,
        'paid_at': null,
        'refunded_at': null,
        'created_at': '2026-12-18T10:00:00Z',
        'preview': {
          'id': 1,
          'kind': 'business',
          'advertiser': 'Sai Coaching',
          'body': 'New batch',
          'media_type': 'none',
          'media_url': null,
          'link_url': 'https://example.com',
          'cta_label': 'Learn more',
        },
      };
      final api = ApiClient(
        client: MockClient((req) async {
          final data = req.url.path.endsWith('/promotions') ? [row] : row;
          return http.Response(
            jsonEncode({'success': true, 'data': data}),
            200,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      final s = Session(api);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(),
          home: PromotionsScreen(session: s),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Business promotion'), findsOneWidget);
      await tester.tap(find.text('Business promotion'));
      await tester.pumpAndSettle();
      expect(find.text('Not paid yet'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Pay ₹300'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('choose states in a searchable list', (tester) async {
    final calls = <String>[];
    await _open(tester, await _session(calls));
    await tester.tap(find.text('Boost your profile'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Next'));
    await tester.pumpAndSettle();
    expect(find.text('Telangana'), findsNothing);
    await tester.tap(find.text('Choose states'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'tel');
    await tester.pumpAndSettle();
    expect(find.text('Andhra Pradesh'), findsNothing);
    await tester.tap(find.text('Telangana'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done (1)'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(InputChip, 'Telangana'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
