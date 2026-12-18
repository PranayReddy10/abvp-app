import 'package:abvp_connect/ads.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> ad(int id, int left, {bool paid = false}) => {
  'id': id,
  'placement': 'both',
  'media_type': 'image',
  'paid': paid,
  'left_today': left,
};

void main() {
  test('each ad goes round, then again while views are left; then nothing', () {
    final c = AdConfig({
      'enabled': true,
      'ads': [ad(1, 2, paid: true), ad(2, 1)],
    });
    final ids = List.generate(5, (s) => c.sponsored('feed', s)?['id']);
    expect(ids, [1, 2, 1, null, null]);
    expect(c.sponsored('feed', 2)?['_slot'], 2);
  });

  test('an ad already seen enough today is not shown', () {
    final c = AdConfig({
      'enabled': true,
      'ads': [ad(1, 0), ad(2, 1)],
    });
    expect(c.sponsored('feed', 0)?['id'], 2);
    expect(c.sponsored('feed', 1), isNull);
  });

  test('without AdMob, google_every is ignored', () {
    final c = AdConfig({
      'enabled': true,
      'google_every': 2,
      'ads': [ad(1, 3)],
    });
    expect(c.isGoogleSlot('feed', 1), isFalse);
    expect(c.sponsored('feed', 1)?['id'], 1);
  });
}
