import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

/// A video's first frame, still and silent: the cover of an uploaded clip.
class VideoFirstFrame extends StatefulWidget {
  const VideoFirstFrame({super.key, required this.url});
  final String url;

  @override
  State<VideoFirstFrame> createState() => _VideoFirstFrameState();
}

class _VideoFirstFrameState extends State<VideoFirstFrame> {
  VideoPlayerController? _c;

  @override
  void initState() {
    super.initState();
    final c = VideoPlayerController.networkUrl(
      Uri.parse(widget.url),
      videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
    );
    _c = c;
    c
        .initialize()
        .then((_) async {
          await c.setVolume(0);
          await c.seekTo(Duration.zero);
          if (mounted) setState(() {});
        })
        .catchError((_) {});
  }

  @override
  void dispose() {
    _c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    if (c == null || !c.value.isInitialized) {
      return Container(
        color: const Color(0xFF2A2A2A),
        alignment: Alignment.center,
        child: const Icon(
          Icons.movie_outlined,
          color: Colors.white54,
          size: 30,
        ),
      );
    }
    return FittedBox(
      fit: BoxFit.cover,
      clipBehavior: Clip.hardEdge,
      child: SizedBox(
        width: c.value.size.width,
        height: c.value.size.height,
        child: VideoPlayer(c),
      ),
    );
  }
}
