import 'comments_sheet.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart' show NativeAd;
import 'package:video_player/video_player.dart';
import 'package:visibility_detector/visibility_detector.dart';

import '../util/haptics.dart';
import '../ads.dart';
import '../api/api_client.dart';
import '../l10n.dart';
import '../state/session.dart';
import '../theme.dart';
import '../widgets/blocking.dart';
import '../widgets/common.dart';
import 'feed_screen.dart';

/// Opens the full-screen reels, starting from [post]; swipe up for more videos from the community.
Future<void> openReels(BuildContext context, Session session, Post post) =>
    Navigator.push(
      context,
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => ReelsScreen(session: session, start: post),
      ),
    );

/// Sound for videos in the feed and post pages, shared by all of them like Instagram: on at
/// first; tap the speaker on any video to mute, and the next video you scroll to stays muted.
final feedMuted = ValueNotifier<bool>(false);

/// The uploaded video of a post, as the feed shows it: its first frame, playing while it is on
/// screen, with sound unless the speaker was tapped to mute. Tap the video to open the reels.
class FeedVideo extends StatefulWidget {
  const FeedVideo({
    super.key,
    required this.url,
    this.post,
    this.session,
    this.height = 200,
  });
  final String url;
  final Post? post;
  final Session? session;
  final double height;

  @override
  State<FeedVideo> createState() => _FeedVideoState();
}

class _FeedVideoState extends State<FeedVideo> {
  VideoPlayerController? _c;
  bool _failed = false;
  bool _away = false;

