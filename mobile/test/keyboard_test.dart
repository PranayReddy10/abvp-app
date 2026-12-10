import 'package:abvp_connect/main.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

bool _typing() =>
    FocusManager.instance.primaryFocus?.context
        ?.findAncestorWidgetOfExactType<EditableText>() !=
    null;

void main() {
  Widget app() => MaterialApp(
    navigatorObservers: [KeyboardCloser()],
    builder: (context, child) => TapOutsideCloser(child: child!),
    home: Builder(
      builder: (context) => Scaffold(
        body: Column(
          children: [
            const TextField(key: Key('home')),
            const SizedBox(height: 200),
            TextButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => const Scaffold(
                    body: TextField(key: Key('post'), autofocus: true),
                  ),
                ),
              ),
              child: const Text('Add post'),
            ),
          ],
        ),
      ),
    ),
  );

  testWidgets('leaving a screen closes its keyboard', (tester) async {
    await tester.pumpWidget(app());
    // Type on home first, so Flutter would hand focus back to it.
    await tester.tap(find.byKey(const Key('home')));
    await tester.pump();
    expect(_typing(), isTrue);
    await tester.tap(find.text('Add post'));
    await tester.pumpAndSettle();
    expect(_typing(), isTrue, reason: 'the new screen\'s field autofocuses');
    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pumpAndSettle();
    expect(_typing(), isFalse);
  });

  testWidgets('on iPhone, tapping a field opens the keyboard', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    await tester.pumpWidget(app());
    await tester.tap(find.byKey(const Key('home')));
    await tester.pumpAndSettle();
    expect(_typing(), isTrue);
    await tester.tapAt(const Offset(200, 150));
    await tester.pumpAndSettle();
    expect(_typing(), isFalse);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('tapping outside closes it; tapping a field opens it', (
    tester,
  ) async {
    await tester.pumpWidget(app());
    await tester.tap(find.byKey(const Key('home')));
    await tester.pump();
    expect(_typing(), isTrue);
    await tester.tapAt(const Offset(200, 150));
    await tester.pump();
    expect(_typing(), isFalse);
    await tester.tap(find.byKey(const Key('home')));
    await tester.pump();
    expect(_typing(), isTrue);
  });
}
