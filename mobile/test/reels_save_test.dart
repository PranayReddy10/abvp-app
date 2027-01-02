import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:abvp_connect/api/api_client.dart';
import 'package:abvp_connect/models.dart';
import 'package:abvp_connect/screens/reels_screen.dart';
import 'package:abvp_connect/state/session.dart';
import 'package:abvp_connect/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
// ignore: depend_on_referenced_packages
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

/// A pretend video player: every video is a 20-second 720×1280 clip.
class _FakePlayer extends VideoPlayerPlatform {
  final _events = <int, StreamController<VideoEvent>>{};
  int _next = 1;

  @override
  Future<void> init() async {}
  @override
  Future<int?> create(DataSource dataSource) async => _start();
  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async =>
      _start();

  int _start() {
    final id = _next++;
    final c = _events[id] = StreamController<VideoEvent>();
    scheduleMicrotask(
      () => c.add(
        VideoEvent(
          eventType: VideoEventType.initialized,
          duration: const Duration(seconds: 20),
          size: const Size(720, 1280),
        ),
      ),
    );
    return id;
  }

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) => _events[playerId]!.stream;
  @override
  Future<void> dispose(int playerId) async => _events.remove(playerId);
  @override
  Future<void> setLooping(int playerId, bool looping) async {}
  @override
  Future<void> play(int playerId) async {}
  @override
  Future<void> pause(int playerId) async {}
  @override
  Future<void> setVolume(int playerId, double volume) async {}
  @override
  Future<void> seekTo(int playerId, Duration position) async {}
  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async {}
  @override
  Future<Duration> getPosition(int playerId) async => Duration.zero;
  @override
  Widget buildView(int playerId) => const ColoredBox(color: Colors.teal);
  @override
  Widget buildViewWithOptions(VideoViewOptions options) =>
      const ColoredBox(color: Colors.teal);
  @override
  Future<void> setMixWithOthers(bool mixWithOthers) async {}
}

void main() {
  testWidgets('the bookmark on a reel saves it and can unsave it', (
    tester,
  ) async {
    VideoPlayerPlatform.instance = _FakePlayer();
    await tester.binding.setSurfaceSize(const Size(400, 800));
    final calls = <String>[];
    var saved = false;
    final api = ApiClient(
      client: MockClient((r) async {
        final path = r.url.path.replaceFirst(RegExp(r'^.*/api/v1'), '');
        Object? data = [];
        Map<String, dynamic> meta = {};
        if (path == '/feed') {
          data = [
            {
              'id': 51,
              'body': 'Rally at Tank Bund',
              'videos': [
                {'kind': 'file', 'url': 'https://example.org/v.mp4'},
              ],
              'photos': <dynamic>[],
              'author': {'name': 'Sita Devi', 'member_id': 'M2'},
              'likes': 12,
              'comments': 3,
              'liked': false,
              'saved': false,
              'following_author': true,
              'at': DateTime.now().toUtc().toIso8601String(),
            },
          ];
          meta = {'next_before': null};
        } else if (path == '/posts/51/save') {
          calls.add(path);
          saved = !saved;
          data = {'saved': saved};
        } else if (path == '/ads') {
          data = {'enabled': false};
        }
        return http.Response(
          jsonEncode({'success': true, 'data': data, 'meta': meta}),
          200,
        );
      }),
    );
    final session = Session(api)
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

    final shot = Platform.environment['SHOT'];
    if (shot != null) {
      Future<void> font(String family, String file) async {
        final l = FontLoader(family)
          ..addFont(
            Future.value(ByteData.view(File(file).readAsBytesSync().buffer)),
          );
        await l.load();
      }

      await font('Anek', 'assets/fonts/AnekDevanagari.ttf');
      for (final f in ['Mukta-Regular', 'Mukta-Bold', 'Mukta-SemiBold']) {
        await font('Mukta', 'assets/fonts/$f.ttf');
      }
      await font(
        'MaterialIcons',
        '/opt/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
      );
    }
    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          theme: buildTheme(),
          home: ReelsScreen(session: session),
        ),
      ),
    );
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 150));
    }

    expect(find.byIcon(Icons.bookmark_border_rounded), findsOneWidget);
    await tester.tap(find.byIcon(Icons.bookmark_border_rounded));
    await tester.pump(const Duration(milliseconds: 300));
    expect(calls, ['/posts/51/save']);
    expect(find.byIcon(Icons.bookmark_rounded), findsOneWidget);
    expect(find.text('Saved to your profile.'), findsOneWidget);
    if (shot != null) {
      await tester.runAsync(() async {
        final b =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final img = await b.toImage(pixelRatio: 2);
        final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
        File(shot).writeAsBytesSync(bytes!.buffer.asUint8List());
      });
    }

    await tester.tap(find.byIcon(Icons.bookmark_rounded));
    await tester.pump(const Duration(milliseconds: 300));
    expect(calls.length, 2);
    expect(find.byIcon(Icons.bookmark_border_rounded), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