  Future<void> _start() async {
    if (_c != null || _failed) return;
    final c = VideoPlayerController.networkUrl(
      Uri.parse(widget.url),
      videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
    );
    _c = c;
    try {
      await c.initialize();
      await c.setVolume(feedMuted.value ? 0 : 1);
      await c.setLooping(true);
      if (!mounted) return;
      c.addListener(_tick);
      setState(() {});
      _pick();
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  void initState() {
    super.initState();
    feedMuted.addListener(_volume);
  }

  /// Redraw when the video starts or stops, so the play button hides while it plays.
  bool _wasPlaying = false;
  bool _viewed = false;
  void _tick() {
    final playing = _c?.value.isPlaying ?? false;
    if (playing != _wasPlaying && mounted) {
      _wasPlaying = playing;
      setState(() {});
    }
    // Same rule as Reels: 2 seconds of playing counts one view
    // (the server counts each person once per post).
    final c = _c;
    if (!_viewed &&
        playing &&
        c != null &&
        c.value.position >= const Duration(seconds: 2)) {
      _viewed = true;
      _countView();
    }
  }

  Future<void> _countView() async {
    final post = widget.post;
    final session = widget.session;
    if (post == null || session == null || post['id'] == null) return;
    try {
      final r = await session.api.post(
        '/posts/${post['id']}/view',
      ) as Map<String, dynamic>;
      post['views'] = r['views'];
    } catch (_) {
      // A missed view is fine.
    }
  }

  void _volume() {
    _c?.setVolume(feedMuted.value ? 0 : 1);
    if (mounted) setState(() {});
  }

  /// How much of each feed video is on screen. Only the one most on screen plays (like
  /// Instagram), so two half-visible videos never play, or sound, at the same time.
  static final Map<_FeedVideoState, double> _shown = {};

  static void _pick() {
    _FeedVideoState? best;
    var most = 0.5;
    _shown.forEach((v, f) {
      if (!v._away && f > most) {
        most = f;
        best = v;
      }
    });
    for (final v in _shown.keys) {
      final c = v._c;
      if (c == null || !c.value.isInitialized) continue;
      if (identical(v, best)) {
        if (!c.value.isPlaying) c.play();
      } else if (c.value.isPlaying) {
        c.pause();
      }
    }
  }

  void _seen(VisibilityInfo info) {
    if (!mounted) return;
    final f = info.visibleFraction;
    _shown[this] = f;
    if (f > 0.6 && _c == null) _start();
    _pick();
  }

  Future<void> _open() async {
    _away = true;
    _c?.pause();
    final post = widget.post;
    final session = widget.session;
    if (post != null && session != null) {
      await openReels(context, session, post);
    } else {
      await Navigator.push(
        context,
        MaterialPageRoute(
          fullscreenDialog: true,
          builder: (_) => VideoPlayerScreen(url: widget.url),
        ),
      );
    }
    _away = false;
    if (mounted) _pick();
  }

  @override
  void dispose() {
    feedMuted.removeListener(_volume);
    _shown.remove(this);
    _c?.removeListener(_tick);
    _c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    final ready = c != null && c.value.isInitialized;
    return VisibilityDetector(
      key: ValueKey('feed-video-${widget.url}'),
      onVisibilityChanged: _seen,
      child: LayoutBuilder(
        builder: (context, box) {
          // Tall videos get a taller card (up to 4:5), like the reel they open.
          var h = widget.height;
          if (ready && widget.height >= 200) {
            final ar = c.value.aspectRatio;
            if (ar > 0) {
              h = (box.maxWidth / ar).clamp(widget.height, box.maxWidth * 1.25);
            }
          }
          return GestureDetector(
            onTap: _open,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: Container(
                height: h,
                width: double.infinity,
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    colors: [Color(0xFF2A2D3A), Color(0xFF14161F)],
                  ),
                ),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (ready)
                      FittedBox(
                        fit: BoxFit.cover,
                        clipBehavior: Clip.hardEdge,
                        child: SizedBox(
                          width: c.value.size.width,
                          height: c.value.size.height,
                          child: VideoPlayer(c),
                        ),
                      ),
                    if (!ready || !c.value.isPlaying)
                      Center(
                        child: Container(
                          width: 58,
                          height: 58,
                          decoration: BoxDecoration(
                            color: AppColors.surface,
                            shape: BoxShape.circle,
                          ),
                          child: _failed || ready || c == null
                              ? const Icon(
                                  Icons.play_arrow_rounded,
                                  size: 36,
                                  color: AppColors.saffronDeep,
                                )
                              : const Padding(
                                  padding: EdgeInsets.all(17),
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.5,
                                    color: AppColors.saffronDeep,
                                  ),
                                ),
                        ),
                      ),
                    Positioned(
                      left: 10,
                      top: 10,
                      child: _Badge(
                        icon: Icons.slow_motion_video_rounded,
                        text: t('Video'),
                      ),
                    ),
                    // A real button: mutes or unmutes every feed video, never opens the reel.
                    if (ready)
                      Positioned(
                        right: 0,
                        bottom: 0,
                        child: Semantics(
                          button: true,
                          label: feedMuted.value ? t('Unmute') : t('Mute'),
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => feedMuted.value = !feedMuted.value,
                            child: Padding(
                              padding: const EdgeInsets.all(10),
                              child: _Badge(
                                icon: feedMuted.value
                                    ? Icons.volume_off_rounded
                                    : Icons.volume_up_rounded,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.icon, this.text});
  final IconData icon;
  final String? text;

  @override
  Widget build(BuildContext context) => Container(
    padding: EdgeInsets.symmetric(
      horizontal: text == null ? 6 : 8,
      vertical: 4,
    ),
    decoration: BoxDecoration(
      color: Colors.black54,
      borderRadius: BorderRadius.circular(10),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 15, color: Colors.white),
        if (text != null) ...[
          const SizedBox(width: 4),
          Text(
            text!,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w800,
              fontSize: AppText.label,
            ),
          ),
        ],
      ],
    ),
  );
}

/// Full-screen videos, one per screen: swipe up for the next, tap to pause, sound on/off,
/// like (or double-tap), comments, share and follow the person who posted it.
class ReelsScreen extends StatefulWidget {
  const ReelsScreen({super.key, required this.session, this.start});
  final Session session;

  /// The reel tapped in the feed. Null from the Reels button: starts at the newest.
  final Post? start;

  @override
  State<ReelsScreen> createState() => _ReelsScreenState();
}

class _ReelsScreenState extends State<ReelsScreen> {
  late final List<Post> _posts = [?widget.start];
  final _pages = PageController();
  final _muted = ValueNotifier<bool>(false);
  int _at = 0;
  int? _before;
  bool _more = false;
  bool _end = false;

  // Ads between reels (admin → Ads). Each slot is decided once, so pages never
  // shift under the person: a sponsored video, a ready AdMob ad, or nothing.
  AdConfig _ads = AdConfig.off;
  ReelAdPool? _pool;
  final Map<int, Object?> _slots = {};

  @override
  void initState() {
    super.initState();
    blockedNow.addListener(_dropBlocked);
    _load();
    Ads.load(widget.session).then((c) {
      if (!mounted) return;
      final unit = c.admobUnit('reels');
      setState(() {
        _ads = c;
        if (unit != null) {
          // Rebuild when an ad is ready, so a waiting slot ahead can use it.
          _pool = ReelAdPool(
            unit,
            onReady: () {
              if (mounted) setState(() {});
            },
          )..fill();
        }
      });
    });
  }

  /// Posts with their ad pages, for the pager.
  List<Object> get _items {
    final out = <Object>[];
    for (var i = 0; i < _posts.length; i++) {
      out.add(_posts[i]);
      if (!_ads.enabled || (i + 1) % _ads.reelsEvery != 0) continue;
      _place(i ~/ _ads.reelsEvery, out);
    }
    // With only a few reels, one ad after the last reel (once all are loaded).
    if (_end && _ads.enabled && _posts.isNotEmpty) _place(_endSlot, out);
    return out;
  }

  static const _endSlot = 1 << 30;

  /// Adds slot [slot]'s ad at the end of [out]. A slot is decided once, and only while it is at
  /// least two pages ahead (the next page is already built, so it never shifts under the
  /// person). While an AdMob ad is still loading the slot waits instead of staying empty.
  void _place(int slot, List<Object> out) {
    // The end slot has no page after it, so it may be the very next page.
    final ahead = slot == _endSlot ? 1 : 2;
    // out.length is the page number the ad would get.
    if (!_slots.containsKey(slot) && out.length >= _at + ahead) {
      final ad =
          _ads.sponsored('reels', slot == _endSlot ? 0 : slot) ?? _pool?.take();
      if (ad != null || _pool == null || _pool!.gaveUp) _slots[slot] = ad;
    }
    final ad = _slots[slot];
    if (ad != null) out.add(ad);
  }

  /// My own video, deleted from its menu: it leaves the reels at once.
  void _deleted(int id) {
    deletedNow.value = {...deletedNow.value, id};
    if (!mounted) return;
    setState(() {
      _posts.removeWhere((p) => p['id'] == id);
      if (_at >= _posts.length) _at = _posts.isEmpty ? 0 : _posts.length - 1;
    });
    if (_posts.isEmpty) Navigator.maybePop(context, id);
  }

  /// After a block, that person's videos leave the reels at once.
  void _dropBlocked() {
    if (!mounted) return;
    setState(() {
      _posts.removeWhere(
        (p) => isBlocked(p['author']?['member_id'] as String?),
      );
      if (_at >= _posts.length) _at = _posts.isEmpty ? 0 : _posts.length - 1;
    });
    if (_posts.isEmpty) Navigator.maybePop(context);
  }

  @override
  void dispose() {
    blockedNow.removeListener(_dropBlocked);
    _pool?.dispose();
    _pages.dispose();
    _muted.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (_more || _end) return;
    _more = true;
    try {
      final q = _before == null ? '' : '&before=$_before';
      final res = await widget.session.api.getWithMeta('/feed?videos=1$q');
      final seen = _posts.map((p) => p['id']).toSet();
      final rows = (res['data'] as List)
          .cast<Post>()
          .where(
            (p) =>
                !seen.contains(p['id']) &&
                _file(p) != null &&
                !isBlocked(p['author']?['member_id'] as String?),
          )
          .toList();
      final next = res['meta']?['next_before'] as int?;
      if (!mounted) return;
      setState(() {
        _posts.addAll(rows);
        _before = next;
        _end = next == null;
      });
    } on ApiException catch (_) {
      // Keep the videos already here; swiping on tries again.
    } finally {
      _more = false;
    }
  }

  static String? _file(Post p) {
    for (final v in (p['videos'] as List?) ?? const []) {
      if (v is Map && v['kind'] == 'file') return v['url'] as String?;
    }
    return null;
  }

  /// After a follow, every reel from the same person shows the new state.
  void _followed(String memberId, bool following) => setState(() {
    for (final p in _posts) {
      if (p['author']?['member_id'] == memberId) {
        p['following_author'] = following;
      }
    }
  });

  @override
  Widget build(BuildContext context) {
    final items = _items;
    if (items.isEmpty) {
      // Opened from the Reels button: first page still loading, or no videos yet.
      return AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(
            backgroundColor: Colors.black,
            foregroundColor: Colors.white,
            title: Text(t('Reels')),
          ),
          body: Center(
            child: _end
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.video_library_outlined,
                        color: Colors.white54,
                        size: 48,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        t('No reels yet'),
                        style: const TextStyle(color: Colors.white70),
                      ),
                    ],
                  )
                : const CircularProgressIndicator(color: Colors.white),
          ),
        ),
      );
    }
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          children: [
            PageView.builder(
              controller: _pages,
              scrollDirection: Axis.vertical,
              // Builds the next reel early so it starts at once.
              allowImplicitScrolling: true,
              itemCount: items.length,
              onPageChanged: (i) {
                setState(() => _at = i);
                if (i >= items.length - 2) _load();
              },
              itemBuilder: (_, i) {
                final it = items[i];
                if (it is NativeAd) {
                  return AdMobReel(key: ObjectKey(it), ad: it);
                }
                final post = it as Post;
                if (post.containsKey('advertiser')) {
                  return SponsoredReel(
                    key: ValueKey('ad-$i-${post['id']}'),
                    session: widget.session,
                    ad: post,
                    active: i == _at,
                    muted: _muted,
                  );
                }
                return _Reel(
                  key: ValueKey(post['id']),
                  post: post,
                  url: _file(post),
                  active: i == _at,
                  muted: _muted,
                  session: widget.session,
                  onFollowed: _followed,
                  onDeleted: () => _deleted(post['id'] as int),
                );
              },
            ),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(4, 4, 12, 0),
                child: Row(
                  children: [
                    IconButton(
                      tooltip: MaterialLocalizations.of(context)
                          .backButtonTooltip,
                      onPressed: () => Navigator.maybePop(context),
                      icon: const Icon(
                        Icons.arrow_back_rounded,
                        color: Colors.white,
                        shadows: [Shadow(blurRadius: 8, color: Colors.black54)],
                      ),
                    ),
                    Text(
                      t('Reels'),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: AppText.section,
                        fontWeight: FontWeight.w800,
                        shadows: [Shadow(blurRadius: 8, color: Colors.black54)],
                      ),
                    ),
                    const Spacer(),
                    ValueListenableBuilder<bool>(
                      valueListenable: _muted,
                      builder: (_, muted, _) => IconButton.filled(
                        tooltip: muted ? t('Sound on') : t('Sound off'),
                        style: IconButton.styleFrom(
                          backgroundColor: Colors.black45,
                          foregroundColor: Colors.white,
                        ),
                        onPressed: () => _muted.value = !muted,
                        icon: Icon(
                          muted
                              ? Icons.volume_off_rounded
                              : Icons.volume_up_rounded,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Reel extends StatefulWidget {
  const _Reel({
    super.key,
    required this.post,
    required this.url,
    required this.active,
    required this.muted,
    required this.session,
    required this.onFollowed,
    required this.onDeleted,
  });
  final VoidCallback onDeleted;
  final Post post;
  final String? url;
  final bool active;
  final ValueNotifier<bool> muted;
  final Session session;
  final void Function(String memberId, bool following) onFollowed;

  @override
  State<_Reel> createState() => _ReelState();
}

class _ReelState extends State<_Reel> with SingleTickerProviderStateMixin {
  VideoPlayerController? _c;
  bool _failed = false;
  bool _pausedByTap = false;
  bool _expanded = false;
  bool _following = false;

  /// Counted as a view once it has played for two seconds.
  bool _viewed = false;

  /// Leaving the app (WhatsApp after a share, the home screen…) pauses the
  /// video; coming back plays it again if this reel is still on screen.
  late final AppLifecycleListener _life = AppLifecycleListener(
    onHide: () => _c?.pause(),
    onShow: _resumeIfShown,
  );

  /// Play again after a screen or sheet on top closes, unless paused by a tap.
  void _resumeIfShown() {
    if (mounted &&
        widget.active &&
        !_pausedByTap &&
        (ModalRoute.of(context)?.isCurrent ?? true)) {
      _c?.play();
    }
  }

  late final AnimationController _heart = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
  );

  Post get p => widget.post;

  @override
  void initState() {
    super.initState();
    widget.muted.addListener(_volume);
    _life;
    final url = widget.url;
    if (url == null) {
      _failed = true;
      return;
    }
    final c = VideoPlayerController.networkUrl(Uri.parse(url));
    _c = c;
    c.addListener(_tick);
    c
        .initialize()
        .then((_) async {
          await c.setLooping(true);
          _volume();
          if (mounted &&
              widget.active &&
              (ModalRoute.of(context)?.isCurrent ?? true)) {
            c.play();
          }
          if (mounted) setState(() {});
        })
        .catchError((Object _) {
          if (mounted) setState(() => _failed = true);
        });
  }

  void _tick() {
    if (!mounted) return;
    setState(() {});
    final c = _c;
    if (!_viewed &&
        widget.active &&
        c != null &&
        c.value.position >= const Duration(seconds: 2)) {
      _viewed = true;
      _countView();
    }
  }

  Future<void> _countView() async {
    try {
      final r = await widget.session.api.post(
        '/posts/${p['id']}/view',
      ) as Map<String, dynamic>;
      if (mounted) setState(() => p['views'] = r['views']);
    } catch (_) {
      // A missed view is fine.
    }
  }

  void _volume() => _c?.setVolume(widget.muted.value ? 0 : 1);

  @override
  void didUpdateWidget(covariant _Reel old) {
    super.didUpdateWidget(old);
    final c = _c;
    if (c == null || !c.value.isInitialized || old.active == widget.active) {
      return;
    }
    if (widget.active) {
      _pausedByTap = false;
      c.seekTo(Duration.zero);
      c.play();
    } else {
      c.pause();
    }
  }

  @override
  void dispose() {
    _life.dispose();
    widget.muted.removeListener(_volume);
    _c?.removeListener(_tick);
    _c?.dispose();
    _heart.dispose();
    super.dispose();
  }

  void _togglePlay() {
    final c = _c;
    if (c == null || !c.value.isInitialized) return;
    setState(() {
      if (c.value.isPlaying) {
        c.pause();
        _pausedByTap = true;
      } else {
        c.play();
        _pausedByTap = false;
      }
    });
  }

  /// Save to my private Saved list (shown on my profile), like the bookmark in the feed.
  Future<void> _save() async {
    final was = p['saved'] == true;
    if (!was) Haptic.confirm();
    setState(() => p['saved'] = !was);
    try {
      final r = await widget.session.api.post(
        '/posts/${p['id']}/save',
      ) as Map<String, dynamic>;
      if (!mounted) return;
      setState(() => p['saved'] = r['saved'] == true);
      _snack(
        r['saved'] == true
            ? t('Saved to your profile.')
            : t('Removed from saved.'),
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => p['saved'] = was);
      _snack(e.message);
    }
  }

  Future<void> _like({bool onlyOn = false}) async {
    final was = p['liked'] == true;
    if (onlyOn) {
      _heart.forward(from: 0);
      Haptic.tap();
      if (was) return;
    } else if (!was) {
      Haptic.tap();
    }
    setState(() {
      p['liked'] = !was;
      p['likes'] = ((p['likes'] as int?) ?? 0) + (was ? -1 : 1);
    });
    try {
      final r = await widget.session.api.post(
        '/posts/${p['id']}/like',
      ) as Map<String, dynamic>;
      if (mounted) {
        setState(() {
          p['liked'] = r['liked'];
          p['likes'] = r['likes_count'];
        });
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        p['liked'] = was;
        p['likes'] = ((p['likes'] as int?) ?? 0) + (was ? 1 : -1);
      });
      _snack(e.message);
    }
  }

  Future<void> _follow() async {
    final id = p['author']?['member_id'] as String?;
    if (id == null || _following) return;
    setState(() => _following = true);
    try {
      final r = await widget.session.api.post(
        '/members/$id/follow',
      ) as Map<String, dynamic>;
      if (r['following'] == true) Haptic.confirm();
      widget.onFollowed(id, r['following'] == true);
    } on ApiException catch (e) {
      _snack(e.message);
    } finally {
      if (mounted) setState(() => _following = false);
    }
  }

  /// Report the video or block the person who posted it.
  Future<void> _more() async {
    final id = p['author']?['member_id'] as String?;
    final name = (p['author']?['name'] ?? '') as String;
    final mine = p['is_mine'] == true;
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!mine)
              ListTile(
                leading: const Icon(Icons.flag_outlined),
                title: Text(t('Report video')),
                subtitle: Text(t('Your name is not shown to the author')),
                onTap: () => Navigator.pop(ctx, 'report'),
              ),
            if (!mine && id != null)
              ListTile(
                leading: Icon(Icons.block, color: AppColors.bad),
                title: Text(
                  t('Block {name}', {'name': name}),
                  style: TextStyle(color: AppColors.bad),
                ),
                subtitle: Text(t('Hide all their posts and comments')),
                onTap: () => Navigator.pop(ctx, 'block'),
              ),
            if (id != null)
              ListTile(
                leading: const Icon(Icons.person_outline),
                title: Text(t('View profile')),
                onTap: () => Navigator.pop(ctx, 'profile'),
              ),
            if (mine)
              ListTile(
                leading: Icon(Icons.delete_outline, color: AppColors.bad),
                title: Text(
                  t('Delete post'),
                  style: TextStyle(color: AppColors.bad),
                ),
                onTap: () => Navigator.pop(ctx, 'delete'),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (!mounted || action == null) return;
    if (action == 'report') {
      await reportPost(
        context,
        widget.session,
        p['id'] as int,
        memberId: id,
        name: name,
      );
    } else if (action == 'block' && id != null) {
      await blockMember(context, widget.session, id, name);
    } else if (action == 'profile' && id != null) {
      await _author();
    } else if (action == 'delete') {
      await _delete();
    }
  }

  Future<void> _delete() async {
    _c?.pause();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(t('Delete this post?')),
        content: Text(
          t('Replies and likes go with it. This cannot be undone.'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(t('Keep')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(t('Delete'), style: TextStyle(color: AppColors.bad)),
          ),
        ],
      ),
    );
    if (ok != true) {
      _resumeIfShown();
      return;
    }
    try {
      await widget.session.api.delete('/posts/${p['id']}');
      if (!mounted) return;
      _snack(t('Post deleted'));
      widget.onDeleted();
    } on ApiException catch (e) {
      _snack(e.message);
      _resumeIfShown();
    }
  }

  Future<void> _comments() async {
    _c?.pause();
    await openComments(
      context,
      widget.session,
      p['id'] as int,
      onCount: (n) {
        if (mounted) setState(() => p['comments'] = n);
      },
    );
    _resumeIfShown();
  }

  Future<void> _author() async {
    final id = p['author']?['member_id'] as String?;
    if (id == null) return;
    _c?.pause();
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) =>
            MemberProfileScreen(session: widget.session, memberId: id),
      ),
    );
    _resumeIfShown();
  }

