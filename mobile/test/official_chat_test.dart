import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:abvp_connect/api/api_client.dart';
import 'package:abvp_connect/models.dart';
import 'package:abvp_connect/screens/chats_screen.dart';
import 'package:abvp_connect/screens/notifications_screen.dart';
import 'package:abvp_connect/screens/official_chat_screen.dart';
import 'package:abvp_connect/state/session.dart';
import 'package:abvp_connect/theme.dart';
import 'package:abvp_connect/widgets/net_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

final _now = DateTime.now().toUtc();
String _ago(int minutes) =>
    _now.subtract(Duration(minutes: minutes)).toIso8601String();

final _updates = [
  {
    'id': 1,
    'body': 'Namaste! ABVP Connect now has chat. Message any member from their profile.',
    'link_url': null,
    'link_label': null,
    'at': _ago(60 * 26),
  },
  {
    'id': 2,
    'body': 'Version 1.3.8 is out with the digital membership card and tagged names on posts. Update from the store.',
    'link_url': 'https://abvpconnect.org/app',
    'link_label': 'Update now',
    'image_url':
        'https://api.abvpconnect.org/api/v1/media/chat-updates/2?v=ab12cd34',
    'at': _ago(15),
  },
];

class _Fake {
  final posted = <String, Map<String, dynamic>>{};

  Session session() {
    final api = ApiClient(
      client: MockClient((r) async {
        final path = r.url.path.replaceFirst(RegExp(r'^.*/api/v1'), '');
        Object? data;
        Map<String, dynamic> meta = {};
        if (r.method == 'POST') {
          posted[path] = r.body.isEmpty
              ? {}
              : (jsonDecode(r.body) as Map).cast<String, dynamic>();
        }
        final counts = {
          'unread_chats': 0,
          'requests': 0,
          'official_unread': posted.containsKey('/chats/official/read') ? 0 : 1,
          'official_last': _updates.last,
        };
        if (path == '/chats/unread') {
          data = counts;
        } else if (path == '/chats' && r.method == 'GET') {
          data = [];
          meta = {...counts, 'next_before': null};
        } else if (path == '/chats/official') {
          data = {
            'name': 'ABVP Connect',
            'messages': _updates,
            'last_read_id': 1,
          };
        } else if (path == '/chats/official/read') {
          data = {...counts, 'official_unread': 0};
        } else {
          data = [];
        }
        return http.Response(
          jsonEncode({'success': true, 'data': data, 'meta': meta}),
          200,
        );
      }),
    );
    return Session(api)
      ..me = Me({
        'id': 9,
        'name': 'Ravi Kumar',
        'roles': <String>[],
        'profile': {
          'full_name': 'Ravi Kumar',
          'membership_status': 'approved',
          'member_id': 'M9',
          'vibhags': <dynamic>[],
        },
      });
  }
}

Future<void> _font(String family, String file) async {
  final l = FontLoader(family)
    ..addFont(Future.value(ByteData.view(File(file).readAsBytesSync().buffer)));
  await l.load();
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 150));
  }
}

Future<void> _shot(WidgetTester tester, GlobalKey key, String name) async {
  final dir = Platform.environment['SHOT'];
  if (dir == null) return;
  await tester.runAsync(() async {
    final b = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final img = await b.toImage(pixelRatio: 2);
    final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
    File('$dir/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

Widget _app(Widget home, GlobalKey key) => RepaintBoundary(
  key: key,
  child: MaterialApp(theme: buildTheme(), home: home),
);

void main() {
  setUpAll(() async {
    if (Platform.environment['SHOT'] == null) return;
    await _font('Anek', 'assets/fonts/AnekDevanagari.ttf');
    for (final f in ['Mukta-Regular', 'Mukta-Bold', 'Mukta-SemiBold']) {
      await _font('Mukta', 'assets/fonts/$f.ttf');
    }
  });

  testWidgets(
    'the ABVP Connect updates chat is pinned at the top of the list',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 760));
      final fake = _Fake();
      final key = GlobalKey();
      await tester.pumpWidget(_app(ChatsScreen(session: fake.session()), key));
      await _settle(tester);

      expect(find.text('ABVP Connect'), findsWidgets);
      expect(find.textContaining('Version 1.3.8 is out'), findsOneWidget);
      expect(find.byIcon(Icons.push_pin_rounded), findsOneWidget);
      expect(find.byIcon(Icons.image_outlined), findsOneWidget);
      expect(ChatBadge.total, 1);
      await _shot(tester, key, 'official-list');

      await tester.tap(find.textContaining('Version 1.3.8 is out'));
      await _settle(tester);
      expect(find.text('Official updates'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('the updates chat is read only, shows links, and marks read', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(400, 1040));
    final fake = _Fake();
    final key = GlobalKey();
    await tester.pumpWidget(
      _app(OfficialChatScreen(session: fake.session()), key),
    );
    await _settle(tester);

    expect(find.textContaining('now has chat'), findsOneWidget);
    expect(find.textContaining('Version 1.3.8 is out'), findsOneWidget);
    expect(find.text('Update now'), findsOneWidget);
    expect(find.byType(NetImage), findsOneWidget); // the picture on the update
    expect(find.text('Yesterday'), findsOneWidget);
    expect(find.text('Today'), findsOneWidget);
    // No reply box: members cannot answer.
    expect(find.byType(TextField), findsNothing);
    expect(
      find.text('Only ABVP Connect can send messages here'),
      findsOneWidget,
    );
    expect(fake.posted['/chats/official/read'], {'id': 2});
    expect(ChatBadge.official.value.$1, 0);
    expect(tester.takeException(), isNull);
    await _shot(tester, key, 'official-chat');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('an updates notification opens the updates chat', (tester) async {
    final fake = _Fake();
    final w = notificationScreen(fake.session(), {'type': 'official_chat'});
    expect(w, isA<OfficialChatScreen>());
  });
}
