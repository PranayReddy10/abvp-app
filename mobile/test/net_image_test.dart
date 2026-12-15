import 'package:abvp_connect/widgets/net_image.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('cached photos are keyed on the file, not the changing signature', () {
    const a =
        'https://api.abvpconnect.org/api/v1/media/posts/7/0?expires=1&signature=aa';
    const b =
        'https://api.abvpconnect.org/api/v1/media/posts/7/0?expires=2&signature=bb';
    expect(imageCacheKey(a), imageCacheKey(b));
    expect(
      imageCacheKey(a),
      'https://api.abvpconnect.org/api/v1/media/posts/7/0',
    );
    expect(imageCacheKey('https://x.org/p.jpg'), 'https://x.org/p.jpg');
    // A new profile photo gets a new "v", so it is not served from the cache.
    expect(
      imageCacheKey('https://a.org/photo/3?v=11aa&expires=1&signature=x'),
      isNot(
        imageCacheKey('https://a.org/photo/3?v=22bb&expires=1&signature=x'),
      ),
    );
    expect(
      imageCacheKey(
        'https://s.digitaloceanspaces.com/posts/a.jpg?X-Amz-Date=1&X-Amz-Signature=z',
      ),
      'https://s.digitaloceanspaces.com/posts/a.jpg',
    );
  });
}
