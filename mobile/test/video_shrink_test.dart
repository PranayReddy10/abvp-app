import 'package:abvp_connect/util/video_shrink.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:video_compress/video_compress.dart';

void main() {
  test('short clips stay 1080p, long or unknown ones go to 720p', () {
    expect(VideoShrink.qualityFor(15 * 1000), VideoQuality.Res1920x1080Quality);
    expect(VideoShrink.qualityFor(90 * 1000), VideoQuality.Res1920x1080Quality);
    expect(VideoShrink.qualityFor(91 * 1000), VideoQuality.Res1280x720Quality);
    expect(VideoShrink.qualityFor(null), VideoQuality.Res1280x720Quality);
    expect(VideoShrink.qualityFor(0), VideoQuality.Res1280x720Quality);
  });
}
