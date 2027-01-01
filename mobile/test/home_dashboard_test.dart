import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:abvp_connect/api/api_client.dart';
import 'package:abvp_connect/models.dart';
import 'package:abvp_connect/screens/search_screen.dart';
import 'package:abvp_connect/screens/conference/conference.dart';
import 'package:abvp_connect/state/session.dart';
import 'package:abvp_connect/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

Future<void> _font(String family, String file) async {
  final l = FontLoader(family)
    ..addFont(Future.value(ByteData.view(File(file).readAsBytesSync().buffer)));
  await l.load();
}

Map<String, dynamic> _post() => {
  'id': 7,
  'author': {
    'name': 'Ravi Kumar',
    'member_id': 'ABVP-IN-000001',
    'username': 'ravi',
    'verified': false,
    'place': 'Hyderabad',
    'photo_url': null,
  },
  'body': 'Swachh campus drive at Osmania today. 120 karyakartas joined!',
  'audience': 'members',
  'audience_label': 'All members',
  'photo_urls': <dynamic>[],
  'thumb_urls': <dynamic>[],
  'videos': <dynamic>[],
  'share_url': 'https://abvpconnect.org/community/post/7',
  'views': 0,
  'likes': 0,
  'comments': 0,
  'reposts': 0,
  'liked': false,
  'reposted': false,
  'is_mine': false,
  'following_author': false,
  'people': [
    {'member_id': 'ABVP-IN-000002', 'username': 'sita', 'name': 'Sita Devi'},
    {'member_id': 'ABVP-IN-000003', 'username': 'arjun', 'name': 'Arjun'},
  ],
  'my_tag': 'pending',
  'boosted': true,
  'hidden': false,
  'pending': false,
  'status': 'live',
  'status_reason': null,
  'at': DateTime.now().toIso8601String(),
  'repost_of': null,
};

Session _session() {
  final api = ApiClient(
    client: MockClient((req) async {
      final p = req.url.path;
      Object? data = <dynamic>[];
      if (p.endsWith('/conference')) data = null;
      if (p.endsWith('/me/seva')) data = {'places': [], 'chats': []};
      if (p.endsWith('/thought-for-today')) data = null;
      if (p.endsWith('/events')) {
        data = [
          {
            'id': 7,
            'title': 'Vibhag Abhyas Varg',
            'status': 'published',
            'starts_at': '2027-01-12T04:30:00Z',
            'venue': 'Osmania University',
            'cover_url': null,
          },
          {
            'id': 8,
            'title': 'Swami Vivekananda Jayanti rally',
            'status': 'published',
            'starts_at': '2027-01-12T09:30:00Z',
            'venue': 'Tank Bund',
            'cover_url': null,
          },
        ];
      }
      if (p.endsWith('/feed')) data = [_post()];
      if (p.endsWith('/circulars')) {
        data = [
          {
            'id': 3,
            'title': '72nd National Conference: key resolutions and highlights are now available',
            'from': 'ABVP Telangana',
            'published_at': '2026-12-28T05:00:00Z',
          },
        ];
      }
      if (p.endsWith('/spaces')) {
        data = [
          for (final n in ['SFD', 'Think India', 'Seva', 'Jignasa'])
            {
              'id': n.length,
              'name': n,
              'members_count': 10,
              'is_member': n == 'Seva',
            },
        ];
      }
      if (p.endsWith('/magazine')) {
        data = [
          {
            'id': 1,
            'title': 'Day 3: Students march for a stronger Bharat',
            'subtitle': 'Over 20,000 delegates walked through Bhagyanagar',
            'starts_at': '2026-12-26T03:30:00Z',
            'photo_urls': <String>[],
            'description': 'Story',
          },
          {
            'id': 2,
            'title': 'Day 2: Resolutions passed',
            'starts_at': '2026-12-25T03:30:00Z',
            'photo_urls': <String>[],
            'description': 'Story',
          },
        ];
      }
      return http.Response(
        jsonEncode({'success': true, 'data': data, 'meta': {}}),
        200,
        headers: {'content-type': 'application/json'},
      );
    }),
  );
  return Session(api)
    ..me = Me({
      'id': 1,
      'name': 'Ravi Kumar',
      'mobile': '+919800000000',
      'is_member': true,
      'roles': <dynamic>[],
      'permissions': <String>[],
      'profile': {
        'member_id': 'ABVP-TS-HYD-000001',
        'full_name': 'Ravi Kumar',
        'membership_status': 'approved',
        'org_unit': {
          'id': 9,
          'name': 'LB Nagar Vibhag',
          'label': 'Telangana › LB Nagar Vibhag',
        },
        'privacy': <String, dynamic>{},
        'links': <dynamic>[],
      },
    });
}

