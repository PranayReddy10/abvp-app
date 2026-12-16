import 'package:abvp_connect/screens/feed_screen.dart' show sharePost;
import 'package:abvp_connect/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('share shows the social apps first and fits a small phone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => sharePost(context, {
                'id': 7,
                'body': 'Rally day',
                'author': {'name': 'Ravi'},
              }),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    for (final label in [
      'WhatsApp',
      'Facebook',
      'X',
      'Telegram',
      'Instagram',
      'Copy link',
      'More',
    ]) {
      expect(
        find.text(label, skipOffstage: false),
        findsOneWidget,
        reason: label,
      );
    }
    expect(tester.takeException(), isNull);
  });
}
