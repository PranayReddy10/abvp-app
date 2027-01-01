import 'dart:convert';

import 'package:abvp_connect/api/api_client.dart';
import 'package:abvp_connect/models.dart';
import 'package:abvp_connect/screens/chats_screen.dart';
import 'package:abvp_connect/screens/notifications_screen.dart';
import 'package:abvp_connect/state/session.dart';
import 'package:abvp_connect/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

final _now = DateTime.now().toUtc();
String _ago(int minutes) =>
    _now.subtract(Duration(minutes: minutes)).toIso8601String();

Map<String, dynamic> _sita = {
  'name': 'Sita Devi',
  'member_id': 'M2',
  'username': 'sita.devi',
  'verified': true,
  'place': 'Osmania University',
  'photo_url': null,
};

/// A small fake server that remembers what was sent.
class _Fake {
  _Fake({this.accepted = true});
  bool accepted;
  final posted = <String, Map<String, dynamic>>{};
  final messages = <Map<String, dynamic>>[
    {
      'id': 1,
      'mine': false,
      'text': 'Namaste! Meeting at 5?',
      'deleted': false,
      'post': null,
      'member': null,
      'reply_to': null,
      'can_unsend': false,
      'at': _ago(30),
    },
    {
      'id': 2,
      'mine': true,
      'text': 'Yes, I will come',
      'deleted': false,
      'post': null,
      'member': null,
      'reply_to': null,
      'can_unsend': true,
      'at': _ago(20),
    },
    {
      'id': 3,
      'mine': false,
      'text': null,
      'deleted': false,
      'post': {
        'id': 44,
        'text': 'Rally today at Tank Bund',
        'thumb_url': null,
        'has_video': false,
        'author': _sita,
      },
      'member': null,
      'reply_to': null,
      'can_unsend': false,
      'at': _ago(10),
    },
  ];

  Map<String, dynamic> get chat => {
    'id': 7,
    'with': _sita,
    'last': {
      'text': 'Shared a post',
      'mine': false,
      'at': _ago(10),
      'seen': false,
    },
    'unread': 1,
    'accepted': accepted,
    'they_accepted': true,
    'muted': false,
    'blocked': false,
  };

  Session session() {
    final api = ApiClient(
      client: MockClient((r) async {
        final path = r.url.path.replaceFirst(RegExp(r'^.*/api/v1'), '');
        final q = r.url.queryParameters;
        Object? data;
        Map<String, dynamic> meta = {};
        if (r.method == 'POST') {
          posted[path] = r.body.isEmpty
              ? {}
              : (jsonDecode(r.body) as Map).cast<String, dynamic>();
        }
        if (path == '/chats/unread') {
          data = {'unread_chats': 1, 'requests': 2};
        } else if (path == '/chats' && r.method == 'GET') {
          data = q['box'] == 'requests' ? [] : [chat];
          meta = {'unread_chats': 1, 'requests': 2, 'next_before': null};
        } else if (path == '/chats/7' && r.method == 'GET') {
          data = chat;
        } else if (path == '/chats/7/messages' && r.method == 'GET') {
          final after = int.tryParse(q['after'] ?? '');
          data = after == null
              ? messages
              : messages.where((m) => (m['id'] as int) > after).toList();
          meta = {
            'their_read_id': 2,
            'accepted': accepted,
            'they_accepted': true,
            'has_more': false,
          };
        } else if (path == '/chats/7/messages' && r.method == 'POST') {
          final m = {
            'id': 4,
            'mine': true,
            'text': posted[path]!['text'],
            'deleted': false,
            'post': null,
            'member': null,
            'reply_to': null,
            'can_unsend': true,
            'at': _now.toIso8601String(),
          };
          messages.add(m);
          data = m;
        } else if (path == '/chats/7/accept') {
          accepted = true;
          data = chat;
        } else if (path == '/chats/7/read') {
          data = {'unread_chats': 0, 'requests': 2};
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
        'name': 'Pranay Reddy',
        'roles': <String>[],
        'profile': {
          'full_name': 'Pranay Reddy',
          'membership_status': 'approved',
          'member_id': 'M9',
          'vibhags': <dynamic>[],
        },
      });
  }
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 150));
  }
}

