import 'package:abvp_connect/api/api_client.dart';
import 'package:abvp_connect/state/session.dart';
import 'package:abvp_connect/theme.dart';
import 'package:abvp_connect/widgets/theme_banner.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  Session make() => Session(
    ApiClient(client: MockClient((_) async => http.Response('{}', 404))),
  );

  testWidgets('occasion banner shows only when a theme is live', (t) async {
    final s = make();
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(body: ThemeBanner(session: s)),
      ),
    );
    expect(find.text('Swagatam to Bhagyanagar'), findsNothing);
    s.theme = {
      'live': true,
      'image_url': 'https://abvpconnect.org/themes/telangana-heritage.jpg',
      'title': 'Swagatam to Bhagyanagar',
      'subtitle': 'The land of the Kakatiyas welcomes you',
      'link': '/guide',
      'link_label': 'Open guide',
      'top': '#7a1f0e',
      'bottom': '#d9480f',
    };
    s.notifyListeners();
    await t.pump();
    expect(find.text('Swagatam to Bhagyanagar'), findsOneWidget);
    expect(find.text('Open guide'), findsOneWidget);
  });
}