  void _snack(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  @override
  Widget build(BuildContext context) {
    final c = _c;
    final ready = c != null && c.value.isInitialized;
    final author = (p['author'] as Map?) ?? const {};
    final name = (author['name'] as String?) ?? '';
    final body = (p['body'] as String?) ?? '';
    final showFollow =
        p['is_mine'] != true &&
        p['following_author'] != true &&
        author['member_id'] != null;

    return Stack(
      fit: StackFit.expand,
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _togglePlay,
          onDoubleTap: () => _like(onlyOn: true),
          child: Center(
            child: ready
                ? (c.value.aspectRatio < 0.7
                      // Phone-shaped videos fill the screen; wide ones fit inside it.
                      ? SizedBox.expand(
                          child: FittedBox(
                            fit: BoxFit.cover,
                            clipBehavior: Clip.hardEdge,
                            child: SizedBox(
                              width: c.value.size.width,
                              height: c.value.size.height,
                              child: VideoPlayer(c),
                            ),
                          ),
                        )
                      : AspectRatio(
                          aspectRatio: c.value.aspectRatio,
                          child: VideoPlayer(c),
                        ))
                : _failed
                ? Padding(
                    padding: const EdgeInsets.all(32),
                    child: Text(
                      t('This video could not be played here.'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white70),
                    ),
                  )
                : const CircularProgressIndicator(color: Colors.white),
          ),
        ),
        if (ready && c.value.isBuffering && c.value.isPlaying)
          const Center(child: CircularProgressIndicator(color: Colors.white70)),
        if (ready && _pausedByTap)
          IgnorePointer(
            child: Center(
              child: Container(
                width: 76,
                height: 76,
                decoration: const BoxDecoration(
                  color: Colors.black38,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.play_arrow_rounded,
                  color: Colors.white,
                  size: 52,
                ),
              ),
            ),
          ),
        // Double-tap heart.
        IgnorePointer(
          child: Center(
            child: AnimatedBuilder(
              animation: _heart,
              builder: (_, _) {
                final v = _heart.value;
                if (v == 0 || v == 1) return const SizedBox.shrink();
                final scale = v < 0.3
                    ? 0.6 + v / 0.3 * 0.6
                    : 1.2 - (v - 0.3) * 0.3;
                return Opacity(
                  opacity: v < 0.7 ? 1 : (1 - v) / 0.3,
                  child: Transform.scale(
                    scale: scale,
                    child: const Icon(
                      Icons.favorite_rounded,
                      color: Colors.white,
                      size: 110,
                      shadows: [Shadow(blurRadius: 20, color: Colors.black38)],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        // Shade under the text so it reads on any video.
        const IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                // Light, like Instagram: only the caption area is darkened, so the
                // video keeps its colour.
                stops: [0, 0.1, 0.68, 1],
                colors: [
                  Color(0x40000000),
                  Color(0x00000000),
                  Color(0x00000000),
                  Color(0x8C000000),
                ],
              ),
            ),
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 8, 18),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          GestureDetector(
                            onTap: _author,
                            child: Container(
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: Colors.white,
                                  width: 1.5,
                                ),
                              ),
                              child: Initials(
                                name,
                                size: 38,
                                photoUrl: author['photo_url'] as String?,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Flexible(
                            child: GestureDetector(
                              onTap: _author,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Flexible(
                                        child: Text(
                                          name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontWeight: FontWeight.w800,
                                            fontSize: AppText.body,
                                          ),
                                        ),
                                      ),
                                      if (author['verified'] == true) ...[
                                        const SizedBox(width: 4),
                                        const Icon(
                                          Icons.verified_rounded,
                                          size: 16,
                                          color: AppColors.verified,
                                        ),
                                      ],
                                    ],
                                  ),
                                  if ((author['place'] as String?)
                                          ?.isNotEmpty ==
                                      true)
                                    Text(
                                      author['place'] as String,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.white70,
                                        fontSize: AppText.label,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                          if (showFollow) ...[
                            const SizedBox(width: 10),
                            OutlinedButton(
                              onPressed: _following ? null : _follow,
                              style: OutlinedButton.styleFrom(
                                foregroundColor: Colors.white,
                                backgroundColor: Colors.transparent,
                                disabledForegroundColor: Colors.white70,
                                side: const BorderSide(
                                  color: Colors.white,
                                  width: 1.2,
                                ),
                                minimumSize: const Size(0, 32),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(9),
                                ),
                                textStyle: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: AppText.small,
                                ),
                              ),
                              child: Text(t('Follow')),
                            ),
                          ],
                        ],
                      ),
                      if (body.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        GestureDetector(
                          onTap: () => setState(() => _expanded = !_expanded),
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              maxHeight:
                                  MediaQuery.sizeOf(context).height * 0.35,
                            ),
                            child: SingleChildScrollView(
                              physics: _expanded
                                  ? null
                                  : const NeverScrollableScrollPhysics(),
                              child: Text(
                                body,
                                maxLines: _expanded ? null : 2,
                                overflow: _expanded
                                    ? null
                                    : TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: AppText.small,
                                  height: 1.35,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Semantics(
                      label: t('{n} views', {'n': '${p['views'] ?? 0}'}),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 9),
                        child: Column(
                          children: [
                            const Icon(
                              Icons.visibility_outlined,
                              color: Colors.white,
                              size: 28,
                              shadows: [
                                Shadow(blurRadius: 10, color: Colors.black45),
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text(
                              compactCount((p['views'] as int?) ?? 0),
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                                fontSize: AppText.label,
                                shadows: [
                                  Shadow(blurRadius: 8, color: Colors.black54),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    _Side(
                      icon: p['liked'] == true
                          ? Icons.favorite_rounded
                          : Icons.favorite_border_rounded,
                      color: p['liked'] == true
                          ? const Color(0xFFFF3B5C)
                          : Colors.white,
                      label: '${p['likes'] ?? 0}',
                      tooltip: t('Like'),
                      onTap: () => _like(),
                    ),
                    _Side(
                      icon: Icons.mode_comment_outlined,
                      label: '${p['comments'] ?? 0}',
                      tooltip: t('Comments'),
                      onTap: _comments,
                    ),
                    _Side(
                      icon: Icons.send_rounded,
                      label: t('Share'),
                      tooltip: t('Share'),
                      onTap: () async {
                        _c?.pause();
                        await sharePost(context, p, widget.session);
                        _resumeIfShown();
                      },
                    ),
                    _Side(
                      icon: p['saved'] == true
                          ? Icons.bookmark_rounded
                          : Icons.bookmark_border_rounded,
                      label: '',
                      tooltip: p['saved'] == true ? t('Unsave') : t('Save'),
                      onTap: _save,
                    ),
                    _Side(
                      icon: Icons.more_horiz_rounded,
                      label: '',
                      tooltip: t('More options'),
                      onTap: _more,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        if (ready)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: SafeArea(
              top: false,
              child: SizedBox(
                height: 14,
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: VideoProgressIndicator(
                    c,
                    allowScrubbing: true,
                    padding: const EdgeInsets.only(top: 10),
                    colors: const VideoProgressColors(
                      playedColor: Colors.white,
                      bufferedColor: Colors.white38,
                      backgroundColor: Colors.white12,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _Side extends StatelessWidget {
  const _Side({
    required this.icon,
    required this.label,
    required this.tooltip,
    required this.onTap,
    this.color = Colors.white,
  });
  final IconData icon;
  final String label;
  final String tooltip;
  final VoidCallback onTap;
  final Color color;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: tooltip,
    child: InkResponse(
      onTap: onTap,
      radius: 30,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 9),
        child: Column(
          children: [
            Icon(
              icon,
              color: color,
              size: 31,
              shadows: const [Shadow(blurRadius: 10, color: Colors.black45)],
            ),
            const SizedBox(height: 3),
            Text(
              label,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w700,
                fontSize: AppText.label,
                shadows: [Shadow(blurRadius: 8, color: Colors.black54)],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// 950, 1.2K, 3.4M – how Instagram writes view counts.
String compactCount(int n) {
  String one(double v) {
    final s = v.toStringAsFixed(v < 10 ? 1 : 0);
    return s.endsWith('.0') ? s.substring(0, s.length - 2) : s;
  }

  if (n >= 1000000) return '${one(n / 1000000)}M';
  if (n >= 1000) return '${one(n / 1000)}K';
  return '$n';
}
