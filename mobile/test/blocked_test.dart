import 'package:abvp_connect/api/api_client.dart';
import 'package:abvp_connect/state/session.dart';
import 'package:abvp_connect/widgets/blocking.dart';
import 'package:abvp_connect/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Api extends ApiClient {
  _Api(this.rows);
  final List rows;
  @override
  Future<dynamic> get(String path) async => rows;
  @override
  Future<String?> readCache(String key) async => null;
}

void main() {
  for (final rows in [
    <Map<String, dynamic>>[],
    [
      {
        'name': 'Ravi',
        'member_id': 'M2',
        'verified': false,
        'place': null,
        'photo_url': null,
      },
    ],
  ]) {
    testWidgets('blocked members list with ${rows.length} rows', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(),
          home: BlockedMembersScreen(session: Session(_Api(rows))),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Blocked members'), findsOneWidget);
    });
  }

  testWidgets('block and community rules dialogs lay out', (tester) async {
    final session = Session(_Api(const []));
    late BuildContext ctx;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: Builder(
            builder: (c) {
              ctx = c;
              return const SizedBox();
            },
          ),
        ),
      ),
    );
    blockMember(ctx, session, 'M2', 'Ravi');
    await tester.pumpAndSettle();
    expect(find.text('Block Ravi?'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    agreeCommunityRules(ctx, session);
    await tester.pumpAndSettle();
    expect(find.text('Community rules'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
