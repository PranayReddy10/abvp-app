import 'package:abvp_connect/util/video_shrink.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';

void main() {
  test('iPhone .mov and other non-MP4 videos are always converted', () {
    expect(VideoShrink.mustConvert(XFile('/x/IMG_0001.MOV')), isTrue);
    expect(VideoShrink.mustConvert(XFile('/x/clip.mov')), isTrue);
    expect(VideoShrink.mustConvert(XFile('/x/clip.3gp')), isTrue);
    expect(
      VideoShrink.mustConvert(XFile('/x/clip', mimeType: 'video/quicktime')),
      isTrue,
    );
  });

  test('MP4 videos are only shrunk when they are big', () {
    expect(VideoShrink.mustConvert(XFile('/x/VID_2026.mp4')), isFalse);
    expect(
      VideoShrink.mustConvert(XFile('/x/a.mp4', mimeType: 'video/mp4')),
      isFalse,
    );
  });
}
