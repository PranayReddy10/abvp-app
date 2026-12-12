import 'package:abvp_connect/screens/conference/conference.dart';
import 'package:abvp_connect/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _p(
  String name,
  String role,
  String label, {
  String? user,
}) => {
  'id': name.hashCode,
  'name': name,
  'role': role,
  'role_label': label,
  'mobile': '+919700000000',
  'linked': true,
  'member_id': 'ABVP-TS-1',
  'username': user,
  'place': 'Hyderabad',
  'verified': true,
  'note': null,
  'photo_url': null,
};

void main() {
  testWidgets(
    'team list: leads as cards, volunteers grouped, fits a small phone',
    (tester) async {
      tester.view.physicalSize = const Size(320, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(),
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: TeamPeopleList(
                people: [
                  _p(
                    'Gowtham Reddy Surukanti',
                    'pramukh',
                    'Pramukh',
                    user: 'gowtham.reddy.surukanti',
                  ),
                  _p('Avinash', 'saha_pramukh', 'Saha pramukh'),
                  _p('demo', 'volunteer', 'Volunteer', user: 'demo'),
                  _p(
                    'A very long volunteer name for testing',
                    'volunteer',
                    'Volunteer',
                    user: 'long.username.here',
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('TEAM LEADS'), findsOneWidget);
      expect(find.text('VOLUNTEERS'), findsOneWidget);
      expect(find.text('Call'), findsNWidgets(2));
      expect(find.text('@demo · Hyderabad'), findsOneWidget);
    },
  );
}
