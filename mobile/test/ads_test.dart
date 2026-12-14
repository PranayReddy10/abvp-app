import 'package:abvp_connect/ads.dart';
import 'package:abvp_connect/api/api_client.dart';
import 'package:abvp_connect/state/session.dart';
import 'package:abvp_connect/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:visibility_detector/visibility_detector.dart';

class _Api extends ApiClient {
  final posted = <String>[];
  @override
  Future<dynamic> post(String path, [Object? body]) async {
    posted.add(path);
    return null;
  }

  @override
  Future<String?> readCache(String key) async => null;
}

Map<String, dynamic> _ad(int id, String placement, String type) => {
  'id': id,
  'advertiser': 'Ad $id',
  'body': 'Join the youth meet',
  'media_type': type,
  'media_url': null,
  'link_url': 'https://abvpconnect.org/events',
  'cta_label': 'Register',
  'placement': placement,
};

void main() {
  test('sponsored posts take turns; reels only get videos; AdMob off', () {
    final c = AdConfig({
      'enabled': true,
      'feed_every': 3,
      'reels_every': 2,
      'admob': {'enabled': false},
      'ads': [
        _ad(1, 'feed', 'image'),
        _ad(2, 'both', 'none'),
        _ad(3, 'reels', 'video'),
      ],
    });
    expect(c.feedEvery, 3);
    expect(c.sponsored('feed', 0)?['id'], 1);
    expect(c.sponsored('feed', 1)?['id'], 2);
    expect(c.sponsored('feed', 2)?['id'], 1);
    expect(c.sponsored('reels', 0)?['id'], 3);
    expect(c.sponsored('reels', 1)?['id'], 3);
    expect(c.admobUnit('feed'), isNull);
    expect(AdConfig.off.sponsored('feed', 0), isNull);
  });

  testWidgets('sponsored card fits a small phone and counts a view', (
    tester,
  ) async {
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = _Api();
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              SponsoredPostCard(
                session: Session(api),
                ad: _ad(7, 'feed', 'none'),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.takeException(), isNull);
    expect(find.text('Sponsored'), findsOneWidget);
    expect(find.text('Register'), findsOneWidget);
    expect(api.posted, contains('/ads/7/impression'));
  });
}
