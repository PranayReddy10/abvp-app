import 'package:abvp_connect/api/api_client.dart';
import 'package:abvp_connect/links.dart';
import 'package:abvp_connect/screens/events_screen.dart';
import 'package:abvp_connect/screens/feed_screen.dart';
import 'package:abvp_connect/screens/qr_screen.dart';
import 'package:abvp_connect/state/session.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final session = Session(ApiClient());
  Object? at(String url) => AbvpLinks.screenFor(session, Uri.parse(url));

  test('abvpconnect.org links open the right screen in the app', () {
    final p =
        at('https://abvpconnect.org/@sumanth.neriya') as MemberProfileScreen;
    expect(p.memberId, '@sumanth.neriya');
    expect(
      (at(
        'https://www.abvpconnect.org/people/ABVP-IN-000007',
      ) as MemberProfileScreen).memberId,
      'ABVP-IN-000007',
    );
    expect(
      (at('https://abvpconnect.org/community/post/26') as PostScreen).id,
      26,
    );
    expect((at('https://abvpconnect.org/events/3') as EventScreen).id, 3);
    // Not ours, or not a page the app has: left to the browser.
    expect(at('https://example.com/@sumanth.neriya'), isNull);
    expect(at('https://abvpconnect.org/privacy'), isNull);
    expect(at('https://abvpconnect.org/@x'), isNull);
  });

  test('QR codes hold the profile address', () {
    expect(profileUrl(username: 'sita'), 'https://abvpconnect.org/@sita');
    expect(
      profileUrl(memberId: 'ABVP-IN-000001'),
      'https://abvpconnect.org/people/ABVP-IN-000001',
    );
  });
}
