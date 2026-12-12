import 'dart:async';

import 'package:image_picker/image_picker.dart';
import 'package:video_compress/video_compress.dart';

/// Videos are made smaller on the phone before upload: 720p, about 8–15 MB a minute. A phone
/// video of 40–100 MB a minute becomes 5–10 times smaller, so it uploads faster, fits the 50 MB
/// limit and uses less space on the server.
/// Small videos (10 MB or less) go up as they are.
class VideoShrink {
  static const skipBelowBytes = 10 * 1024 * 1024;

  /// Returns the smaller video, or the original when it is already small or shrinking fails.
  /// [onProgress] gets 0–100.
  static Future<XFile> run(
    XFile video, {
    void Function(double)? onProgress,
  }) async {
    if (await video.length() <= skipBelowBytes) return video;
    final sub = VideoCompress.compressProgress$.subscribe(
      (p) => onProgress?.call(p),
    );
    try {
      final info = await VideoCompress.compressVideo(
        video.path,
        quality: VideoQuality.Res1280x720Quality,
        includeAudio: true,
        frameRate: 30,
      );
      final path = info?.path;
      if (path == null || info?.isCancel == true) return video;
      final out = XFile(path, name: video.name, mimeType: 'video/mp4');
      // Keep whichever is smaller (an already-small 720p video can come out bigger).
      return await out.length() < await video.length() ? out : video;
    } catch (_) {
      return video;
    } finally {
      sub.unsubscribe();
    }
  }

  static Future<void> cancel() => VideoCompress.cancelCompression();

  /// Removes the shrunk copies once they are uploaded.
  static Future<void> cleanUp() async {
    try {
      await VideoCompress.deleteAllCache();
    } catch (_) {}
  }
}