Widget _app(Widget home, [GlobalKey<NavigatorState>? nav]) =>
    MaterialApp(navigatorKey: nav, theme: buildTheme(), home: home);

void main() {
  testWidgets('chat list shows the person, last message and request count', (
    tester,
  ) async {
    final fake = _Fake();
    await tester.pumpWidget(_app(ChatsScreen(session: fake.session())));
    await _settle(tester);

    expect(find.text('Chats'), findsOneWidget);
    expect(find.textContaining('Sita Devi'), findsOneWidget);
    expect(find.text('Shared a post'), findsOneWidget);
    expect(find.text('2'), findsOneWidget); // waiting requests on the tab
    await tester.tap(find.text('Requests'));
    await _settle(tester);
    expect(find.text('No message requests'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a chat shows messages, Seen, a shared post, and sends', (
    tester,
  ) async {
    final fake = _Fake();
    await tester.pumpWidget(
      _app(DirectChatScreen(session: fake.session(), chatId: 7)),
    );
    await _settle(tester);

    expect(find.text('Namaste! Meeting at 5?'), findsOneWidget);
    expect(find.text('Yes, I will come'), findsOneWidget);
    expect(find.byIcon(Icons.done_all_rounded), findsWidgets); // seen ticks
    expect(find.text('Rally today at Tank Bund'), findsOneWidget);
    expect(fake.posted['/chats/7/read'], {'message_id': 3});

    await tester.enterText(find.byType(TextField), 'See you there');
    await tester.pump();
    await tester.tap(find.byIcon(Icons.send_rounded));
    await _settle(tester);
    expect(fake.posted['/chats/7/messages'], {'text': 'See you there'});
    expect(find.text('See you there'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the emoji button adds and removes emoji in the message', (
    tester,
  ) async {
    final fake = _Fake();
    await tester.pumpWidget(
      _app(DirectChatScreen(session: fake.session(), chatId: 7)),
    );
    await _settle(tester);

    await tester.enterText(find.byType(TextField), 'Jai Hind ');
    await tester.tap(find.byIcon(Icons.emoji_emotions_outlined));
    await tester.pump();
    await tester.tap(find.byIcon(Icons.back_hand_outlined)); // hands group
    await tester.pump();
    await tester.tap(find.text('🙏'));
    await tester.pump();
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.controller!.text, 'Jai Hind 🙏');

    // Backspace removes the whole emoji, then the keyboard button closes the panel.
    await tester.tap(find.byIcon(Icons.backspace_outlined));
    await tester.pump();
    expect(field.controller!.text, 'Jai Hind ');
    await tester.tap(find.byIcon(Icons.keyboard_rounded));
    await tester.pump();
    expect(find.byIcon(Icons.backspace_outlined), findsNothing);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a message request must be accepted before replying', (
    tester,
  ) async {
    final fake = _Fake(accepted: false);
    await tester.pumpWidget(
      _app(DirectChatScreen(session: fake.session(), chatId: 7)),
    );
    await _settle(tester);

    expect(find.text('Sita Devi wants to send you a message'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(fake.posted.containsKey('/chats/7/read'), isFalse);

    await tester.tap(find.text('Accept'));
    await _settle(tester);
    expect(fake.posted.containsKey('/chats/7/accept'), isTrue);
    expect(find.byType(TextField), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('tapping a chat notification opens that chat', (tester) async {
    final fake = _Fake();
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(_app(const Scaffold(body: Text('home')), nav));
    openNotification(nav.currentState!, fake.session(), {
      'type': 'chat',
      'chat_id': '7',
    });
    await _settle(tester);
    expect(find.byType(DirectChatScreen), findsOneWidget);
    expect(find.text('Namaste! Meeting at 5?'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
  });
}
