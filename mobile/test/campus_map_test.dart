import 'dart:convert';

import 'package:abvp_connect/api/api_client.dart';
import 'package:abvp_connect/screens/guide/campus_map_screen.dart';
import 'package:abvp_connect/state/session.dart';
import 'package:abvp_connect/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  testWidgets('campus map: wide map opens filled, full screen hides the list', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = ApiClient(
      client: MockClient(
        (_) async => http.Response(jsonEncode({'data': null}), 200),
      ),
    );
    final map = {
      'url': 'https://example.invalid/map.png',
      'width': 2000,
      'height': 1400,
      'pins': [
        for (var i = 0; i < 3; i++)
          {
            'id': i + 1,
            'kind': 'session',
            'title': 'Hall $i',
            'section': 'Sessions',
            'location': null,
            'color': null,
            'x': 20.0 + i * 25,
            'y': 40.0,
          },
      ],
    };
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: CampusMapScreen(
          session: Session(api),
          event: const {'id': 9},
          map: map,
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    final iv = tester.widget<InteractiveViewer>(find.byType(InteractiveViewer));
    // A 2000×1400 picture on a 400-wide phone opens zoomed in to fill.
    expect(
      iv.transformationController!.value.getMaxScaleOnAxis(),
      greaterThan(1.3),
    );
    expect(find.text('Hall 0'), findsWidgets); // in the list
    expect(tester.takeException(), isNull);

    await tester.tap(find.byIcon(Icons.fullscreen_rounded));
    await tester.pump();
    await tester.pump();
    expect(find.byType(ListTile), findsNothing);
    expect(find.byIcon(Icons.fullscreen_exit_rounded), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