void main() {
  testWidgets(
    'home: quick actions, events and Chhatra Shakti without a conference',
    (tester) async {
      final shot = Platform.environment['SHOT'];
      await tester.runAsync(() async {
        await _font('Anek', 'assets/fonts/AnekDevanagari.ttf');
        for (final f in ['Mukta-Bold', 'Mukta-SemiBold', 'Mukta-Regular']) {
          await _font('Mukta', 'assets/fonts/$f.ttf');
        }
        await _font(
          'MaterialIcons',
          '/opt/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
        );
      });
      tester.view.physicalSize = const Size(390, 2300);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final key = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: MaterialApp(
            theme: buildTheme(),
            home: Scaffold(body: ConferenceHome(session: _session())),
          ),
        ),
      );
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 250));
      }
      expect(tester.takeException(), isNull);
      expect(find.text('Search'), findsOneWidget);
      // Bharat look: a big Events tile and the circular as a strip.
      expect(find.text('Events'), findsOneWidget);
      // Help desk moved to Settings; Reels fills the last tile.
      expect(find.text('Help desk'), findsNothing);
      expect(find.text('Reels'), findsOneWidget);
      expect(find.text('Upcoming events'), findsOneWidget);
      expect(find.text('Vibhag Abhyas Varg'), findsOneWidget);
      expect(find.text('Chhatra Shakti'), findsOneWidget);
      expect(find.text('CIRCULAR'), findsOneWidget);
      expect(find.text('Think India'), findsNothing);
      for (final b in [
        'Members',
        'Calendar',
        "What's happening in your unit?",
      ]) {
        expect(find.text(b), findsNothing, reason: b);
      }
      expect(find.textContaining('Swachh campus drive'), findsOneWidget);
      expect(
        find.text('The conference details appear here once it is published.'),
        findsNothing,
      );
      if (shot != null) {
        await tester.runAsync(() async {
          final b =
              key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          final img = await b.toImage(pixelRatio: 2);
          final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
          File(shot).writeAsBytesSync(bytes!.buffer.asUint8List());
        });
      }
    },
  );

  testWidgets(
    'home: Photos and Sangathan tiles sit beside Events on a small phone',
    (tester) async {
      final shot = Platform.environment['SHOT'];
      await tester.runAsync(() async {
        for (final f in ['Mukta-Bold', 'Mukta-SemiBold', 'Mukta-Regular']) {
          await _font('Mukta', 'assets/fonts/$f.ttf');
        }
        await _font(
          'MaterialIcons',
          '/opt/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
        );
      });
      tester.view.physicalSize = const Size(340, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final s = _session()
        ..photos = {
          'url': 'https://kwikpic-in.app.link/Wy1zSgRXh9b?groupCode=BQWA0B',
        };
      s.me!.json['sangathan'] = true;
      final key = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: MaterialApp(
            theme: buildTheme(),
            home: Scaffold(body: ConferenceHome(session: s)),
          ),
        ),
      );
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 250));
      }
      expect(tester.takeException(), isNull);
      expect(find.text('Photos'), findsOneWidget);
      expect(find.text('Sangathan'), findsOneWidget);
      final events = tester.getCenter(find.text('Events'));
      final photos = tester.getCenter(find.text('Photos'));
      final sangathan = tester.getCenter(find.text('Sangathan'));
      expect(photos.dx > events.dx, isTrue);
      expect(sangathan.dy > photos.dy, isTrue);
      // Search moved to the top bar.
      expect(find.byTooltip('Search'), findsOneWidget);
      if (shot != null) {
        await tester.runAsync(() async {
          final b =
              key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          final img = await b.toImage(pixelRatio: 2);
          final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
          File(shot).writeAsBytesSync(bytes!.buffer.asUint8List());
        });
      }
    },
  );

  for (final what in ['label', 'icon']) {
    testWidgets('home: tapping the Search $what opens search', (tester) async {
      tester.view.physicalSize = const Size(390, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(),
          home: Scaffold(body: ConferenceHome(session: _session())),
        ),
      );
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 250));
      }
      final target = what == 'label'
          ? find.text('Search')
          : find.byIcon(Icons.search_rounded).first;
      await tester.tap(target, warnIfMissed: true);
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 250));
      }
      expect(find.byType(SearchScreen), findsOneWidget);
    });
  }
}
