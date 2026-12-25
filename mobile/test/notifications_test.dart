import 'dart:convert';

import 'package:abvp_connect/api/api_client.dart';
import 'package:abvp_connect/screens/notifications_screen.dart';
import 'package:abvp_connect/state/session.dart';
import 'package:abvp_connect/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _Api extends ApiClient {
  _Api({required super.client});
  @override
  Future<String?> readCache(String key) async => null;
}

void main() {
  testWidgets('swipe deletes one notification; Clear all empties the list', (
    tester,
  ) async {
    final calls = <String>[];
    final api = _Api(
      client: MockClient((req) async {
        calls.add('${req.method} ${req.url.path}');
        final Object data = req.method == 'GET'
            ? [
                for (final (id, title) in [(1, 'First'), (2, 'Second')])
                  {
                    'id': id,
                    'type': 'broadcast',
                    'title': title,
                    'body': null,
                    'data': {},
                    'is_read': true,
                    'at': DateTime.now().toIso8601String(),
                  },
              ]
            : {'ok': true};
        return http.Response(
          jsonEncode({'success': true, 'data': data, 'meta': {}}),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: NotificationsScreen(session: Session(api)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('First'), findsOneWidget);

    await tester.drag(find.text('First'), const Offset(-600, 0));
    await tester.pumpAndSettle();
    expect(find.text('First'), findsNothing);
    expect(calls, contains('DELETE /api/v1/notifications/1'));

    await tester.tap(find.byTooltip('Clear all'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear all').last);
    await tester.pumpAndSettle();
    expect(find.text('Second'), findsNothing);
    expect(calls, contains('DELETE /api/v1/notifications'));
    expect(tester.takeException(), isNull);
  });
}
