import 'package:abvp_connect/screens/feed_screen.dart' show DayitvaChips;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('profile shows dayitva chips with area', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 320,
            child: DayitvaChips([
              {'title': 'Prant Mantri', 'area': 'Telangana'},
              {'title': 'Social Media team head', 'area': 'Bharat'},
            ]),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Prant Mantri · Telangana'), findsOneWidget);
    expect(find.text('Social Media team head · Bharat'), findsOneWidget);
  });
}
