import 'dart:async';

import 'package:image_picker/image_picker.dart';
import 'package:video_compress/video_compress.dart';

import 'mp4_faststart.dart';

/// Videos are made smaller on the phone before upload, the way WhatsApp does it: 720p at a fixed
/// 1.5 Mbps with 96 kbps sound – about 11 MB a minute. A phone video of 40–100 MB a minute becomes
/// 4–9 times smaller, so it uploads and plays faster and fits the 50 MB limit (a 50 MB limit
/// after shrinking, so the video picked can be much bigger).
/// The index is moved to the front so it starts playing before it has fully downloaded.
/// Tiny MP4 videos (3 MB or less) go up as they are. Anything else – above all iPhone .mov
/// files, which are often HDR HEVC that many Android phones and browsers cannot play – is always
/// converted to a normal H.264 MP4, whatever its size.
class VideoShrink {
  static const skipBelowBytes = 3 * 1024 * 1024;

  /// True when the file is not an MP4 (e.g. an iPhone .mov), so it must be converted.
  static bool mustConvert(XFile video) {
    final name = (video.name.isNotEmpty ? video.name : video.path)
        .toLowerCase();
    final mime = (video.mimeType ?? '').toLowerCase();
    if (mime.isNotEmpty && mime != 'video/mp4') return true;
    return !name.endsWith('.mp4');
  }

  /// Returns the smaller video, or the original when it is already small or shrinking fails.
  /// [onProgress] gets 0–100.
  static Future<XFile> run(
    XFile video, {
    void Function(double)? onProgress,
  }) async {
    final convert = mustConvert(video);
    if (!convert && await video.length() <= skipBelowBytes) return video;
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
      final base = video.name.contains('.')
          ? video.name.substring(0, video.name.lastIndexOf('.'))
          : video.name;
      // Android's encoder puts the index at the end; move it to the front.
      await Mp4FastStart.apply(path);
      final out = XFile(path, name: '$base.mp4', mimeType: 'video/mp4');
      // A converted .mov is always used, so everyone can play it. For an MP4, keep whichever is
      // smaller (an already-small 720p video can come out bigger).
      if (convert) return out;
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
