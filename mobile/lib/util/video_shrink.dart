import 'dart:async';

import 'package:image_picker/image_picker.dart';
import 'package:video_compress/video_compress.dart';

import 'mp4_faststart.dart';

/// Videos are made smaller on the phone before upload, the way Instagram does it: clips up to
/// 90 seconds stay sharp at 1080p (like Instagram reels), longer ones go to 720p so they fit the
/// 65 MB limit. If a 1080p copy still comes out too big, it is redone at 720p, so the upload never
/// fails because of the quality. A phone video of 40–100 MB a minute becomes several times smaller,
/// so it uploads and plays faster.
/// The index is moved to the front so it starts playing before it has fully downloaded.
/// Tiny MP4 videos (3 MB or less) go up as they are. Anything else – above all iPhone .mov
/// files, which are often HDR HEVC that many Android phones and browsers cannot play – is always
/// converted to a normal H.264 MP4, whatever its size.
class VideoShrink {
  static const skipBelowBytes = 3 * 1024 * 1024;

  /// Clips up to this long are kept at 1080p; longer ones go to 720p.
  static const fullHdUpToMs = 90 * 1000;

  /// A 1080p copy bigger than this is redone at 720p (the upload limit is 65 MB).
  static const fullHdMaxBytes = 60 * 1024 * 1024;

  /// 1080p for short clips, 720p for long ones (or when the length is unknown).
  static VideoQuality qualityFor(int? durationMs) =>
      durationMs != null && durationMs > 0 && durationMs <= fullHdUpToMs
      ? VideoQuality.Res1920x1080Quality
      : VideoQuality.Res1280x720Quality;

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
      int? durationMs;
      try {
        final d = (await VideoCompress.getMediaInfo(video.path)).duration;
        durationMs = d?.round();
      } catch (_) {}
      var quality = qualityFor(durationMs);
      var info = await VideoCompress.compressVideo(
        video.path,
        quality: quality,
        includeAudio: true,
        frameRate: 30,
      );
      if (info?.isCancel == true) return video;
      // Too big at 1080p: redo at 720p so it still fits the upload limit.
      if (quality == VideoQuality.Res1920x1080Quality &&
          info?.path != null &&
          (info?.filesize ?? 0) > fullHdMaxBytes) {
        quality = VideoQuality.Res1280x720Quality;
        info = await VideoCompress.compressVideo(
          video.path,
          quality: quality,
          includeAudio: true,
          frameRate: 30,
        );
        if (info?.isCancel == true) return video;
      }
      final path = info?.path;
      if (path == null) return video;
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
