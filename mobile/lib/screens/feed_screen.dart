import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/gestures.dart';

import '../l10n.dart';
import 'comments_sheet.dart';
import 'chats_screen.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart' show DateFormat, NumberFormat;
import 'package:share_plus/share_plus.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';
import 'package:youtube_player_iframe/youtube_player_iframe.dart';

import '../api/api_client.dart';
import '../state/session.dart';
import '../theme.dart';
import '../widgets/blocking.dart';
import '../widgets/common.dart';
import '../widgets/format.dart';
import '../widgets/kit.dart';
import '../widgets/loader.dart';
import '../widgets/motion.dart';
import '../widgets/net_image.dart';
import '../widgets/heart_pop.dart';
import '../util/haptics.dart';
import '../ads.dart';
import '../analytics.dart';
import '../util/feed_cache.dart';
import 'search_screen.dart';
import '../util/video_shrink.dart';
import 'reels_screen.dart';
import 'schedule_call_screen.dart';
import 'edit_profile_screen.dart';
import 'profile_screen.dart' show SettingsScreen;
import '../util/open_link.dart';
import '../util/promote.dart';
import 'qr_screen.dart';
import '../widgets/empty_state.dart';

typedef Post = Map<String, dynamic>;

/// Posts deleted just now somewhere else (for example from the reels), so
/// every list hides them at once.
final deletedNow = ValueNotifier<Set<int>>({});

/// Community feed: short posts with photos from members, like a town square for the Parishad.
class FeedScreen extends StatefulWidget {
  const FeedScreen({
    super.key,
    required this.session,
    this.tag,
    this.standalone = false,
  });
  final Session session;
  final String? tag;

  /// Opened on its own (from a link or notification) rather than as the Community tab: draws
  /// its own page and a back button, like the hashtag page.
  final bool standalone;

  @override
  State<FeedScreen> createState() => _FeedScreenState();
}

class _FeedScreenState extends State<FeedScreen> {
  String _tab = 'for_you';
  final List<Post> _posts = [];
  List<Map<String, dynamic>> _trending = [];
  int? _nextBefore;
  bool _loading = true;
  bool _more = false;
  String? _error;

  ApiClient get api => widget.session.api;

  @override
  void initState() {
    super.initState();
    _load();
  }

  String _query({int? before}) => [
    'tab=$_tab',
    if (widget.tag != null) 'tag=${Uri.encodeQueryComponent(widget.tag!)}',
    if (before != null) 'before=$before',
  ].join('&');

  AdConfig _ads = AdConfig.off;

  /// Saved first page for this member and tab (not for #tag pages).
  String? get _cacheKey {
    final me = widget.session.me?.profile?.memberId;
    if (me == null || widget.tag != null) return null;
    return '${me}_$_tab';
  }

  Future<void> _load() async {
    Ads.load(widget.session).then((c) {
      if (mounted) setState(() => _ads = c);
    });
    // Show the last saved feed straight away while the fresh one loads.
    final key = _cacheKey;
    if (_posts.isEmpty && key != null) {
      final saved = await FeedCache.read(key);
      if (saved != null && saved.isNotEmpty && mounted && _posts.isEmpty) {
        setState(() => _posts.addAll(saved));
      }
    }
    if (!mounted) return;
    setState(() {
      _loading = _posts.isEmpty;
      _error = null;
    });
    try {
      // The feed and the trending tags load at the same time.
      final results = await Future.wait([
        api.getWithMeta('/feed?${_query()}'),
        if (widget.tag == null) api.get('/feed/trending'),
      ]);
      final res = results[0] as Map<String, dynamic>;
      final trending = results.length > 1 ? results[1] as List : const [];
      if (!mounted) return;
      setState(() {
        _posts
          ..clear()
          ..addAll((res['data'] as List).cast<Post>());
        _nextBefore = res['meta']?['next_before'] as int?;
        _trending = trending.cast<Map<String, dynamic>>();
        _loading = false;
      });
      if (key != null) FeedCache.write(key, _posts);
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.message;
          _loading = false;
        });
      }
    }
  }

  Future<void> _loadMore() async {
    if (_more || _nextBefore == null) return;
    setState(() => _more = true);
    try {
      final res = await api.getWithMeta('/feed?${_query(before: _nextBefore)}');
      setState(() {
        _posts.addAll((res['data'] as List).cast<Post>());
        _nextBefore = res['meta']?['next_before'] as int?;
      });
    } on ApiException catch (_) {
      // Keep what is on screen; the next scroll tries again.
    } finally {
      if (mounted) setState(() => _more = false);
    }
  }

  Future<void> _compose({bool photos = false}) async {
    final created = await Navigator.push<Post>(
      context,
      MaterialPageRoute(
        builder: (_) => ComposeScreen(
          session: widget.session,
          initialText: widget.tag != null ? '#${widget.tag} ' : null,
          pickPhotos: photos,
        ),
      ),
    );
    if (created != null) setState(() => _posts.insert(0, created));
  }

  @override
  Widget build(BuildContext context) {
    final me = widget.session.me!;
    final p = me.profile;
    final isTagPage = widget.tag != null;
    final ownPage = isTagPage || widget.standalone;

    final header = <Widget>[
      Row(
        children: [
          if (ownPage) ...[
            CircleIconButton(
              icon: Icons.arrow_back,
              tooltip: t('Back'),
              onTap: () => Navigator.pop(context),
            ),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isTagPage ? 'Hashtag' : t('Community'),
                  style: TextStyle(
                    color: AppColors.muted,
                    fontSize: AppText.small,
                  ),
                ),
                Text(
                  isTagPage ? '#${widget.tag}' : t('What’s happening'),
                  style: TextStyle(
                    fontFamily: 'Anek',
                    fontSize: AppText.page,
                    fontWeight: FontWeight.w800,
                    color: AppColors.ink,
                    height: 1.1,
                  ),
                ),
              ],
            ),
          ),
          // My profile, like Instagram: my photo, top right.
          if (p?.memberId != null && !isTagPage) ...[
            Tooltip(
              message: t('My profile'),
              child: GestureDetector(
                onTap: () => openMember(context, widget.session, p.memberId!),
                child: Container(
                  padding: const EdgeInsets.all(2),
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: SweepGradient(
                      colors: [
                        Color(0xFFF7B23B),
                        AppColors.saffronDeep,
                        Color(0xFFC2185B),
                        Color(0xFFF7B23B),
                      ],
                    ),
                  ),
                  child: Container(
                    padding: const EdgeInsets.all(2),
                    decoration: BoxDecoration(
                      color: AppColors.ground,
                      shape: BoxShape.circle,
                    ),
                    child: Initials(
                      p!.fullName.isNotEmpty ? p.fullName : (me.name ?? ''),
                      photoUrl: p.photoUrl,
                      size: 40,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
          ],
          // New posts start from the + in the bottom menu or the box below.
          ChatIconButton(session: widget.session),
          const SizedBox(width: 8),
          CircleIconButton(
            icon: Icons.search_rounded,
            tooltip: t('Search'),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => SearchScreen(session: widget.session),
              ),
            ),
          ),
        ],
      ),
      const SizedBox(height: 16),
      if (!isTagPage) ...[
        Panel(
          onTap: _compose,
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
          child: Row(
            children: [
              Initials(
                (p?.fullName.isNotEmpty == true
                    ? p!.fullName
                    : (me.name ?? '')),
                photoUrl: p?.photoUrl,
                size: 44,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  t('Share work from your unit…'),
                  style: TextStyle(
                    color: AppColors.muted,
                    fontSize: AppText.body,
                  ),
                ),
              ),
              // Straight to the photo picker (up to 10 photos in one post).
              Semantics(
                button: true,
                label: t('Photos'),
                child: GestureDetector(
                  onTap: () => _compose(photos: true),
                  child: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: AppColors.ground,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.photo_library_outlined,
                      color: AppColors.ink,
                      size: 20,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.none,
          child: Row(
            children: [
              PillChip(
                label: t('For you'),
                icon: Icons.auto_awesome_outlined,
                selected: _tab == 'for_you',
                onTap: () {
                  setState(() => _tab = 'for_you');
                  _posts.clear();
                  _load();
                },
              ),
              const SizedBox(width: 8),
              PillChip(
                label: t('Following'),
                icon: Icons.people_alt_outlined,
                selected: _tab == 'following',
                onTap: () {
                  setState(() => _tab = 'following');
                  _posts.clear();
                  _load();
                },
              ),
              const SizedBox(width: 8),
              PillChip(
                label: t('My prant'),
                icon: Icons.location_city_outlined,
                selected: _tab == 'prant',
                onTap: () {
                  setState(() => _tab = 'prant');
                  _posts.clear();
                  _load();
                },
              ),
              const SizedBox(width: 8),
              PillChip(
                label: t('My vibhag'),
                icon: Icons.groups_2_outlined,
                selected: _tab == 'vibhag',
                onTap: () {
                  setState(() => _tab = 'vibhag');
                  _posts.clear();
                  _load();
                },
              ),
              for (final t in _trending.take(6)) ...[
                const SizedBox(width: 8),
                PillChip(
                  label: '#${t['tag']}',
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => FeedScreen(
                        session: widget.session,
                        tag: t['tag'] as String,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),
      ],
    ];

    Widget body;
    if (_loading) {
      body = ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
        children: [
          ...header,
          const SkeletonList(rows: 2, kind: SkeletonKind.posts),
        ],
      );
    } else {
      body = NotificationListener<ScrollNotification>(
        onNotification: (n) {
          if (n.metrics.pixels > n.metrics.maxScrollExtent - 600) _loadMore();
          return false;
        },
        child: ListView.builder(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          itemCount: header.length + (_posts.isEmpty ? 1 : _posts.length) + 1,
          itemBuilder: (context, i) {
            if (i < header.length) return header[i];
            final j = i - header.length;
            if (_posts.isEmpty && j == 0) {
              return _error != null
                  ? ErrorBanner(_error!)
                  : EmptyNote(
                      _tab == 'following'
                          ? t(
                              'Follow members from their profile to see their posts here.',
                            )
                          : _tab == 'prant'
                          ? t('No posts from your prant yet.')
                          : _tab == 'vibhag'
                          ? t('No posts from your vibhag yet.')
                          : t(
                              'No posts yet. Share what your unit did today – a photo and a few lines is enough.',
                            ),
                    );
            }
            if (j >= _posts.length) {
              return _more
                  ? const Padding(
                      padding: EdgeInsets.all(16),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  : const SizedBox.shrink();
            }
            return Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: FadeSlideIn(
                index: j < 6 ? j : 0,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    PostCard(
                      key: ValueKey(_posts[j]['id']),
                      session: widget.session,
                      post: _posts[j],
                      onRemoved: () => setState(() => _posts.removeAt(j)),
                      onReposted: (p) => setState(() => _posts.insert(0, p)),
                      onUnreposted: (ids) => setState(
                        () => _posts.removeWhere((x) => ids.contains(x['id'])),
                      ),
                    ),
                    // An ad after every N posts (admin → Ads).
                    if (_ads.enabled && (j + 1) % _ads.feedEvery == 0)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: FeedAdSlot(
                          key: ValueKey('ad-slot-$j'),
                          session: widget.session,
                          config: _ads,
                          slot: (j + 1) ~/ _ads.feedEvery - 1,
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        ),
      );
    }

    final content = RefreshIndicator(onRefresh: _load, child: body);
    return ownPage
        ? Scaffold(body: SafeArea(child: content))
        : SafeArea(child: content);
  }
}

/// One post, with its repost or quote, photos and actions.
class PostCard extends StatefulWidget {
  const PostCard({
    super.key,
    required this.session,
    required this.post,
    this.onRemoved,
    this.onReposted,
    this.onUnreposted,
    this.open = true,
  });
  final Session session;
  final Post post;
  final VoidCallback? onRemoved;
  final ValueChanged<Post>? onReposted;

  /// Your repost was undone: these posts (your repost cards) leave the list.
  final ValueChanged<List<int>>? onUnreposted;
  final bool open;

  @override
  State<PostCard> createState() => _PostCardState();
}

class _PostCardState extends State<PostCard> {
  late Post p = widget.post;

  void _onBlocks() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    blockedNow.addListener(_onBlocks);
    deletedNow.addListener(_onBlocks);
  }

  @override
  void dispose() {
    blockedNow.removeListener(_onBlocks);
    deletedNow.removeListener(_onBlocks);
    super.dispose();
  }

  ApiClient get api => widget.session.api;

  /// A plain repost shows the original with a "reposted" line; a quote shows both.
  bool get _plainRepost =>
      p['repost_of'] != null &&
      (p['body'] == null || (p['body'] as String).isEmpty) &&
      (p['photo_urls'] as List).isEmpty &&
      ((p['videos'] as List?) ?? const []).isEmpty;
  Post get _main => _plainRepost ? p['repost_of'] as Post : p;

  void _snack(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _like({bool onlyOn = false}) async {
    final m = _main;
    final was = m['liked'] == true;
    // Double-tap only ever likes.
    if (onlyOn && was) return;
    if (!was && !onlyOn) Haptic.tap();
    setState(() {
      m['liked'] = !was;
      m['likes'] = (m['likes'] as int) + (was ? -1 : 1);
    });
    try {
      final r =
          await api.post('/posts/${m['id']}/like') as Map<String, dynamic>;
      setState(() {
        m['liked'] = r['liked'];
        m['likes'] = r['likes_count'];
      });
    } on ApiException catch (e) {
      setState(() {
        m['liked'] = was;
        m['likes'] = (m['likes'] as int) + (was ? 1 : -1);
      });
      _snack(e.message);
    }
  }

  /// Save to my private Saved list (shown on my profile).
  Future<void> _save() async {
    final m = _main;
    final was = m['saved'] == true;
    if (!was) Haptic.confirm();
    setState(() => m['saved'] = !was);
    try {
      final r =
          await api.post('/posts/${m['id']}/save') as Map<String, dynamic>;
      if (!mounted) return;
      setState(() => m['saved'] = r['saved'] == true);
      _snack(
        r['saved'] == true
            ? t('Saved to your profile.')
            : t('Removed from saved.'),
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => m['saved'] = was);
      _snack(e.message);
    }
  }

  Future<void> _repost() async {
    final m = _main;
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (m['reposted'] == true)
              ListTile(
                leading: Icon(Icons.undo_rounded, color: AppColors.bad),
                title: Text(
                  t('Undo repost'),
                  style: TextStyle(color: AppColors.bad),
                ),
                subtitle: Text(t('Remove it from your followers\' feed')),
                onTap: () => Navigator.pop(ctx, 'undo'),
              )
            else
              ListTile(
                leading: const Icon(Icons.repeat),
                title: Text(t('Repost')),
                subtitle: Text(t('Share it with your followers as it is')),
                onTap: () => Navigator.pop(ctx, 'repost'),
              ),
            ListTile(
              leading: const Icon(Icons.edit_note),
              title: Text(t('Quote')),
              subtitle: Text(t('Add your own words on top')),
              onTap: () => Navigator.pop(ctx, 'quote'),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (choice == null || !mounted) return;
    if (choice == 'undo') {
      try {
        final r = await api.delete(
          '/posts/${m['id']}/repost',
        ) as Map<String, dynamic>;
        setState(() {
          m['reposted'] = false;
          m['reposts'] = r['reposts'];
        });
        widget.onUnreposted?.call(
          ((r['removed_ids'] as List?) ?? const []).cast<int>(),
        );
        _snack(t('Repost removed'));
      } on ApiException catch (e) {
        _snack(e.message);
      }
      return;
    }
    if (choice == 'quote') {
      final created = await Navigator.push<Post>(
        context,
        MaterialPageRoute(
          builder: (_) => ComposeScreen(session: widget.session, quote: m),
        ),
      );
      if (created != null) {
        setState(() => m['reposts'] = (m['reposts'] as int) + 1);
        widget.onReposted?.call(created);
      }
      return;
    }
    try {
      final created = await api.post('/posts', {
        'repost_of_id': m['id'],
        'audience': 'members',
      }) as Post;
      setState(() {
        m['reposted'] = true;
        m['reposts'] = (m['reposts'] as int) + 1;
      });
      widget.onReposted?.call(created);
      _snack(t('Reposted'));
    } on ApiException catch (e) {
      _snack(e.message);
    }
  }

  Future<void> _menu() async {
    final mine = p['is_mine'] == true;
    final authorId = _main['author']?['member_id'] as String?;
    final authorName = (_main['author']?['name'] ?? '') as String;
    final theirs = _main['is_mine'] != true && authorId != null;
    final promoOpen = mine && await promotionsOpen(widget.session);
    if (!mounted) return;
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(Icons.person_outline),
              title: Text(t('View profile')),
              onTap: () => Navigator.pop(ctx, 'profile'),
            ),
            if (mine && promoOpen)
              ListTile(
                leading: Icon(
                  Icons.rocket_launch_outlined,
                  color: AppColors.saffron,
                ),
                title: Text(t('Boost post')),
                subtitle: Text(t('Show it to more people across Bharat')),
                onTap: () => Navigator.pop(ctx, 'boost'),
              ),
            // Plain reposts have no text of their own to edit.
            if (mine && !(p['repost_of'] != null && (p['body'] ?? '') == ''))
              ListTile(
                leading: Icon(Icons.edit_outlined),
                title: Text(t('Edit text')),
                subtitle: Text(t('Photos and videos stay as they are')),
                onTap: () => Navigator.pop(ctx, 'edit'),
              ),
            if (mine)
              ListTile(
                leading: Icon(Icons.delete_outline, color: AppColors.bad),
                title: Text(
                  t('Delete post'),
                  style: TextStyle(color: AppColors.bad),
                ),
                onTap: () => Navigator.pop(ctx, 'delete'),
              )
            else
              ListTile(
                leading: Icon(Icons.flag_outlined),
                title: Text(t('Report post')),
                subtitle: Text(t('Your name is not shown to the author')),
                onTap: () => Navigator.pop(ctx, 'report'),
              ),
            if (theirs)
              ListTile(
                leading: Icon(Icons.block, color: AppColors.bad),
                title: Text(
                  t('Block {name}', {'name': authorName}),
                  style: TextStyle(color: AppColors.bad),
                ),
                subtitle: Text(t('Hide all their posts and comments')),
                onTap: () => Navigator.pop(ctx, 'block'),
              ),
            SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (!mounted || action == null) return;
    if (action == 'boost') {
      await openPromote(
        context,
        widget.session,
        kind: 'post',
        postId: p['id'] as int,
      );
      return;
    }
    if (action == 'edit') {
      final updated = await editPostText(context, widget.session, p);
      if (updated != null && mounted) {
        setState(() {
          p['body'] = updated['body'];
          p['edited_at'] = updated['edited_at'];
        });
        _snack(t('Post updated'));
      }
      return;
    }
    if (action == 'profile') {
      openMember(
        context,
        widget.session,
        _main['author']['member_id'] as String,
      );
    } else if (action == 'delete') {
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
              child: Text(t('Delete')),
            ),
          ],
        ),
      );
      if (ok != true) return;
      try {
        await api.delete('/posts/${p['id']}');
        widget.onRemoved?.call();
        _snack(t('Post deleted'));
      } on ApiException catch (e) {
        _snack(e.message);
      }
    } else if (action == 'report') {
      if (!mounted) return;
      await reportPost(
        context,
        widget.session,
        _main['id'] as int,
        memberId: theirs ? authorId : null,
        name: authorName,
      );
    } else if (action == 'block' && authorId != null) {
      await blockMember(context, widget.session, authorId, authorName);
    }
  }

  void _open() async {
    if (!widget.open) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) =>
            PostScreen(session: widget.session, id: _main['id'] as int),
      ),
    );
  }

  /// The author's profile page (people without a member ID yet have none).
  void _openAuthor(Map<String, dynamic> post) {
    final id = post['author']?['member_id'] as String?;
    if (id != null) openMember(context, widget.session, id);
  }

  @override
  Widget build(BuildContext context) {
    final m = _main;
    // Blocked or deleted just now: hide at once (the server leaves them out from now on).
    if (deletedNow.value.contains(p['id']) ||
        deletedNow.value.contains(m['id']) ||
        isBlocked(p['author']?['member_id'] as String?) ||
        isBlocked(m['author']?['member_id'] as String?) ||
        isBlocked(
          (p['repost_of'] as Post?)?['author']?['member_id'] as String?,
        )) {
      return SizedBox.shrink();
    }
    final quote = !_plainRepost && p['repost_of'] != null
        ? p['repost_of'] as Post
        : null;

    return Panel(
      onTap: widget.open ? _open : null,
      padding: EdgeInsets.fromLTRB(16, 14, 8, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (p['boosted'] == true)
            Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Container(
                padding: EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.soft(0xFFFFF4E5),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.rocket_launch_outlined,
                      size: 14,
                      color: Color(0xFFB45309),
                    ),
                    SizedBox(width: 5),
                    Text(
                      t('Boosted'),
                      style: TextStyle(
                        color: Color(0xFFB45309),
                        fontWeight: FontWeight.w800,
                        fontSize: AppText.label,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (_plainRepost)
            Padding(
              padding: EdgeInsets.only(left: 30, bottom: 6),
              child: Row(
                children: [
                  Icon(Icons.repeat, size: 15, color: AppColors.muted),
                  SizedBox(width: 6),
                  GestureDetector(
                    onTap: () => _openAuthor(p),
                    child: Text(
                      '${p['is_mine'] == true ? t('You') : p['author']['name']} reposted',
                      style: TextStyle(
                        color: AppColors.muted,
                        fontSize: AppText.small,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              GestureDetector(
                onTap: () => _openAuthor(m),
                // Saffron-to-maroon ring around the author's photo.
                child: Container(
                  padding: EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      colors: [Color(0xFFF59A2E), AppColors.maroon],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                  ),
                  child: Container(
                    padding: EdgeInsets.all(1.5),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      shape: BoxShape.circle,
                    ),
                    child: Initials(
                      m['author']['name'] as String,
                      photoUrl: m['author']['photo_url'] as String?,
                      size: 41,
                    ),
                  ),
                ),
              ),
              SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    PostAuthorLine(
                      post: m,
                      session: widget.session,
                      onAuthor: () => _openAuthor(m),
                      onChanged: () => setState(() {}),
                    ),
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            [
                              m['author']['place'],
                              ago(m['at'] as String),
                              if (m['edited_at'] != null) t('Edited'),
                            ].whereType<String>().join(' · '),
                            style: TextStyle(
                              color: AppColors.muted,
                              fontSize: AppText.small,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (m['audience'] != 'members') ...[
                          SizedBox(width: 6),
                          Icon(
                            m['audience'] == 'area'
                                ? Icons.place_outlined
                                : Icons.grid_view_rounded,
                            size: 13,
                            color: AppColors.muted,
                          ),
                          SizedBox(width: 2),
                          Flexible(
                            child: Text(
                              m['audience_label'] as String,
                              style: TextStyle(
                                color: AppColors.muted,
                                fontSize: AppText.small,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: t('More'),
                icon: Icon(Icons.more_horiz, color: AppColors.muted),
                onPressed: _menu,
              ),
            ],
          ),
          Padding(
            padding: EdgeInsets.only(right: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (m['hidden'] == true) PostStatusBanner(m),
                if ((m['body'] as String?)?.isNotEmpty == true) ...[
                  SizedBox(height: 10),
                  PostText(m['body'] as String, session: widget.session),
                ],
                if ((m['photo_urls'] as List).isNotEmpty) ...[
                  SizedBox(height: 10),
                  HeartPop(
                    onLike: () => _like(onlyOn: true),
                    child: PhotoGrid(
                      (m['photo_urls'] as List).cast<String>(),
                      thumbs: (m['thumb_urls'] as List?)?.cast<String>(),
                    ),
                  ),
                ],
                if (((m['videos'] as List?) ?? []).isNotEmpty) ...[
                  SizedBox(height: 10),
                  HeartPop(
                    onLike: () => _like(onlyOn: true),
                    child: PostVideo(
                      (m['videos'] as List).first as Map<String, dynamic>,
                      post: m,
                      session: widget.session,
                    ),
                  ),
                ],
                if (quote != null) ...[
                  SizedBox(height: 10),
                  _Quoted(post: quote, session: widget.session),
                ],
                if (m['my_tag'] == 'pending') ...[
                  SizedBox(height: 10),
                  TagRequestBar(
                    post: m,
                    session: widget.session,
                    onChanged: () => setState(() {}),
                  ),
                ],
              ],
            ),
          ),
          SizedBox(height: 4),
          Row(
            children: [
              _Act(
                icon: Icons.chat_bubble_outline,
                count: m['comments'] as int,
                tooltip: t('Reply'),
                onTap: () => openComments(
                  context,
                  widget.session,
                  m['id'] as int,
                  onCount: (n) {
                    if (mounted) setState(() => m['comments'] = n);
                  },
                ),
              ),
              _Act(
                icon: Icons.repeat,
                count: m['reposts'] as int,
                active: m['reposted'] == true,
                color: AppColors.ok,
                tooltip: t('Repost'),
                onTap: _repost,
              ),
              _Act(
                icon: m['liked'] == true
                    ? Icons.favorite
                    : Icons.favorite_border,
                count: m['likes'] as int,
                active: m['liked'] == true,
                color: AppColors.bad,
                tooltip: m['liked'] == true ? 'Unlike' : t('Like'),
                onTap: _like,
              ),
              if (m['hidden'] != true)
                _Act(
                  icon: Icons.share_outlined,
                  count: 0,
                  tooltip: t('Share'),
                  onTap: () => sharePost(context, m, widget.session),
                ),
              if (m['hidden'] != true) ...[
                Spacer(),
                _Act(
                  icon: m['saved'] == true
                      ? Icons.bookmark_rounded
                      : Icons.bookmark_border_rounded,
                  count: 0,
                  active: m['saved'] == true,
                  color: AppColors.saffronDeep,
                  tooltip: m['saved'] == true ? t('Unsave') : t('Save'),
                  onTap: _save,
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _Act extends StatelessWidget {
  _Act({
    required this.icon,
    required this.count,
    required this.tooltip,
    required this.onTap,
    this.active = false,
    Color? color,
  }) : color = color ?? AppColors.ink;
  final IconData icon;
  final int count;
  final bool active;
  final Color color;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = active ? color : AppColors.inkSoft;
    // A soft pill per action (Bharat look); tinted when on.
    final bg = active
        ? color.withValues(alpha: AppColors.dark ? 0.2 : 0.11)
        : (AppColors.dark ? const Color(0x14FFFFFF) : const Color(0xFFFBF3EA));
    return Padding(
      padding: const EdgeInsets.only(right: 8, top: 4, bottom: 4),
      child: Tooltip(
        message: tooltip,
        child: Material(
          color: bg,
          shape: const StadiumBorder(),
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: onTap,
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: count == 0 ? 9 : 12,
                vertical: 7,
              ),
              child: Row(
                children: [
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 220),
                    transitionBuilder: (child, a) => ScaleTransition(
                      scale: Tween(begin: 0.6, end: 1.0).animate(
                        CurvedAnimation(parent: a, curve: Curves.easeOutBack),
                      ),
                      child: child,
                    ),
                    child: Icon(
                      icon,
                      key: ValueKey('$icon$active'),
                      size: 20,
                      color: c,
                    ),
                  ),
                  if (count != 0) ...[
                    const SizedBox(width: 6),
                    Text(
                      '$count',
                      style: TextStyle(
                        color: c,
                        fontWeight: FontWeight.w700,
                        fontSize: AppText.small,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Quoted extends StatelessWidget {
  const _Quoted({required this.post, required this.session});
  final Post post;
  final Session session;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: () => Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => PostScreen(session: session, id: post['id'] as int),
      ),
    ),
    child: Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.ground,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              GestureDetector(
                onTap: post['author']['member_id'] == null
                    ? null
                    : () => openMember(
                        context,
                        session,
                        post['author']['member_id'] as String,
                      ),
                child: Initials(
                  post['author']['name'] as String,
                  photoUrl: post['author']['photo_url'] as String?,
                  size: 24,
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: NameWithBadge(
                  post['author']['name'] as String,
                  verified: post['author']['verified'] == true,
                  badgeSize: 14,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: AppText.small,
                  ),
                ),
              ),
              Text(
                ' · ${ago(post['at'] as String)}${post['edited_at'] != null ? ' · ${t('Edited')}' : ''}',
                style: TextStyle(
                  color: AppColors.muted,
                  fontSize: AppText.label,
                ),
              ),
            ],
          ),
          if ((post['body'] as String?)?.isNotEmpty == true) ...[
            const SizedBox(height: 6),
            Text(
              post['body'] as String,
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
            ),
          ],
          if ((post['photo_urls'] as List).isNotEmpty) ...[
            const SizedBox(height: 8),
            PhotoGrid(
              (post['photo_urls'] as List).cast<String>(),
              height: 140,
              thumbs: (post['thumb_urls'] as List?)?.cast<String>(),
            ),
          ],
          if (((post['videos'] as List?) ?? const []).isNotEmpty) ...[
            const SizedBox(height: 8),
            PostVideo(
              (post['videos'] as List).first as Map<String, dynamic>,
              height: 140,
              post: post,
              session: session,
            ),
          ],
        ],
      ),
    ),
  );
}

/// Body text with #hashtags in saffron; tapping one opens that tag.
class PostText extends StatefulWidget {
  const PostText(
    this.text, {
    super.key,
    required this.session,
    this.size = 15.5,
  });
  final String text;
  final Session session;
  final double size;

  @override
  State<PostText> createState() => _PostTextState();
}

class _PostTextState extends State<PostText> {
  final _recognizers = <TapGestureRecognizer>[];

  @override
  void dispose() {
    for (final r in _recognizers) {
      r.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();
    final spans = <InlineSpan>[];
    final re = RegExp(r'#[\p{L}\p{M}\p{N}_]{2,40}', unicode: true);
    var last = 0;
    for (final m in re.allMatches(widget.text)) {
      if (m.start > last) {
        spans.add(TextSpan(text: widget.text.substring(last, m.start)));
      }
      final tag = m.group(0)!.substring(1).toLowerCase();
      final r = TapGestureRecognizer()
        ..onTap = () => Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => FeedScreen(session: widget.session, tag: tag),
          ),
        );
      _recognizers.add(r);
      spans.add(
        TextSpan(
          text: m.group(0),
          style: TextStyle(
            color: AppColors.saffronInk,
            fontWeight: FontWeight.w600,
          ),
          recognizer: r,
        ),
      );
      last = m.end;
    }
    if (last < widget.text.length) {
      spans.add(TextSpan(text: widget.text.substring(last)));
    }
    return Text.rich(
      TextSpan(children: spans),
      style: TextStyle(
        fontSize: widget.size,
        height: 1.45,
        color: AppColors.ink,
      ),
    );
  }
}

/// Shares a post through the phone's share sheet (WhatsApp, Telegram, …).
/// Shares only the post's link: WhatsApp and others build the preview (author, text, photo)
/// from the page itself.
/// Share a post: WhatsApp, Facebook, X, Telegram, Instagram and Copy link
/// first (like Instagram's share sheet), then "More" for every other app.
Future<void> sharePost(BuildContext context, Post m, [Session? session]) async {
  final url =
      m['share_url'] as String? ??
      'https://abvpconnect.org/community/post/${m['id']}';
  final body = ((m['body'] as String?) ?? '').trim();
  final who = (m['author']?['name'] as String?) ?? 'ABVP Connect';
  final text = body.isEmpty
      ? '$who on ABVP Connect'
      : '$who: ${body.length > 120 ? '${body.substring(0, 120)}…' : body}';
  final enc = Uri.encodeComponent;
  Future<void> open(String link, String to) async {
    Analytics.event('share', {'content_type': 'post', 'method': to});
    await launchUrl(Uri.parse(link), mode: LaunchMode.externalApplication);
  }

  Future<void> copy() async {
    await Clipboard.setData(ClipboardData(text: url));
    Analytics.event('share', {'content_type': 'post', 'method': 'copy'});
  }

  void snack(String msg) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    }
  }

  final choice = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 14),
              child: Text(
                t('Share to'),
                style: const TextStyle(
                  fontFamily: 'Anek',
                  fontSize: AppText.title,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  if (session != null && ChatBadge.enabled.value)
                    _ShareTarget(
                      label: t('Send in chat'),
                      color: AppColors.saffron,
                      icon: const Icon(Icons.send_rounded, color: Colors.white),
                      onTap: () => Navigator.pop(ctx, 'chat'),
                    ),
                  _ShareTarget(
                    label: 'WhatsApp',
                    color: const Color(0xFF25D366),
                    icon: const Icon(Icons.chat, color: Colors.white),
                    onTap: () => Navigator.pop(ctx, 'whatsapp'),
                  ),
                  _ShareTarget(
                    label: t('Facebook'),
                    color: const Color(0xFF1877F2),
                    icon: const Icon(Icons.facebook, color: Colors.white),
                    onTap: () => Navigator.pop(ctx, 'facebook'),
                  ),
                  _ShareTarget(
                    label: 'X',
                    color: Colors.black,
                    icon: const Text(
                      '𝕏',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: AppText.section,
                      ),
                    ),
                    onTap: () => Navigator.pop(ctx, 'x'),
                  ),
                  _ShareTarget(
                    label: 'Telegram',
                    color: const Color(0xFF229ED9),
                    icon: const Icon(Icons.telegram, color: Colors.white),
                    onTap: () => Navigator.pop(ctx, 'telegram'),
                  ),
                  _ShareTarget(
                    label: t('Instagram'),
                    gradient: const LinearGradient(
                      begin: Alignment.bottomLeft,
                      end: Alignment.topRight,
                      colors: [
                        Color(0xFFF58529),
                        Color(0xFFDD2A7B),
                        Color(0xFF8134AF),
                      ],
                    ),
                    icon: const InstagramGlyph(size: 24),
                    onTap: () => Navigator.pop(ctx, 'instagram'),
                  ),
                  _ShareTarget(
                    label: t('Copy link'),
                    color: AppColors.ground,
                    icon: Icon(Icons.link_rounded, color: AppColors.ink),
                    onTap: () => Navigator.pop(ctx, 'copy'),
                  ),
                  _ShareTarget(
                    label: t('More'),
                    color: AppColors.ground,
                    icon: Icon(Icons.more_horiz_rounded, color: AppColors.ink),
                    onTap: () => Navigator.pop(ctx, 'more'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
  if (choice == 'chat' && session != null && context.mounted) {
    await sendPostInChat(context, session, m['id'] as int);
    return;
  }
  try {
    switch (choice) {
      case 'whatsapp':
        await open('https://wa.me/?text=${enc('$text\n$url')}', 'whatsapp');
      case 'facebook':
        await open(
          'https://www.facebook.com/sharer/sharer.php?u=${enc(url)}',
          'facebook',
        );
      case 'x':
        await open(
          'https://twitter.com/intent/tweet?text=${enc(text)}&url=${enc(url)}',
          'x',
        );
      case 'telegram':
        await open(
          'https://t.me/share/url?url=${enc(url)}&text=${enc(text)}',
          'telegram',
        );
      case 'instagram':
        // Instagram has no "share a link" page: copy it and open Instagram.
        await copy();
        snack(t('Link copied. Paste it in Instagram.'));
        await open('https://www.instagram.com/', 'instagram');
      case 'copy':
        await copy();
        snack(t('Link copied'));
      case 'more':
        Analytics.event('share', {'content_type': 'post', 'method': 'more'});
        await SharePlus.instance.share(ShareParams(uri: Uri.parse(url)));
    }
  } catch (_) {
    // The app is not installed and no browser opened: copy the link instead.
    await copy();
    snack(t('Link copied'));
  }
}

class _ShareTarget extends StatelessWidget {
  const _ShareTarget({
    required this.label,
    required this.icon,
    required this.onTap,
    this.color,
    this.gradient,
  });
  final String label;
  final Widget icon;
  final VoidCallback onTap;
  final Color? color;
  final Gradient? gradient;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 76,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            children: [
              Container(
                width: 54,
                height: 54,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: color,
                  gradient: gradient,
                  shape: BoxShape.circle,
                ),
                child: icon,
              ),
              const SizedBox(height: 6),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: AppText.label),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A post's video: a YouTube thumbnail, an uploaded clip (its first frame, playing silently on
/// screen; tap for full-screen reels) or a link.
class PostVideo extends StatelessWidget {
  const PostVideo(
    this.v, {
    super.key,
    this.height = 200,
    this.post,
    this.session,
  });
  final Map<String, dynamic> v;
  final double height;

  /// With these, tapping an uploaded clip opens the reels (like, comment, share, follow).
  final Post? post;
  final Session? session;

  @override
  Widget build(BuildContext context) {
    final kind = v['kind'] as String? ?? 'link';
    final thumb = v['thumb_url'] as String?;
    final url = v['url'] as String? ?? '';
    if (kind == 'file' && url.isNotEmpty) {
      return FeedVideo(url: url, post: post, session: session, height: height);
    }
    if (kind == 'link') {
      return InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => openLink(url),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppColors.ground,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
              const Icon(Icons.link_rounded, color: AppColors.saffronDeep),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  url.replaceFirst(RegExp(r'^https?://'), ''),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    color: AppColors.saffronDeep,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }
    return GestureDetector(
      // Uploaded clips and YouTube videos both play here, inside the app.
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(
          fullscreenDialog: true,
          builder: (_) => kind == 'youtube' && v['youtube_id'] != null
              ? YouTubeScreen(id: v['youtube_id'] as String, url: url)
              : VideoPlayerScreen(url: url),
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Container(
          height: height,
          width: double.infinity,
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF2A2D3A), Color(0xFF14161F)],
            ),
            image: thumb != null
                ? DecorationImage(
                    image: netImageProvider(thumb, decodeWidth: 720),
                    fit: BoxFit.cover,
                  )
                : null,
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              Container(
                width: 58,
                height: 58,
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.play_arrow_rounded,
                  size: 36,
                  color: kind == 'youtube'
                      ? const Color(0xFFE62117)
                      : AppColors.saffronDeep,
                ),
              ),
              Positioned(
                left: 10,
                top: 10,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: kind == 'youtube'
                        ? const Color(0xFFE62117)
                        : Colors.black54,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    kind == 'youtube' ? 'YouTube' : t('Video'),
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      fontSize: AppText.label,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Plays a YouTube video inside the app (no jump to the YouTube app or browser).
class YouTubeScreen extends StatefulWidget {
  const YouTubeScreen({
    super.key,
    required this.id,
    required this.url,
    this.live = false,
    this.viewers,
  });
  final String id;
  final String url;

  /// Live only: asks the server how many are watching (also counts this phone).
  final Future<int?> Function()? viewers;

  /// Live stream: opens straight in full screen (sideways). A bigger player
  /// lets YouTube send a sharper picture. No "open in YouTube" button.
  final bool live;

  @override
  State<YouTubeScreen> createState() => _YouTubeScreenState();
}

class _YouTubeScreenState extends State<YouTubeScreen> {
  late final YoutubePlayerController _c =
      YoutubePlayerController.fromVideoId(
        videoId: widget.id,
        autoPlay: true,
        params: const YoutubePlayerParams(
          showFullscreenButton: true,
          strictRelatedVideos: true,
          // We don't use the playing position, so the player reports it once a
          // second instead of 10 times: less work while the video and sound play.
          videoStateUpdateInterval: 1000,
        ),
      )..setFullScreenListener((on) {
        if (mounted) setState(() => _full = on);
        // Turning the phone itself already rotates; lock only for the expand button.
        if (_c.value.fullScreenOption.locked) {
          _rotate(on);
        } else {
          SystemChrome.setEnabledSystemUIMode(
            on ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
          );
        }
      });
  bool _full = false;
  int? _watching;
  Timer? _ping;

  Future<void> _count() async {
    final n = await widget.viewers?.call();
    if (mounted && n != null) setState(() => _watching = n);
  }

  @override
  void initState() {
    super.initState();
    if (widget.viewers != null) {
      _count();
      _ping = Timer.periodic(const Duration(seconds: 30), (_) => _count());
    }
    if (widget.live) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _c.enterFullScreen();
      });
    }
  }

  /// Expand turns the screen sideways and hides the status bar, like YouTube;
  /// leaving full screen brings the app back upright.
  static void _rotate(bool full) {
    if (full) {
      SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    } else {
      SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.portraitUp,
      ]);
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
  }

  /// Leaves full screen first (the player blocks going back while full).
  Future<void> _close() async {
    if (_full) {
      _c.exitFullScreen();
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    if (mounted) Navigator.pop(context);
  }

  @override
  void dispose() {
    _ping?.cancel();
    if (_full) _rotate(false);
    // Back to the app's normal rotation rules.
    SystemChrome.setPreferredOrientations(const []);
    _c.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: lightStatusBar,
    child: Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Stack(
          children: [
            Center(
              child: YoutubePlayer(
                controller: _c,
                // Full screen: a ✕ in the corner closes the video straight away.
                controlsBuilder: (context, full) => full
                    ? SafeArea(
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              CircleIconButton(
                                icon: Icons.close,
                                tooltip: t('Close'),
                                dark: true,
                                onTap: _close,
                              ),
                              const Spacer(),
                              if (widget.live) _LiveBadge(watching: _watching),
                            ],
                          ),
                        ),
                      )
                    : const SizedBox.shrink(),
              ),
            ),
            if (!_full)
              Padding(
                padding: const EdgeInsets.all(12),
                child: CircleIconButton(
                  icon: Icons.close,
                  tooltip: t('Close'),
                  dark: true,
                  onTap: () => Navigator.pop(context),
                ),
              ),
            if (!_full && widget.live)
              Positioned(
                right: 12,
                top: 16,
                child: _LiveBadge(watching: _watching),
              ),
            if (!_full && !widget.live)
              Positioned(
                right: 12,
                top: 12,
                child: TextButton.icon(
                  style: TextButton.styleFrom(foregroundColor: Colors.white70),
                  onPressed: () => launchUrl(
                    Uri.parse(widget.url),
                    mode: LaunchMode.externalApplication,
                  ),
                  icon: const Icon(Icons.open_in_new_rounded, size: 18),
                  label: const Text('YouTube'),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

/// "● LIVE · 1,234 watching" on the Live player.
class _LiveBadge extends StatelessWidget {
  const _LiveBadge({required this.watching});
  final int? watching;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.black54,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: const Color(0xFFE53935),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              t('LIVE'),
              style: const TextStyle(
                color: Colors.white,
                fontSize: AppText.xs,
                fontWeight: FontWeight.w800,
                letterSpacing: .5,
              ),
            ),
          ),
          if (watching != null) ...[
            const SizedBox(width: 8),
            const Icon(Icons.visibility_rounded, color: Colors.white, size: 15),
            const SizedBox(width: 4),
            Text(
              t('{n} watching', {'n': _compact(watching!)}),
              style: const TextStyle(
                color: Colors.white,
                fontSize: AppText.label,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ],
      ),
    ),
  );

  /// 1234 → 1.2K, 25600 → 25.6K, 1200000 → 1.2M.
  static String _compact(int n) {
    String one(double v) =>
        v.toStringAsFixed(v < 10 ? 1 : 0).replaceAll('.0', '');
    if (n >= 1000000) return '${one(n / 1000000)}M';
    if (n >= 1000) return '${one(n / 1000)}K';
    return '$n';
  }
}

/// Plays an uploaded post video inside the app: tap to pause, drag the bar to seek.
class VideoPlayerScreen extends StatefulWidget {
  const VideoPlayerScreen({super.key, required this.url});
  final String url;

  @override
  State<VideoPlayerScreen> createState() => _VideoPlayerScreenState();
}

class _VideoPlayerScreenState extends State<VideoPlayerScreen> {
  late final VideoPlayerController _c;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _c = VideoPlayerController.networkUrl(Uri.parse(widget.url))
      ..initialize()
          .then((_) {
            if (!mounted) return;
            setState(() {});
            _c.play();
          })
          .catchError((_) {
            if (mounted) setState(() => _failed = true);
          });
    _c.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  String _time(Duration d) =>
      '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final v = _c.value;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: lightStatusBar,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          child: Stack(
            children: [
              Center(
                child: _failed
                    ? Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              t('This video could not be played here.'),
                              style: const TextStyle(color: Colors.white),
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 12),
                            FilledButton(
                              onPressed: () => launchUrl(
                                Uri.parse(widget.url),
                                mode: LaunchMode.externalApplication,
                              ),
                              child: Text(t('Open in browser')),
                            ),
                          ],
                        ),
                      )
                    : !v.isInitialized
                    ? const CircularProgressIndicator(color: Colors.white)
                    : GestureDetector(
                        onTap: () => v.isPlaying ? _c.pause() : _c.play(),
                        child: AspectRatio(
                          aspectRatio: v.aspectRatio,
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              VideoPlayer(_c),
                              if (!v.isPlaying)
                                Container(
                                  width: 64,
                                  height: 64,
                                  decoration: BoxDecoration(
                                    color: AppColors.surface,
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Icon(
                                    Icons.play_arrow_rounded,
                                    size: 40,
                                    color: Colors.black,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
              ),
              Padding(
                padding: const EdgeInsets.all(12),
                child: CircleIconButton(
                  icon: Icons.close,
                  tooltip: t('Close'),
                  dark: true,
                  onTap: () => Navigator.pop(context),
                ),
              ),
              if (v.isInitialized)
                Positioned(
                  left: 16,
                  right: 16,
                  bottom: 16,
                  child: Row(
                    children: [
                      Text(
                        _time(v.position),
                        style: const TextStyle(color: Colors.white),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: VideoProgressIndicator(
                          _c,
                          allowScrubbing: true,
                          colors: const VideoProgressColors(
                            playedColor: AppColors.saffron,
                            bufferedColor: Colors.white38,
                            backgroundColor: Colors.white12,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        _time(v.duration),
                        style: const TextStyle(color: Colors.white),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A post's photos, always whole (never cropped): one photo at its own shape, several as a
/// swipeable strip with a counter and dots. A soft blurred copy fills any space around a photo.
class PhotoGrid extends StatefulWidget {
  const PhotoGrid(this.urls, {super.key, this.height = 220, this.thumbs});
  final List<String> urls;

  /// Small feed copies (same order); tapping opens the full photos.
  final List<String>? thumbs;
  final double height;

  @override
  State<PhotoGrid> createState() => _PhotoGridState();
}

class _PhotoGridState extends State<PhotoGrid> {
  int _at = 0;

  void _open(int i) => Navigator.push(
    context,
    PageRouteBuilder(
      opaque: false,
      pageBuilder: (_, _, _) => _PhotoViewer(urls: widget.urls, index: i),
      transitionsBuilder: (_, a, _, child) =>
          FadeTransition(opacity: a, child: child),
    ),
  );

  Widget _photo(int i, {bool fill = false}) {
    final t = widget.thumbs;
    final url = t != null && i < t.length && t[i].isNotEmpty
        ? t[i]
        : widget.urls[i];
    Widget broken() => Container(
      height: widget.height,
      color: AppColors.line,
      alignment: Alignment.center,
      child: Icon(Icons.broken_image_outlined, color: AppColors.muted),
    );
    return GestureDetector(
      onTap: () => _open(i),
      child: Stack(
        fit: fill ? StackFit.expand : StackFit.loose,
        alignment: Alignment.center,
        children: [
          // A soft backdrop behind photos that do not fill the box: the same
          // photo decoded tiny and stretched looks blurred and costs almost
          // nothing (a real blur filter made scrolling stutter).
          Positioned.fill(
            child: Opacity(
              opacity: 0.45,
              child: NetImage(
                url,
                fit: BoxFit.cover,
                decodeWidth: 24,
                filterQuality: FilterQuality.low,
              ),
            ),
          ),
          NetImage(
            url,
            width: fill ? null : double.infinity,
            fit: BoxFit.contain,
            error: broken(),
            placeholder: Container(
              height: widget.height,
              color: AppColors.ground,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final n = widget.urls.length;
    if (n == 0) return const SizedBox.shrink();
    final Widget body;
    if (n == 1) {
      body = ConstrainedBox(
        constraints: BoxConstraints(maxHeight: widget.height * 2),
        child: _photo(0),
      );
    } else {
      body = SizedBox(
        height: widget.height * 1.45,
        child: Stack(
          children: [
            PageView.builder(
              itemCount: n,
              onPageChanged: (i) => setState(() => _at = i),
              itemBuilder: (_, i) => _photo(i, fill: true),
            ),
            Positioned(
              top: 10,
              right: 10,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.6),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  '${_at + 1}/$n',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                    fontSize: AppText.label,
                  ),
                ),
              ),
            ),
            Positioned(
              bottom: 10,
              left: 0,
              right: 0,
              child: IgnorePointer(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (var i = 0; i < n; i++)
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        margin: const EdgeInsets.symmetric(horizontal: 2.5),
                        width: i == _at ? 16 : 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(
                            alpha: i == _at ? 1 : 0.6,
                          ),
                          borderRadius: BorderRadius.circular(6),
                          boxShadow: const [
                            BoxShadow(color: Colors.black38, blurRadius: 2),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: ColoredBox(color: AppColors.soft(0xFFF3EEE8), child: body),
    );
  }
}

/// On the author's own post that others cannot see: waiting for approval, not approved (with the
/// admin's reason), hidden by an admin, or hidden after reports.
class PostStatusBanner extends StatelessWidget {
  const PostStatusBanner(this.m, {super.key});
  final Map<String, dynamic> m;

  @override
  Widget build(BuildContext context) {
    final st =
        (m['status'] as String?) ??
        (m['pending'] == true ? 'pending' : 'review');
    final waiting = st == 'pending';
    final label = switch (st) {
      'pending' => t('Waiting for approval · only you can see it'),
      'rejected' => t('Not approved by an admin · only you can see it'),
      'hidden' => t('Hidden by an admin · only you can see it'),
      _ => t('Hidden after reports · waiting for review'),
    };
    final reason = waiting ? null : m['status_reason'] as String?;
    final ink = waiting ? AppColors.saffronInk : const Color(0xFFA32020);
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: waiting ? AppColors.saffronSoft : AppColors.soft(0xFFFDECEC),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                waiting ? Icons.hourglass_top_rounded : Icons.block_rounded,
                size: 15,
                color: ink,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  style: TextStyle(
                    color: ink,
                    fontWeight: FontWeight.w700,
                    fontSize: AppText.label,
                  ),
                ),
              ),
            ],
          ),
          if (reason != null && reason.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4, left: 21),
              child: Text(
                '${t('Reason')}: $reason',
                style: TextStyle(color: ink, fontSize: AppText.label),
              ),
            ),
        ],
      ),
    );
  }
}

/// Opens one photo full screen (pinch to zoom), e.g. when tapping a profile picture.
Future<void> openPhoto(BuildContext context, String url) => Navigator.push(
  context,
  PageRouteBuilder(
    opaque: false,
    pageBuilder: (_, _, _) => _PhotoViewer(urls: [url], index: 0),
    transitionsBuilder: (_, a, _, child) =>
        FadeTransition(opacity: a, child: child),
  ),
);

class _PhotoViewer extends StatelessWidget {
  const _PhotoViewer({required this.urls, required this.index});
  final List<String> urls;
  final int index;

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: lightStatusBar,
    child: Scaffold(
      backgroundColor: Colors.black.withValues(alpha: 0.94),
      body: Stack(
        children: [
          PageView.builder(
            controller: PageController(initialPage: index),
            itemCount: urls.length,
            itemBuilder: (_, i) =>
                InteractiveViewer(child: Center(child: NetImage(urls[i]))),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: CircleIconButton(
                icon: Icons.close,
                tooltip: t('Close'),
                dark: true,
                onTap: () => Navigator.pop(context),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

Map<String, String> get reportReasons => {
  'abuse': t('Abusive or hateful'),
  'false_info': t('False information'),
  'spam': t('Spam or advertising'),
  'private_info': t('Shares someone’s private details'),
  'other': t('Something else'),
};

Future<void> reportPost(
  BuildContext context,
  Session session,
  int id, {
  String? memberId,
  String name = '',
  String? note,
}) async {
  final reason = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(
              t('Why are you reporting this?'),
              style: TextStyle(
                fontFamily: 'Anek',
                fontSize: AppText.section,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          for (final e in reportReasons.entries)
            ListTile(
              title: Text(e.value),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.pop(ctx, e.key),
            ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
  if (reason == null) return;
  try {
    await session.api.post('/posts/$id/report', {
      'reason': reason,
      'note': ?note,
    });
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 6),
          content: Text(t('Thanks. We review reports within 24 hours.')),
          action: memberId == null
              ? null
              : SnackBarAction(
                  label: t('Block {name}', {'name': name}),
                  onPressed: () {
                    if (context.mounted) {
                      blockMember(context, session, memberId, name);
                    }
                  },
                ),
        ),
      );
    }
  } on ApiException catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    }
  }
}

/// A post with its replies, and a reply box pinned to the bottom.
/// A post on its own screen. Scroll past the end (or pull down at the top) and the whole
/// screen moves to the next (or previous) post, with its own replies and reply box.
/// The next posts are related ones first: same hashtags, then the same person.
class PostScreen extends StatefulWidget {
  const PostScreen({super.key, required this.session, required this.id});
  final Session session;
  final int id;

  @override
  State<PostScreen> createState() => _PostPagerState();
}

class _PostPagerState extends State<PostScreen> {
  final _pages = PageController();
  late final List<int> _ids = [widget.id];
  bool _fetched = false;
  bool _moving = false;
  AdConfig _ads = AdConfig.off;

  @override
  void initState() {
    super.initState();
    Ads.load(widget.session).then((c) {
      if (mounted) setState(() => _ads = c);
    });
  }

  /// Post ids, with an ad page (a negative slot number) after every N posts (admin → Ads).
  List<int> get _entries {
    if (!_ads.enabled) return _ids;
    final every = _ads.feedEvery < 1 ? 5 : _ads.feedEvery;
    final out = <int>[];
    for (var i = 0; i < _ids.length; i++) {
      out.add(_ids[i]);
      if ((i + 1) % every == 0 && i < _ids.length - 1)
        out.add(-1 - ((i + 1) ~/ every - 1));
    }
    return out;
  }

  Future<void> _related(Post p) async {
    if (_fetched) return;
    _fetched = true;
    try {
      final rows = ((await widget.session.api.get('/feed') as List?) ?? [])
          .cast<Post>()
          .where(
            (x) =>
                x['id'] != p['id'] &&
                x['hidden'] != true &&
                x['repost_of'] == null,
          )
          .toList();
      final next = ExplorePostsScreen.ordered([p, ...rows], 0).skip(1);
      if (mounted) {
        setState(() => _ids.addAll(next.take(30).map((x) => x['id'] as int)));
      }
    } on ApiException {
      // No next posts: this one stays on its own.
    }
  }

  Future<void> _go(int by) async {
    if (_moving || !_pages.hasClients) return;
    final at = (_pages.page ?? 0).round() + by;
    if (at < 0 || at >= _entries.length) return;
    _moving = true;
    FocusScope.of(context).unfocus();
    await _pages.animateToPage(
      at,
      duration: const Duration(milliseconds: 380),
      curve: Curves.easeOutCubic,
    );
    _moving = false;
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final entries = _entries;
    return PageView.builder(
      controller: _pages,
      scrollDirection: Axis.vertical,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: entries.length,
      itemBuilder: (_, i) => entries[i] < 0
          ? _AdPage(
              key: ValueKey('ad-${entries[i]}'),
              session: widget.session,
              config: _ads,
              slot: -entries[i] - 1,
              onNext: () => _go(1),
              onPrev: () => _go(-1),
            )
          : _PostPage(
              key: ValueKey(entries[i]),
              session: widget.session,
              id: entries[i],
              hasNext: i < entries.length - 1,
              onLoaded: i == 0 ? _related : null,
              onNext: () => _go(1),
              onPrev: i > 0 ? () => _go(-1) : null,
            ),
    );
  }
}

/// A full page with one ad between posts; swipe or tap to carry on.
class _AdPage extends StatelessWidget {
  const _AdPage({
    super.key,
    required this.session,
    required this.config,
    required this.slot,
    required this.onNext,
    required this.onPrev,
  });
  final Session session;
  final AdConfig config;
  final int slot;
  final VoidCallback onNext;
  final VoidCallback onPrev;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(t('Sponsored'))),
    body: GestureDetector(
      behavior: HitTestBehavior.translucent,
      onVerticalDragEnd: (d) {
        final v = d.primaryVelocity ?? 0;
        if (v < -150) onNext();
        if (v > 150) onPrev();
      },
      child: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Center(
                child: SingleChildScrollView(
                  physics: const NeverScrollableScrollPhysics(),
                  padding: const EdgeInsets.all(12),
                  child: FeedAdSlot(
                    session: session,
                    config: config,
                    slot: slot,
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: onNext,
                  icon: const Icon(Icons.keyboard_arrow_down_rounded),
                  label: Text(t('Next post')),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _PostPage extends StatefulWidget {
  const _PostPage({
    super.key,
    required this.session,
    required this.id,
    this.hasNext = false,
    this.onLoaded,
    this.onNext,
    this.onPrev,
  });
  final Session session;
  final int id;
  final bool hasNext;
  final void Function(Post)? onLoaded;
  final VoidCallback? onNext;
  final VoidCallback? onPrev;

  @override
  State<_PostPage> createState() => _PostScreenState();
}

class _PostScreenState extends State<_PostPage> {
  /// Pulled this far past the end (or the top), the screen moves to the next post.
  bool _edge(ScrollNotification n) {
    final m = n.metrics;
    if (n is OverscrollNotification) {
      if (n.overscroll > 6 && m.pixels >= m.maxScrollExtent)
        widget.onNext?.call();
      if (n.overscroll < -6 && m.pixels <= m.minScrollExtent)
        widget.onPrev?.call();
    } else if (n is ScrollUpdateNotification) {
      // iPhone bounce: no overscroll events, the list goes past its ends instead.
      if (m.pixels > m.maxScrollExtent + 70) widget.onNext?.call();
      if (m.pixels < m.minScrollExtent - 70) widget.onPrev?.call();
    }
    return false;
  }

  final _reply = TextEditingController();
  Post? _post;
  String? _error;
  bool _sending = false;

  void _onBlocks() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    blockedNow.addListener(_onBlocks);
    _load();
  }

  @override
  void dispose() {
    blockedNow.removeListener(_onBlocks);
    _reply.dispose();
    super.dispose();
  }

  /// Report or block the person who wrote a comment.
  Future<void> _replyMenu(Map<String, dynamic> r) async {
    final id = r['author']?['member_id'] as String?;
    final name = (r['author']?['name'] ?? '') as String;
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (r['is_mine'] == true || _post?['is_mine'] == true)
              ListTile(
                leading: Icon(Icons.delete_outline, color: AppColors.bad),
                title: Text(
                  t('Delete reply'),
                  style: TextStyle(color: AppColors.bad),
                ),
                onTap: () => Navigator.pop(ctx, 'delete'),
              ),
            if (r['is_mine'] != true)
              ListTile(
                leading: const Icon(Icons.flag_outlined),
                title: Text(t('Report comment')),
                subtitle: Text(t('Your name is not shown to the author')),
                onTap: () => Navigator.pop(ctx, 'report'),
              ),
            if (id != null && r['is_mine'] != true)
              ListTile(
                leading: Icon(Icons.block, color: AppColors.bad),
                title: Text(
                  t('Block {name}', {'name': name}),
                  style: TextStyle(color: AppColors.bad),
                ),
                subtitle: Text(t('Hide all their posts and comments')),
                onTap: () => Navigator.pop(ctx, 'block'),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (!mounted || action == null) return;
    if (action == 'delete') {
      await _deleteReply(r);
    } else if (action == 'report') {
      final body = (r['body'] ?? '') as String;
      await reportPost(
        context,
        widget.session,
        widget.id,
        memberId: id,
        name: name,
        note:
            'Comment #${r['id']} by $name: ${body.length > 200 ? body.substring(0, 200) : body}',
      );
    } else if (action == 'block' && id != null) {
      await blockMember(context, widget.session, id, name);
    }
  }

  Future<void> _load() async {
    try {
      final p = await widget.session.api.get('/posts/${widget.id}') as Post;
      if (mounted) setState(() => _post = p);
      widget.onLoaded?.call(p);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _send() async {
    final text = _reply.text.trim();
    if (text.isEmpty) return;
    Haptic.tap();
    setState(() => _sending = true);
    try {
      final c = await widget.session.api.post('/posts/${widget.id}/comments', {
        'body': text,
      }) as Map<String, dynamic>;
      _reply.clear();
      setState(() {
        (_post!['replies'] as List).add(c);
        _post!['comments'] = (_post!['comments'] as int) + 1;
      });
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _deleteReply(Map<String, dynamic> r) async {
    try {
      await widget.session.api.delete('/comments/${r['id']}');
      setState(() {
        (_post!['replies'] as List).remove(r);
        _post!['comments'] = (_post!['comments'] as int) - 1;
      });
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = _post;
    final replies =
        ((p?['replies'] as List?)?.cast<Map<String, dynamic>>() ??
                <Map<String, dynamic>>[])
            .where((r) => !isBlocked(r['author']?['member_id'] as String?))
            .toList();
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Row(
                children: [
                  CircleIconButton(
                    icon: Icons.arrow_back,
                    tooltip: t('Back'),
                    onTap: () => Navigator.pop(context),
                  ),
                  const SizedBox(width: 14),
                  Text(
                    t('Post'),
                    style: TextStyle(
                      fontFamily: 'Anek',
                      fontSize: AppText.section,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: _error != null
                  ? ListView(
                      padding: const EdgeInsets.all(20),
                      children: [ErrorBanner(_error!)],
                    )
                  : p == null
                  ? const SkeletonList(rows: 1, kind: SkeletonKind.posts)
                  : NotificationListener<ScrollNotification>(
                      onNotification: _edge,
                      child: ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                        children: [
                          PostCard(
                            session: widget.session,
                            post: p,
                            open: false,
                            onRemoved: () => Navigator.pop(context),
                          ),
                          const SizedBox(height: 18),
                          Text(
                            replies.isEmpty ? 'No replies yet' : t('Replies'),
                            style: const TextStyle(
                              fontFamily: 'Anek',
                              fontSize: AppText.title,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 10),
                          ...replies.map(
                            (r) => CommentTile(
                              session: widget.session,
                              reply: r,
                              onMore: () => _replyMenu(r),
                            ),
                          ),
                          if (widget.hasNext)
                            Padding(
                              padding: const EdgeInsets.only(top: 28),
                              child: Center(
                                child: TextButton.icon(
                                  onPressed: widget.onNext,
                                  icon: const Icon(
                                    Icons.keyboard_arrow_down_rounded,
                                  ),
                                  label: Text(t('Next post')),
                                ),
                              ),
                            ),
                          // Room so even a short post can be scrolled past its end.
                          const SizedBox(height: 120),
                        ],
                      ),
                    ),
            ),
            if (p != null)
              Container(
                padding: const EdgeInsets.fromLTRB(16, 8, 10, 10),
                color: AppColors.ground,
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _reply,
                        maxLength: 500,
                        minLines: 1,
                        maxLines: 4,
                        textCapitalization: TextCapitalization.sentences,
                        decoration: InputDecoration(
                          hintText: t('Reply to {x}…', {
                            'x': (p['author']['name'] as String)
                                .split(' ')
                                .first,
                          }),
                          counterText: '',
                          fillColor: AppColors.surface,
                          filled: true,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(28),
                            borderSide: BorderSide.none,
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(28),
                            borderSide: BorderSide.none,
                          ),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 14,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    CircleIconButton(
                      icon: _sending ? Icons.hourglass_top : Icons.send_rounded,
                      tooltip: t('Send reply'),
                      accent: true,
                      onTap: _sending ? null : _send,
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Write a post: text, up to four photos, and who can see it.
class ComposeScreen extends StatefulWidget {
  const ComposeScreen({
    super.key,
    required this.session,
    this.quote,
    this.initialText,
    this.pickPhotos = false,
    this.photos,
  });
  final Session session;
  final Post? quote;
  final String? initialText;

  /// Photos to start with (e.g. shared into the app).
  final List<XFile>? photos;

  /// Open the photo picker straight away (the photo button on the feed).
  final bool pickPhotos;

  @override
  State<ComposeScreen> createState() => _ComposeScreenState();
}

class _ComposeScreenState extends State<ComposeScreen> {
  late final _text = TextEditingController(text: widget.initialText);

  @override
  void initState() {
    super.initState();
    _loadTrending();
    if (widget.photos != null) _photos.addAll(widget.photos!.take(_maxPhotos));
    if (widget.pickPhotos) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _pick();
      });
    }
  }

  final List<XFile> _photos = [];
  XFile? _video;

  /// People tagged in this post (they approve before it shows on their profile).
  final List<Map<String, dynamic>> _people = [];

  /// 0–100 while a video is being made smaller, null otherwise.
  double? _shrinking;
  bool _shrinkCancelled = false;

  @override
  void dispose() {
    if (_shrinking != null) VideoShrink.cancel();
    _text.dispose();
    _link.dispose();
    _pages.dispose();
    super.dispose();
  }

  final _link = TextEditingController();
  bool _showLink = false;
  static const _maxPhotos = 10;
  String _audience = 'members';
  int? _vibhagId;
  bool _busy = false;
  String? _error;

  Future<void> _pick() async {
    final picked = await ImagePicker().pickMultiImage(
      imageQuality: 82,
      maxWidth: 2000,
      limit: _maxPhotos - _photos.length,
    );
    if (picked.isEmpty) return;
    setState(() => _photos.addAll(picked.take(_maxPhotos - _photos.length)));
  }

  /// One video from the gallery or camera, up to 65 MB (longer videos: YouTube link).
  Future<void> _pickVideo(ImageSource source) async {
    final v = await ImagePicker().pickVideo(
      source: source,
      maxDuration: const Duration(minutes: 10),
    );
    if (v == null || !mounted) return;
    setState(() {
      _shrinking = 0;
      _shrinkCancelled = false;
      _error = null;
    });
    final small = await VideoShrink.run(
      v,
      onProgress: (p) {
        if (mounted) setState(() => _shrinking = p);
      },
    );
    if (!mounted) return;
    setState(() => _shrinking = null);
    if (_shrinkCancelled) return;
    if (await small.length() > 65 * 1024 * 1024) {
      if (!mounted) return;
      setState(
        () => _error = t(
          'Videos can be up to 65 MB. For longer videos, put them on YouTube and add the link.',
        ),
      );
      return;
    }
    if (!mounted) return;
    setState(() {
      _video = small;
      _showLink = false;
      _link.clear();
      _error = null;
    });
  }

  Future<void> _post() async {
    if (_text.text.trim().isEmpty &&
        _photos.isEmpty &&
        _video == null &&
        _link.text.trim().isEmpty &&
        widget.quote == null) {
      setState(() => _error = t('Write something or add a photo or video.'));
      return;
    }
    if (!await agreeCommunityRules(context, widget.session)) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final fields = {
        if (_text.text.trim().isNotEmpty) 'body': _text.text.trim(),
        'audience': _audience,
        if (_audience == 'vibhag' && _vibhagId != null)
          'vibhag_id': '$_vibhagId',
        if (widget.quote != null) 'repost_of_id': '${widget.quote!['id']}',
        if (_video == null && _link.text.trim().isNotEmpty)
          'video_url': _link.text.trim(),
        if (_people.isNotEmpty && widget.quote == null)
          'people': _people.map((x) => x['username']).join(','),
      };
      final created = await widget.session.api.uploadPicked(
        '/posts',
        fields,
        'photos[]',
        _photos,
        extra: {'video': ?_video},
      ) as Post;
      Analytics.event('post_create', {'photos': _photos.length});
      if (created['pending'] == true && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              t(
                'Sent for approval. Your post appears for everyone once an admin approves it.',
              ),
            ),
          ),
        );
      }
      if (_video != null) VideoShrink.cleanUp();
      if (mounted) Navigator.pop(context, created);
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ── Media preview ─────────────────────────────────────────────
  final Map<String, Future<Uint8List>> _bytes = {};
  Future<Uint8List> _bytesOf(XFile f) =>
      _bytes.putIfAbsent(f.path, () => f.readAsBytes());
  final _pages = PageController(viewportFraction: 0.92);
  int _page = 0;

  /// Trending hashtags this week, offered as chips under the caption.
  List<String> _trending = const [];
  Future<void> _loadTrending() async {
    try {
      final r = await widget.session.api.get('/feed/trending');
      if (!mounted || r is! List) return;
      setState(
        () => _trending = r
            .map((x) => (x as Map)['tag'] as String? ?? '')
            .where((x) => x.isNotEmpty)
            .take(8)
            .toList(),
      );
    } catch (_) {}
  }

  void _addTag(String tag) {
    final has = RegExp(
      '(^|\\s)#${RegExp.escape(tag)}(\\b|\$)',
      caseSensitive: false,
    ).hasMatch(_text.text);
    if (has) return;
    final cur = _text.text.trimRight();
    _text.text = cur.isEmpty ? '#$tag ' : '$cur #$tag ';
    _text.selection = TextSelection.collapsed(offset: _text.text.length);
    setState(() {});
  }

  void _removePhoto(int i) {
    setState(() {
      _photos.removeAt(i);
      if (_page >= _photos.length) _page = (_photos.length - 1).clamp(0, 99);
    });
  }

  /// Photos, video or a YouTube link – one sheet for "Add" and "Add more".
  void _addSheet() => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              t('Add to your post'),
              style: const TextStyle(
                fontFamily: 'Anek',
                fontSize: AppText.section,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 10),
            _SheetTile(
              icon: Icons.photo_library_outlined,
              color: const Color(0xFF2E9E5B),
              title: t('Photos'),
              sub: tr('Up to {n} photos', {'n': '$_maxPhotos'}),
              enabled: _photos.length < _maxPhotos,
              onTap: () {
                Navigator.pop(ctx);
                _pick();
              },
            ),
            _SheetTile(
              icon: Icons.video_library_outlined,
              color: const Color(0xFF2557C7),
              title: t('Choose a video'),
              sub: t('Up to 65 MB'),
              enabled: _video == null && _shrinking == null,
              onTap: () {
                Navigator.pop(ctx);
                _pickVideo(ImageSource.gallery);
              },
            ),
            _SheetTile(
              icon: Icons.videocam_outlined,
              color: const Color(0xFFE0245E),
              title: t('Record a video'),
              enabled: _video == null && _shrinking == null,
              onTap: () {
                Navigator.pop(ctx);
                _pickVideo(ImageSource.camera);
              },
            ),
            _SheetTile(
              icon: Icons.smart_display_outlined,
              color: const Color(0xFFD62B2B),
              title: t('Add a YouTube link'),
              enabled: _video == null,
              onTap: () {
                Navigator.pop(ctx);
                setState(() => _showLink = true);
              },
            ),
          ],
        ),
      ),
    ),
  );

  Future<void> _reorder() async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => SafeArea(
          child: SizedBox(
            height: MediaQuery.of(ctx).size.height * 0.6,
            child: Column(
              children: [
                Text(
                  t('Drag to change the order'),
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: AppText.body,
                  ),
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: ReorderableListView.builder(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    itemCount: _photos.length,
                    onReorder: (a, b) => set(() {
                      if (b > a) b--;
                      _photos.insert(b, _photos.removeAt(a));
                    }),
                    itemBuilder: (_, i) => ListTile(
                      key: ValueKey(_photos[i].path),
                      contentPadding: EdgeInsets.zero,
                      leading: ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: SizedBox(
                          width: 56,
                          height: 56,
                          child: FutureBuilder<Uint8List>(
                            future: _bytesOf(_photos[i]),
                            builder: (_, s) => s.hasData
                                ? Image.memory(s.data!, fit: BoxFit.cover)
                                : Container(color: AppColors.ground),
                          ),
                        ),
                      ),
                      title: Text(
                        i == 0 ? t('Cover photo') : '${i + 1}',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      trailing: const Icon(Icons.drag_handle_rounded),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (mounted) setState(() => _page = 0);
    if (_pages.hasClients) _pages.jumpToPage(0);
  }

  String _audienceLabel(List vibhags) => switch (_audience) {
    'area' => t('My district'),
    'vibhag' =>
      vibhags
                  .cast<dynamic>()
                  .firstWhere((v) => v.id == _vibhagId, orElse: () => null)
                  ?.name
              as String? ??
          t('Aayam'),
    _ => t('Everyone'),
  };

  void _audienceSheet(bool hasUnit, List vibhags) => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (ctx) {
      Widget opt(
        String label,
        String sub,
        IconData icon,
        bool on,
        VoidCallback pick,
      ) => ListTile(
        leading: CircleAvatar(
          backgroundColor: on ? AppColors.saffronSoft : AppColors.ground,
          child: Icon(
            icon,
            color: on ? AppColors.saffronDeep : AppColors.muted,
          ),
        ),
        title: Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(sub),
        trailing: on
            ? const Icon(
                Icons.check_circle_rounded,
                color: AppColors.saffronDeep,
              )
            : null,
        onTap: () {
          Navigator.pop(ctx);
          setState(pick);
        },
      );
      return SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                t('Who can see this'),
                style: const TextStyle(
                  fontFamily: 'Anek',
                  fontSize: AppText.section,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              opt(
                t('Everyone'),
                t('All members of ABVP Connect'),
                Icons.public,
                _audience == 'members',
                () => _audience = 'members',
              ),
              if (hasUnit)
                opt(
                  t('My district'),
                  t('Only members in your district'),
                  Icons.place_outlined,
                  _audience == 'area',
                  () => _audience = 'area',
                ),
              for (final v in vibhags)
                opt(
                  v.name as String,
                  t('Only members of this aayam'),
                  Icons.grid_view_rounded,
                  _audience == 'vibhag' && _vibhagId == v.id,
                  () {
                    _audience = 'vibhag';
                    _vibhagId = v.id as int;
                  },
                ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      );
    },
  );

  Widget _mediaArea() {
    if (_photos.isEmpty && _video == null && _shrinking == null) {
      return InkWell(
        onTap: _addSheet,
        borderRadius: BorderRadius.circular(22),
        child: Container(
          height: 190,
          decoration: BoxDecoration(
            color: AppColors.saffronSoft.withValues(alpha: 0.5),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: AppColors.saffron.withValues(alpha: 0.45),
              width: 1.4,
            ),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 60,
                height: 60,
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.add_photo_alternate_outlined,
                  color: AppColors.saffronDeep,
                  size: 30,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                t('Add photos or a video'),
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: AppText.body,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                tr('Up to {n} photos, or one video up to 65 MB', {
                  'n': '$_maxPhotos',
                }),
                style: TextStyle(
                  color: AppColors.muted,
                  fontSize: AppText.small,
                ),
              ),
            ],
          ),
        ),
      );
    }
    return Column(
      children: [
        if (_photos.isNotEmpty) ...[
          AspectRatio(
            aspectRatio: 4 / 3,
            child: PageView.builder(
              controller: _pages,
              padEnds: _photos.length == 1,
              itemCount: _photos.length,
              onPageChanged: (i) => setState(() => _page = i),
              itemBuilder: (_, i) => Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(22),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      FutureBuilder<Uint8List>(
                        future: _bytesOf(_photos[i]),
                        builder: (_, s) => s.hasData
                            ? Image.memory(s.data!, fit: BoxFit.cover)
                            : Container(color: AppColors.ground),
                      ),
                      Positioned(
                        left: 12,
                        top: 12,
                        child: _Pill(text: '${i + 1}/${_photos.length}'),
                      ),
                      Positioned(
                        right: 10,
                        top: 10,
                        child: Semantics(
                          button: true,
                          label: t('Remove'),
                          child: GestureDetector(
                            onTap: () => _removePhoto(i),
                            child: Container(
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.55),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.close_rounded,
                                size: 20,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (_photos.length > 1) ...[
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < _photos.length; i++)
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    width: i == _page ? 18 : 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: i == _page ? AppColors.saffron : AppColors.line,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _ToolButton(
                  icon: Icons.add_photo_alternate_outlined,
                  label: t('Add more'),
                  onTap: _photos.length >= _maxPhotos ? null : _pick,
                ),
              ),
              if (_photos.length > 1) ...[
                const SizedBox(width: 10),
                Expanded(
                  child: _ToolButton(
                    icon: Icons.grid_view_rounded,
                    label: t('Reorder'),
                    onTap: _reorder,
                  ),
                ),
              ],
            ],
          ),
        ],
        if (_shrinking != null) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.ground,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Row(
              children: [
                const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2.4),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    '${t('Preparing video…')} ${_shrinking!.clamp(0, 100).round()}%',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                TextButton(
                  onPressed: () {
                    _shrinkCancelled = true;
                    VideoShrink.cancel();
                  },
                  child: Text(t('Cancel')),
                ),
              ],
            ),
          ),
        ],
        if (_video != null) ...[
          const SizedBox(height: 12),
          Container(
            height: 120,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              gradient: const LinearGradient(
                colors: [Color(0xFF2A2D3A), Color(0xFF14161F)],
              ),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.play_arrow_rounded,
                    size: 32,
                    color: AppColors.saffronDeep,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        t('Video ready'),
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: AppText.body,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        _video!.name,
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
                IconButton(
                  tooltip: t('Remove'),
                  icon: const Icon(Icons.close_rounded, color: Colors.white),
                  onPressed: () => setState(() => _video = null),
                ),
              ],
            ),
          ),
          if (_photos.isEmpty) ...[
            const SizedBox(height: 12),
            _ToolButton(
              icon: Icons.add_photo_alternate_outlined,
              label: t('Add photos'),
              onTap: _pick,
            ),
          ],
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final me = widget.session.me!;
    final p = me.profile;
    final vibhags = p?.vibhags ?? const [];
    final max = p?.verified == true ? 5000 : 2000;
    final used = _text.text.characters.length;
    final left = max - used;
    final canPost = !_busy && left >= 0 && _shrinking == null;
    final fmt = NumberFormat.decimalPattern('en_IN');

    return Scaffold(
      backgroundColor: AppColors.surface,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        surfaceTintColor: AppColors.surface,
        elevation: 0,
        leading: IconButton(
          tooltip: t('Back'),
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => Navigator.pop(context),
        ),
        titleSpacing: 0,
        title: Text(
          widget.quote != null ? t('Quote post') : t('New post'),
          style: const TextStyle(
            fontFamily: 'Anek',
            fontSize: AppText.large,
            fontWeight: FontWeight.w700,
          ),
        ),
        actions: [
          if (widget.quote == null)
            Padding(
              padding: const EdgeInsets.only(right: 14),
              child: OutlinedButton.icon(
                onPressed: _addSheet,
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.saffronDeep,
                  side: const BorderSide(color: AppColors.saffron, width: 1.4),
                  shape: const StadiumBorder(),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  minimumSize: const Size(0, 40),
                ),
                icon: const Icon(Icons.add_rounded, size: 20),
                label: Text(
                  t('Add'),
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 20),
                children: [
                  if (_error != null) ...[
                    ErrorBanner(_error!),
                    const SizedBox(height: 12),
                  ],
                  if (widget.quote == null) ...[
                    _mediaArea(),
                    const SizedBox(height: 14),
                  ],
                  // Caption
                  Container(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppColors.cardLine),
                      boxShadow: AppShadow.card,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Initials(
                                (p?.fullName.isNotEmpty == true
                                    ? p!.fullName
                                    : (me.name ?? '')),
                                photoUrl: p?.photoUrl,
                                size: 36,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: TextField(
                                controller: _text,
                                autofocus: widget.quote != null,
                                minLines: 3,
                                maxLines: 10,
                                onChanged: (_) => setState(() {}),
                                textCapitalization:
                                    TextCapitalization.sentences,
                                style: const TextStyle(
                                  fontSize: AppText.body,
                                  height: 1.45,
                                ),
                                decoration: InputDecoration(
                                  hintText: t('Write a caption…'),
                                  border: InputBorder.none,
                                  enabledBorder: InputBorder.none,
                                  focusedBorder: InputBorder.none,
                                  filled: false,
                                  isDense: true,
                                  contentPadding: const EdgeInsets.only(
                                    top: 10,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        Text(
                          '${fmt.format(used)}/${fmt.format(max)}',
                          style: TextStyle(
                            color: left < 0
                                ? AppColors.bad
                                : left < 40
                                ? AppColors.warn
                                : AppColors.muted,
                            fontWeight: FontWeight.w600,
                            fontSize: AppText.label,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (_trending.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    SizedBox(
                      height: 38,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: _trending.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 8),
                        itemBuilder: (_, i) => Material(
                          color: AppColors.saffronSoft,
                          shape: const StadiumBorder(),
                          child: InkWell(
                            customBorder: const StadiumBorder(),
                            onTap: () => _addTag(_trending[i]),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 8,
                              ),
                              child: Text(
                                '#${_trending[i]}',
                                style: const TextStyle(
                                  color: AppColors.saffronDeep,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                  if (_showLink) ...[
                    const SizedBox(height: 12),
                    TextField(
                      controller: _link,
                      keyboardType: TextInputType.url,
                      decoration: InputDecoration(
                        labelText: t('YouTube or video link'),
                        hintText: 'https://youtu.be/…',
                        prefixIcon: const Icon(Icons.smart_display_outlined),
                        suffixIcon: IconButton(
                          tooltip: t('Remove'),
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () => setState(() {
                            _showLink = false;
                            _link.clear();
                          }),
                        ),
                      ),
                    ),
                  ],
                  if (widget.quote != null) ...[
                    const SizedBox(height: 12),
                    _Quoted(post: widget.quote!, session: widget.session),
                  ],
                  const SizedBox(height: 14),
                  if (widget.quote == null)
                    _OptionRow(
                      icon: Icons.person_outline_rounded,
                      title: t('Tag people'),
                      sub: _people.isEmpty
                          ? t('Mention friends or karyakartas')
                          : tr('{n} people tagged', {'n': '${_people.length}'}),
                      trailing: _people.isEmpty
                          ? null
                          : Text(
                              _people
                                  .take(2)
                                  .map((x) => '@${x['username']}')
                                  .join(', '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: AppColors.saffronDeep,
                                fontWeight: FontWeight.w700,
                                fontSize: AppText.small,
                              ),
                            ),
                      onTap: () async {
                        await pickPeopleToTag(context, widget.session, _people);
                        if (mounted) setState(() {});
                      },
                    ),
                  if (widget.quote == null) const SizedBox(height: 10),
                  _OptionRow(
                    icon: Icons.lock_outline_rounded,
                    title: t('Audience'),
                    sub: t('Who can see this'),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          _audience == 'members'
                              ? Icons.public
                              : _audience == 'area'
                              ? Icons.place_outlined
                              : Icons.grid_view_rounded,
                          size: 18,
                          color: AppColors.ink,
                        ),
                        const SizedBox(width: 6),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 100),
                          child: Text(
                            _audienceLabel(vibhags),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ],
                    ),
                    onTap: () => _audienceSheet(p?.orgUnitId != null, vibhags),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.shield_outlined,
                        size: 16,
                        color: AppColors.muted,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          t(
                            'Posts are for members only. Don’t share phone numbers or private details; posts reported by several members are hidden until reviewed.',
                          ),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: SizedBox(
                width: double.infinity,
                height: 56,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.saffron,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(18),
                    ),
                    textStyle: const TextStyle(
                      fontFamily: 'Mukta',
                      fontSize: AppText.title,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  onPressed: canPost ? _post : null,
                  icon: _busy
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.4,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.send_rounded),
                  label: Text(_busy ? t('Posting…') : t('Share post')),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.text});
  final String text;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
    decoration: BoxDecoration(
      color: Colors.black.withValues(alpha: 0.55),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(
      text,
      style: const TextStyle(
        color: Colors.white,
        fontWeight: FontWeight.w700,
        fontSize: AppText.small,
      ),
    ),
  );
}

class _ToolButton extends StatelessWidget {
  const _ToolButton({required this.icon, required this.label, this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    onPressed: onTap,
    style: OutlinedButton.styleFrom(
      foregroundColor: AppColors.ink,
      side: BorderSide(color: AppColors.line),
      minimumSize: const Size(0, 48),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    icon: Icon(icon, size: 20),
    label: Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
  );
}

class _OptionRow extends StatelessWidget {
  const _OptionRow({
    required this.icon,
    required this.title,
    required this.sub,
    required this.onTap,
    this.trailing,
  });
  final IconData icon;
  final String title;
  final String sub;
  final Widget? trailing;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Material(
    color: AppColors.surface,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(18),
      side: BorderSide(color: AppColors.line),
    ),
    child: InkWell(
      customBorder: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
      ),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 14, 10, 14),
        child: Row(
          children: [
            Icon(icon, color: AppColors.saffronDeep, size: 26),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: AppText.body,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    sub,
                    style: TextStyle(
                      color: AppColors.muted,
                      fontSize: AppText.small,
                    ),
                  ),
                ],
              ),
            ),
            if (trailing != null) ...[
              const SizedBox(width: 8),
              Flexible(child: trailing!),
            ],
            Icon(Icons.chevron_right_rounded, color: AppColors.muted),
          ],
        ),
      ),
    ),
  );
}

class _SheetTile extends StatelessWidget {
  const _SheetTile({
    required this.icon,
    required this.color,
    required this.title,
    required this.onTap,
    this.sub,
    this.enabled = true,
  });
  final IconData icon;
  final Color color;
  final String title;
  final String? sub;
  final bool enabled;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => ListTile(
    enabled: enabled,
    contentPadding: const EdgeInsets.symmetric(horizontal: 4),
    leading: Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        color: color.withValues(alpha: enabled ? 0.12 : 0.05),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Icon(icon, color: enabled ? color : AppColors.muted),
    ),
    title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
    subtitle: sub == null ? null : Text(sub!),
    onTap: onTap,
  );
}

/// "Active now" (last 10 minutes), "Active 12 min ago", "Active 3 h ago", "Active yesterday",
/// "Active 4 Dec". Null when the person has never signed in.
String? activeLabel(Map p) {
  if (p['active_now'] == true) return t('Active now');
  final at = DateTime.tryParse((p['last_active_at'] ?? '') as String)
      ?.toLocal();
  if (at == null) return null;
  final mins = DateTime.now().difference(at).inMinutes;
  if (mins < 60) return t('Active {n} min ago', {'n': mins < 1 ? 1 : mins});
  if (mins < 24 * 60) return t('Active {n} h ago', {'n': (mins / 60).round()});
  if (mins < 48 * 60) return t('Active yesterday');
  return t('Active {date}', {'date': DateFormat('d MMM').format(at)});
}

void openMember(BuildContext context, Session session, String memberId) =>
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) =>
            MemberProfileScreen(session: session, memberId: memberId),
      ),
    );

/// A member's public profile: who they are, their posts, follow, call.
class MemberProfileScreen extends StatefulWidget {
  const MemberProfileScreen({
    super.key,
    required this.session,
    required this.memberId,
    this.mobile,
    this.asTab = false,
  });
  final Session session;
  final String memberId;

  /// My own profile as the Me tab: no back arrow; QR and ☰ (Settings) on top.
  final bool asTab;

  /// A work number already known (e.g. from the conference team), used when the profile hides it.
  final String? mobile;

  @override
  State<MemberProfileScreen> createState() => _MemberProfileScreenState();
}

class _MemberProfileScreenState extends State<MemberProfileScreen> {
  bool? _blocked;
  bool? _following;
  int? _followers;
  bool _busy = false;

  /// grid | list | tagged | saved – the tabs under the profile, like Instagram.
  String _view = 'grid';

  /// My saved posts: loaded when the Saved tab opens (own profile only; nobody else sees them).
  List<Post>? _saved;
  Future<void> _loadSaved() async {
    try {
      final r = await widget.session.api.get('/me/saved');
      if (mounted) setState(() => _saved = (r as List).cast<Post>());
    } catch (_) {
      if (mounted) setState(() => _saved = <Post>[]);
    }
  }

  bool get _self => widget.session.me?.profile?.memberId == widget.memberId;

  Future<(Map<String, dynamic>, List<Post>, List<Post>, List<Post>)>
  _load() async {
    final api = widget.session.api;
    // Tagged posts and my tag requests are extras: an older server without
    // them still shows the profile.
    Future<dynamic> extra(String path) => api
        .get(path)
        .then((v) => v is List ? v : <dynamic>[])
        .catchError((_) => <dynamic>[]);
    final r = await Future.wait([
      api.get('/members/${widget.memberId}'),
      api.get('/members/${widget.memberId}/posts'),
      extra('/members/${widget.memberId}/tagged'),
      if (_self) extra('/me/tag-requests'),
    ]);
    return (
      r[0] as Map<String, dynamic>,
      (r[1] as List).cast<Post>(),
      (r[2] as List).cast<Post>(),
      r.length > 3 ? (r[3] as List).cast<Post>() : <Post>[],
    );
  }

  VoidCallback? _reload;

  /// Write a post from my own profile, then show it in my posts.
  Future<void> _newPost(VoidCallback reload) async {
    final created = await Navigator.push<Post>(
      context,
      MaterialPageRoute(builder: (_) => ComposeScreen(session: widget.session)),
    );
    if (created != null && mounted) reload();
  }

  Future<void> _follow() async {
    setState(() => _busy = true);
    try {
      final r = await widget.session.api.post(
        '/members/${widget.memberId}/follow',
      ) as Map<String, dynamic>;
      if (r['following'] == true) Haptic.confirm();
      setState(() {
        _following = r['following'] as bool;
        _followers = r['followers'] as int;
      });
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _share(String name, [String? username]) {
    Analytics.event('share', {'content_type': 'profile'});
    // Instagram-style link: abvpconnect.org/@username (member number before one exists).
    final path = username != null && username.isNotEmpty
        ? '@$username'
        : 'people/${widget.memberId}';
    SharePlus.instance.share(
      ShareParams(uri: Uri.parse('https://abvpconnect.org/$path')),
    );
  }

  void _openPost(Post m) {
    final plain =
        m['repost_of'] != null && ((m['body'] as String?) ?? '').isEmpty;
    final id = plain ? (m['repost_of'] as Post)['id'] as int : m['id'] as int;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => PostScreen(session: widget.session, id: id),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final self = widget.session.me?.profile?.memberId == widget.memberId;
    return Scaffold(
      // My own profile opened on its own: write a post from the corner.
      // (As the Me tab, the + in the bottom menu does that.)
      floatingActionButton: self && !widget.asTab
          ? Padding(
              padding: EdgeInsets.zero,
              child: FloatingActionButton(
                tooltip: t('New post'),
                backgroundColor: AppColors.saffron,
                foregroundColor: Colors.white,
                onPressed: () => _newPost(_reload ?? () {}),
                child: const Icon(Icons.add_rounded, size: 30),
              ),
            )
          : null,
      body: Loader<(Map<String, dynamic>, List<Post>, List<Post>, List<Post>)>(
        load: _load,
        skeleton: SkeletonKind.profile,
        builder: (context, data, reload) {
          _reload = reload;
          final (p, myPosts, tagged, requests) = data;
          final posts = switch (_view) {
            'tagged' => tagged,
            'saved' => _saved ?? <Post>[],
            _ => myPosts,
          };
          final social = Map<String, dynamic>.from(p['social'] as Map? ?? {});
          final following = _following ?? social['is_following'] == true;
          final blocked = _blocked ?? social['is_blocked'] == true;
          final followers = _followers ?? (social['followers'] as int? ?? 0);
          final resp = (p['responsibilities'] as List? ?? [])
              .cast<Map<String, dynamic>>()
              .where((r) => r['is_current'] != false)
              .toList();
          final mobile = (p['mobile'] ?? widget.mobile) as String?;
          final name = p['full_name'] as String;
          final place = p['org_unit'] is Map
              ? (p['org_unit'] as Map)['name'] as String?
              : p['org_unit'] as String?;

          Widget stat(Object n, String label, [String? list]) => Expanded(
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: list == null
                  ? null
                  : () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => FollowListScreen(
                          session: widget.session,
                          memberId: widget.memberId,
                          list: list,
                          name: name,
                          followers: followers,
                          following: social['following'] as int?,
                        ),
                      ),
                    ),
              child: Column(
                children: [
                  Text(
                    '$n',
                    style: const TextStyle(
                      fontFamily: 'Anek',
                      fontSize: AppText.section,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                  Text(
                    label,
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: AppText.small,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          );

          return SafeArea(
            bottom: false,
            child: CustomScrollView(
              slivers: [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                    child: Row(
                      children: [
                        if (!widget.asTab) ...[
                          CircleIconButton(
                            icon: Icons.arrow_back,
                            tooltip: t('Back'),
                            onTap: () => Navigator.pop(context),
                          ),
                          const SizedBox(width: 10),
                        ] else
                          const SizedBox(width: 6),
                        Expanded(
                          // Like Instagram: just the username on top.
                          child: Text(
                            (p['username'] as String?)?.isNotEmpty == true
                                ? p['username'] as String
                                : widget.memberId,
                            overflow: TextOverflow.ellipsis,
                            maxLines: 1,
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: AppText.title,
                            ),
                          ),
                        ),
                        if (self) ...[
                          IconButton(
                            tooltip: t('My QR code'),
                            icon: const Icon(Icons.qr_code_2_rounded),
                            onPressed: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) =>
                                    MyQrScreen(session: widget.session),
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: t('Settings'),
                            icon: const Icon(Icons.settings_outlined),
                            onPressed: () async {
                              await Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) =>
                                      SettingsScreen(session: widget.session),
                                ),
                              );
                              reload();
                            },
                          ),
                        ],
                        if (!self)
                          IconButton(
                            tooltip: t('More options'),
                            icon: const Icon(Icons.more_horiz),
                            onPressed: () async {
                              final act = await showModalBottomSheet<String>(
                                context: context,
                                showDragHandle: true,
                                builder: (ctx) => SafeArea(
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      ListTile(
                                        leading: Icon(
                                          blocked
                                              ? Icons.lock_open_rounded
                                              : Icons.block,
                                          color: blocked ? null : AppColors.bad,
                                        ),
                                        title: Text(
                                          blocked
                                              ? t('Unblock {name}', {
                                                  'name': name,
                                                })
                                              : t('Block {name}', {
                                                  'name': name,
                                                }),
                                          style: TextStyle(
                                            color: blocked
                                                ? null
                                                : AppColors.bad,
                                          ),
                                        ),
                                        subtitle: blocked
                                            ? null
                                            : Text(
                                                t(
                                                  'Hide all their posts and comments',
                                                ),
                                              ),
                                        onTap: () =>
                                            Navigator.pop(ctx, 'block'),
                                      ),
                                      const SizedBox(height: 8),
                                    ],
                                  ),
                                ),
                              );
                              if (act != 'block' || !context.mounted) return;
                              final done = blocked
                                  ? await unblockMember(
                                      context,
                                      widget.session,
                                      widget.memberId,
                                      name,
                                    )
                                  : await blockMember(
                                      context,
                                      widget.session,
                                      widget.memberId,
                                      name,
                                    );
                              if (done && mounted) {
                                setState(() {
                                  _blocked = !blocked;
                                  if (!blocked) _following = false;
                                });
                                reload();
                              }
                            },
                          ),
                        // Only when this member turned on video calls in their settings.
                        if (!self && p['allow_calls'] == true)
                          IconButton(
                            tooltip: t('Schedule a call'),
                            icon: const Icon(Icons.videocam_outlined),
                            onPressed: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => ScheduleCallScreen(
                                  session: widget.session,
                                  memberId: widget.memberId,
                                  name: name,
                                ),
                              ),
                            ),
                          ),
                        IconButton(
                          tooltip: t('Share'),
                          icon: const Icon(Icons.share_outlined),
                          onPressed: () =>
                              _share(name, p['username'] as String?),
                        ),
                      ],
                    ),
                  ),
                ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(18, 14, 18, 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Bharat look: photo, name and numbers on a maroon-to-saffron card.
                        Container(
                          clipBehavior: Clip.antiAlias,
                          decoration: BoxDecoration(
                            gradient: AppColors.heroGradient,
                            borderRadius: BorderRadius.circular(24),
                            boxShadow: const [
                              BoxShadow(
                                color: Color(0x408C1C2C),
                                blurRadius: 22,
                                offset: Offset(0, 10),
                                spreadRadius: -6,
                              ),
                            ],
                          ),
                          child: Stack(
                            children: [
                              Positioned(
                                right: -60,
                                top: -60,
                                child: Container(
                                  width: 200,
                                  height: 200,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: Colors.white.withValues(
                                        alpha: 0.08,
                                      ),
                                      width: 18,
                                    ),
                                  ),
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.all(16),
                                child: Column(
                                  children: [
                                    Row(
                                      children: [
                                        GestureDetector(
                                          onTap: p['photo_url'] == null
                                              ? null
                                              : () => openPhoto(
                                                  context,
                                                  p['photo_url'] as String,
                                                ),
                                          child: Container(
                                            padding: const EdgeInsets.all(3),
                                            decoration: BoxDecoration(
                                              shape: BoxShape.circle,
                                              color: Colors.white.withValues(
                                                alpha: 0.92,
                                              ),
                                            ),
                                            child: Initials(
                                              name,
                                              photoUrl:
                                                  p['photo_url'] as String?,
                                              size: 76,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 14),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              NameWithBadge(
                                                name,
                                                verified: p['verified'] == true,
                                                style: TextStyle(
                                                  fontFamily: 'Anek',
                                                  fontWeight: FontWeight.w800,
                                                  fontSize: name.length > 22
                                                      ? AppText.title
                                                      : AppText.large,
                                                  color: Colors.white,
                                                  height: 1.1,
                                                ),
                                              ),
                                              const SizedBox(height: 3),
                                              // The ABVP member number, right under the name.
                                              Text(
                                                (p['member_id'] as String?) ??
                                                    widget.memberId,
                                                style: const TextStyle(
                                                  color: Colors.white70,
                                                  fontSize: AppText.small,
                                                  fontWeight: FontWeight.w700,
                                                  letterSpacing: .4,
                                                ),
                                              ),
                                              if (place != null)
                                                Padding(
                                                  padding:
                                                      const EdgeInsets.only(
                                                        top: 2,
                                                      ),
                                                  child: Row(
                                                    children: [
                                                      const Icon(
                                                        Icons.place_outlined,
                                                        size: 14,
                                                        color: Colors.white70,
                                                      ),
                                                      const SizedBox(width: 3),
                                                      Flexible(
                                                        child: Text(
                                                          place,
                                                          maxLines: 2,
                                                          overflow: TextOverflow
                                                              .ellipsis,
                                                          style:
                                                              const TextStyle(
                                                                color: Colors
                                                                    .white,
                                                                fontSize:
                                                                    AppText
                                                                        .small,
                                                                fontWeight:
                                                                    FontWeight
                                                                        .w600,
                                                              ),
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 14),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 8,
                                      ),
                                      decoration: BoxDecoration(
                                        color: Colors.white.withValues(
                                          alpha: 0.14,
                                        ),
                                        borderRadius: BorderRadius.circular(16),
                                      ),
                                      child: Row(
                                        children: [
                                          stat(
                                            social['posts'] ?? posts.length,
                                            t('Posts'),
                                          ),
                                          _StatDivider(),
                                          stat(
                                            followers,
                                            t('Followers'),
                                            'followers',
                                          ),
                                          _StatDivider(),
                                          stat(
                                            social['following'] ?? 0,
                                            t('Following'),
                                            'following',
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 10),
                        if ((p['promo_tag'] as String?)?.isNotEmpty == true)
                          PromoTagChip(p['promo_tag'] as String),
                        // Sangathan dayitva: shown to everyone who opens the profile.
                        if ((p['dayitva'] as List?)?.isNotEmpty == true)
                          DayitvaChips(p['dayitva'] as List),
                        if (activeLabel(p) != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Row(
                              children: [
                                Container(
                                  width: 8,
                                  height: 8,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: p['active_now'] == true
                                        ? AppColors.ok
                                        : AppColors.muted.withValues(
                                            alpha: 0.5,
                                          ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  activeLabel(p)!,
                                  style: TextStyle(
                                    color: p['active_now'] == true
                                        ? AppColors.ok
                                        : AppColors.muted,
                                    fontWeight: p['active_now'] == true
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                    fontSize: AppText.small,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        if (p['works_with_you'] == true)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: StatusPill(
                              t('Works with you at an event'),
                              color: AppColors.info,
                              background: AppColors.infoSoft,
                            ),
                          ),
                        if (resp.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final r in resp)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.saffronSoft,
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                  child: Text(
                                    '${r['title']}${r['org_unit'] != null ? ', ${r['org_unit']['name']}' : ''}',
                                    style: TextStyle(
                                      color: AppColors.saffronInk,
                                      fontWeight: FontWeight.w700,
                                      fontSize: AppText.label,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ],
                        if ((p['bio'] as String?)?.isNotEmpty == true) ...[
                          const SizedBox(height: 8),
                          Text(p['bio'] as String),
                        ],
                        SocialButtons(socials: p['socials'] as Map?),
                        if (p['institution'] != null ||
                            (p['vibhags'] as List? ?? []).isNotEmpty ||
                            mobile != null ||
                            p['email'] != null) ...[
                          const SizedBox(height: 8),
                          if (p['institution'] != null)
                            _Line(
                              Icons.school_outlined,
                              [
                                p['institution'],
                                p['course'],
                              ].whereType<String>().join(' · '),
                            ),
                          if ((p['vibhags'] as List? ?? []).isNotEmpty)
                            _Line(
                              Icons.grid_view_rounded,
                              (p['vibhags'] as List).join(', '),
                            ),
                          if (mobile != null)
                            _Line(Icons.phone_outlined, mobile),
                          if (p['email'] != null)
                            _Line(Icons.mail_outline, p['email'] as String),
                        ],
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            if (!self)
                              Expanded(
                                child: FilledButton(
                                  style: FilledButton.styleFrom(
                                    backgroundColor: following
                                        ? AppColors.surface
                                        : AppColors.inkFill,
                                    foregroundColor: following
                                        ? AppColors.ink
                                        : Colors.white,
                                    minimumSize: const Size.fromHeight(42),
                                  ),
                                  onPressed: _busy
                                      ? null
                                      : blocked
                                      ? () async {
                                          if (await unblockMember(
                                                context,
                                                widget.session,
                                                widget.memberId,
                                                name,
                                              ) &&
                                              mounted) {
                                            setState(() => _blocked = false);
                                            reload();
                                          }
                                        }
                                      : _follow,
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (following && !blocked) ...[
                                          const Icon(
                                            Icons.check_rounded,
                                            size: 18,
                                          ),
                                          const SizedBox(width: 4),
                                        ],
                                        Text(
                                          blocked
                                              ? t('Unblock')
                                              : following
                                              ? t('Following')
                                              : t('Follow'),
                                          maxLines: 1,
                                          softWrap: false,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            if (!self &&
                                !blocked &&
                                ChatBadge.enabled.value) ...[
                              const SizedBox(width: 8),
                              Expanded(
                                child: OutlinedButton(
                                  style: OutlinedButton.styleFrom(
                                    minimumSize: const Size.fromHeight(42),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                    ),
                                  ),
                                  onPressed: () => openChatWith(
                                    context,
                                    widget.session,
                                    widget.memberId,
                                  ),
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      t('Message'),
                                      maxLines: 1,
                                      softWrap: false,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                            if (self) ...[
                              Expanded(
                                child: OutlinedButton(
                                  style: OutlinedButton.styleFrom(
                                    minimumSize: const Size.fromHeight(42),
                                  ),
                                  onPressed: () async {
                                    await Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder: (_) => EditProfileScreen(
                                          session: widget.session,
                                        ),
                                      ),
                                    );
                                    reload();
                                  },
                                  child: Text(t('Edit profile')),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: OutlinedButton(
                                  style: OutlinedButton.styleFrom(
                                    minimumSize: const Size.fromHeight(42),
                                  ),
                                  onPressed: () =>
                                      _share(name, p['username'] as String?),
                                  child: Text(t('Share profile')),
                                ),
                              ),
                            ],
                            if (!self && mobile != null) ...[
                              const SizedBox(width: 8),
                              Expanded(
                                child: OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    minimumSize: const Size.fromHeight(42),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                    ),
                                  ),
                                  onPressed: () =>
                                      launchUrl(Uri.parse('tel:$mobile')),
                                  icon: const Icon(Icons.call, size: 18),
                                  label: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(t('Call'), maxLines: 1),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    minimumSize: const Size.fromHeight(42),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                    ),
                                  ),
                                  icon: const Icon(
                                    Icons.chat_rounded,
                                    size: 18,
                                    color: Color(0xFF25D366),
                                  ),
                                  onPressed: () => launchUrl(
                                    Uri.parse(
                                      'https://wa.me/${mobile.replaceAll(RegExp(r'\D'), '').replaceFirst(RegExp(r'^(?=\d{10}$)'), '91')}',
                                    ),
                                    mode: LaunchMode.externalApplication,
                                  ),
                                  label: const FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text('WhatsApp', maxLines: 1),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 14),
                      ],
                    ),
                  ),
                ),
                // Grid / list switch, like Instagram's tabs.
                SliverToBoxAdapter(
                  child: Container(
                    decoration: BoxDecoration(
                      border: Border(top: BorderSide(color: AppColors.line)),
                    ),
                    child: Row(
                      children: [
                        for (final g in [
                          'grid',
                          'list',
                          'tagged',
                          if (self) 'saved',
                        ])
                          Expanded(
                            child: InkWell(
                              onTap: () {
                                setState(() => _view = g);
                                if (g == 'saved') _loadSaved();
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 12,
                                ),
                                decoration: BoxDecoration(
                                  border: Border(
                                    top: BorderSide(
                                      width: 2,
                                      color: _view == g
                                          ? AppColors.ink
                                          : Colors.transparent,
                                    ),
                                  ),
                                ),
                                child: Icon(
                                  switch (g) {
                                    'grid' => Icons.grid_on_rounded,
                                    'list' => Icons.view_agenda_outlined,
                                    'saved' => Icons.bookmark_border_rounded,
                                    _ => Icons.assignment_ind_outlined,
                                  },
                                  semanticLabel: switch (g) {
                                    'grid' => t('Posts'),
                                    'list' => t('List'),
                                    'saved' => t('Saved'),
                                    _ => t('Tagged'),
                                  },
                                  color: _view == g
                                      ? AppColors.ink
                                      : AppColors.muted,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                if (_view == 'tagged' && requests.isNotEmpty)
                  SliverToBoxAdapter(
                    child: ListTile(
                      leading: CircleAvatar(
                        backgroundColor: AppColors.saffronSoft,
                        child: Icon(
                          Icons.person_add_alt_1_outlined,
                          color: AppColors.saffronDeep,
                        ),
                      ),
                      title: Text(
                        t('Tag requests'),
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        tr('{n} posts waiting for your approval', {
                          'n': '${requests.length}',
                        }),
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () async {
                        await Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => TagRequestsScreen(
                              session: widget.session,
                              posts: requests,
                            ),
                          ),
                        );
                        reload();
                      },
                    ),
                  ),
                if (_view == 'saved')
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                      child: Text(
                        t("Only you can see what you've saved."),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: AppColors.muted,
                          fontSize: AppText.label,
                        ),
                      ),
                    ),
                  ),
                if (_view == 'saved' && _saved == null)
                  const SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.all(40),
                      child: Center(child: CircularProgressIndicator()),
                    ),
                  )
                else if (posts.isEmpty)
                  SliverToBoxAdapter(
                    child: switch (_view) {
                      'saved' => EmptyState(
                        top: 28,
                        icon: Icons.bookmark_border_rounded,
                        title: t('Nothing saved yet'),
                        message: t(
                          'Tap the bookmark on any post to keep it here. Only you can see your saved posts.',
                        ),
                        actionLabel: t('Explore posts'),
                        actionIcon: Icons.explore_outlined,
                        onAction: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) =>
                                SearchScreen(session: widget.session),
                          ),
                        ),
                      ),
                      'tagged' => EmptyState(
                        top: 28,
                        icon: Icons.person_pin_outlined,
                        title: t('No tagged posts yet'),
                        message: self
                            ? t(
                                'When someone tags you in a post and you approve it, it shows here.',
                              )
                            : t('Posts this member is tagged in show here.'),
                      ),
                      _ => EmptyState(
                        top: 28,
                        icon: Icons.photo_camera_outlined,
                        title: t('No posts yet'),
                        message: self
                            ? t(
                                'Share what your unit did today – a photo and a few lines is enough.',
                              )
                            : t('When this member posts, it shows here.'),
                        actionLabel: self ? t('New post') : null,
                        actionIcon: Icons.add_rounded,
                        onAction: self ? () => _newPost(reload) : null,
                      ),
                    },
                  )
                else if (_view != 'list')
                  SliverPadding(
                    padding: const EdgeInsets.only(bottom: 30),
                    sliver: SliverGrid(
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 3,
                            mainAxisSpacing: 2,
                            crossAxisSpacing: 2,
                          ),
                      delegate: SliverChildBuilderDelegate(
                        (_, i) => _GridTile(
                          post: posts[i],
                          onTap: () => _openPost(posts[i]),
                        ),
                        childCount: posts.length,
                      ),
                    ),
                  )
                else
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 30),
                    sliver: SliverList.separated(
                      itemCount: posts.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 12),
                      itemBuilder: (_, i) => PostCard(
                        key: ValueKey(posts[i]['id']),
                        session: widget.session,
                        post: posts[i],
                        onRemoved: reload,
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// Followers or following of a member, like Instagram: tap a person to open them,
/// follow back from the list.
/// Followers and Following of a member: a saffron header with their name, a switch between the
/// two lists (with counts), search, and a card per person with Follow / Following.
class FollowListScreen extends StatefulWidget {
  const FollowListScreen({
    super.key,
    required this.session,
    required this.memberId,
    required this.list,
    this.name,
    this.followers,
    this.following,
  });
  final Session session;
  final String memberId;
  final String list; // followers | following
  final String? name;
  final int? followers;
  final int? following;

  @override
  State<FollowListScreen> createState() => _FollowListScreenState();
}

class _FollowListScreenState extends State<FollowListScreen> {
  late String _list = widget.list;
  final Map<String, List<Map<String, dynamic>>> _rows = {};
  final Map<String, String> _errors = {};
  final _q = TextEditingController();
  final Set<String> _busy = {};

  @override
  void initState() {
    super.initState();
    _load(_list);
    _q.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Future<void> _load(String list) async {
    try {
      final r = await widget.session.api.get(
        '/members/${widget.memberId}/$list',
      ) as List;
      if (mounted) {
        setState(() {
          _rows[list] = r.cast<Map<String, dynamic>>();
          _errors.remove(list);
        });
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _errors[list] = e.message);
    }
  }

  void _switch(String list) {
    if (list == _list) return;
    setState(() => _list = list);
    if (!_rows.containsKey(list)) _load(list);
  }

  Future<void> _toggle(Map<String, dynamic> r) async {
    final id = r['member_id'] as String;
    setState(() => _busy.add(id));
    try {
      final res = await widget.session.api.post(
        '/members/$id/follow',
      ) as Map<String, dynamic>;
      if (mounted) setState(() => r['is_following'] = res['following'] == true);
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      if (mounted) setState(() => _busy.remove(id));
    }
  }

  int? _count(String list) =>
      _rows[list]?.length ??
      (list == 'followers' ? widget.followers : widget.following);

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    final self = widget.session.me?.profile?.memberId == widget.memberId;
    final who = self
        ? t('You')
        : (widget.name?.isNotEmpty == true ? widget.name! : widget.memberId);
    final rows = _rows[_list];
    final error = _errors[_list];
    final q = _q.text.trim().toLowerCase();
    final shown = rows
        ?.where(
          (r) =>
              q.isEmpty ||
              '${r['name']} ${r['member_id'] ?? ''} ${r['place'] ?? ''}'
                  .toLowerCase()
                  .contains(q),
        )
        .toList();

    Widget tab(String list, String label) {
      final on = _list == list;
      final n = _count(list);
      return Expanded(
        child: GestureDetector(
          onTap: () => _switch(list),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: BoxDecoration(
              color: on ? AppColors.surface : Colors.transparent,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              children: [
                Text(
                  n == null ? '–' : '$n',
                  style: TextStyle(
                    fontFamily: 'Anek',
                    fontSize: AppText.section,
                    fontWeight: FontWeight.w800,
                    color: on ? AppColors.saffronDeep : Colors.white,
                  ),
                ),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: AppText.label,
                    fontWeight: FontWeight.w700,
                    color: on ? AppColors.saffronInk : Colors.white70,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final Widget body;
    if (error != null) {
      body = ListView(
        padding: const EdgeInsets.all(20),
        children: [ErrorBanner(error)],
      );
    } else if (shown == null) {
      body = const SkeletonList(rows: 9, kind: SkeletonKind.chatList);
    } else if (shown.isEmpty) {
      body = ListView(
        padding: const EdgeInsets.fromLTRB(32, 48, 32, 32),
        children: [
          Center(
            child: Container(
              width: 84,
              height: 84,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppColors.saffronSoft,
              ),
              child: Icon(
                q.isNotEmpty
                    ? Icons.search_off_rounded
                    : _list == 'followers'
                    ? Icons.group_outlined
                    : Icons.person_add_alt_1_outlined,
                size: 38,
                color: AppColors.saffron,
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            q.isNotEmpty
                ? t('No one matches your search')
                : _list == 'followers'
                ? t('No followers yet')
                : t('Not following anyone yet'),
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: AppText.title,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            q.isNotEmpty
                ? t('Try another name, member ID or place.')
                : _list == 'followers'
                ? t('When members follow, they appear here.')
                : t(
                    'Find karyakartas in the directory and follow them to see their posts.',
                  ),
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.muted, height: 1.35),
          ),
        ],
      );
    } else {
      body = RefreshIndicator(
        onRefresh: () => _load(_list),
        child: ListView.separated(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          itemCount: shown.length,
          separatorBuilder: (_, _) => const SizedBox(height: 10),
          itemBuilder: (_, i) => FadeSlideIn(
            index: i < 10 ? i : 10,
            child: _PersonCard(
              row: shown[i],
              busy: _busy.contains(shown[i]['member_id']),
              onOpen: () => openMember(
                context,
                widget.session,
                shown[i]['member_id'] as String,
              ),
              onToggle: () => _toggle(shown[i]),
            ),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: AppColors.ground,
      body: Column(
        children: [
          AnnotatedRegion<SystemUiOverlayStyle>(
            value: lightStatusBar,
            child: Container(
              padding: EdgeInsets.fromLTRB(12, top + 8, 16, 16),
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    Color(0xFFF59A4C),
                    AppColors.saffron,
                    Color(0xFFB8430A),
                  ],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.vertical(
                  bottom: Radius.circular(28),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      IconButton(
                        tooltip: t('Back'),
                        color: Colors.white,
                        icon: const Icon(Icons.arrow_back_rounded),
                        onPressed: () => Navigator.pop(context),
                      ),
                      Expanded(
                        child: Text(
                          who,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: 'Anek',
                            color: Colors.white,
                            fontSize: AppText.section,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Row(
                      children: [
                        tab('followers', t('Followers')),
                        const SizedBox(width: 4),
                        tab('following', t('Following')),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _q,
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      hintText: t('Search by name, member ID or place'),
                      prefixIcon: const Icon(Icons.search_rounded),
                      suffixIcon: _q.text.isEmpty
                          ? null
                          : IconButton(
                              tooltip: t('Clear'),
                              icon: const Icon(Icons.close_rounded),
                              onPressed: _q.clear,
                            ),
                      filled: true,
                      fillColor: AppColors.surface,
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(vertical: 12),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Expanded(child: body),
        ],
      ),
    );
  }
}

/// One person in Followers / Following: photo, name with tick, member ID, place and Follow.
class _PersonCard extends StatelessWidget {
  const _PersonCard({
    required this.row,
    required this.busy,
    required this.onOpen,
    required this.onToggle,
  });
  final Map<String, dynamic> row;
  final bool busy;
  final VoidCallback onOpen;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final r = row;
    final following = r['is_following'] == true;
    final place = r['place'] as String?;
    return Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onOpen,
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: AppColors.line),
          ),
          child: Row(
            children: [
              Initials(
                r['name'] as String,
                photoUrl: r['photo_url'] as String?,
                size: 50,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    NameWithBadge(
                      r['name'] as String,
                      verified: r['verified'] == true,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: AppText.body,
                      ),
                    ),
                    if (r['member_id'] != null)
                      Text(
                        r['member_id'] as String,
                        style: TextStyle(
                          color: AppColors.saffronInk,
                          fontSize: AppText.label,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.3,
                        ),
                      ),
                    if (place != null && place.isNotEmpty)
                      Row(
                        children: [
                          Icon(
                            Icons.place_outlined,
                            size: 13,
                            color: AppColors.muted,
                          ),
                          const SizedBox(width: 3),
                          Expanded(
                            child: Text(
                              place,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: AppColors.muted,
                                fontSize: AppText.label,
                              ),
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (r['is_me'] == true)
                StatusPill(
                  t('You'),
                  color: AppColors.saffronInk,
                  background: AppColors.saffronSoft,
                )
              else
                SizedBox(
                  height: 36,
                  child: following
                      ? OutlinedButton(
                          onPressed: busy ? null : onToggle,
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.ink,
                            side: BorderSide(color: AppColors.line),
                            shape: const StadiumBorder(),
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            // The theme makes buttons full width; in a row that breaks the layout.
                            minimumSize: const Size(0, 36),
                          ),
                          child: Text(t('Following ✓')),
                        )
                      : FilledButton(
                          onPressed: busy ? null : onToggle,
                          style: FilledButton.styleFrom(
                            backgroundColor: AppColors.saffron,
                            shape: const StadiumBorder(),
                            padding: const EdgeInsets.symmetric(horizontal: 18),
                            minimumSize: const Size(0, 36),
                          ),
                          child: Text(t('Follow')),
                        ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One small line of profile detail (college, Vibhags, phone, email).
class _Line extends StatelessWidget {
  const _Line(this.icon, this.text);
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 3),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 15, color: AppColors.muted),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            text,
            style: TextStyle(color: AppColors.inkSoft, fontSize: AppText.small),
          ),
        ),
      ],
    ),
  );
}

/// One square of the profile grid: first photo, video thumbnail, or the text itself.
class _GridTile extends StatelessWidget {
  const _GridTile({required this.post, required this.onTap});
  final Post post;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final plain =
        post['repost_of'] != null && ((post['body'] as String?) ?? '').isEmpty;
    final s = plain ? post['repost_of'] as Post : post;
    final photos = ((s['thumb_urls'] ?? s['photo_urls']) as List? ?? [])
        .cast<String>();
    final videos = (s['videos'] as List? ?? []).cast<Map<String, dynamic>>();
    final thumb = photos.isNotEmpty
        ? photos.first
        : videos
              .map((v) => v['thumb_url'] as String?)
              .whereType<String>()
              .firstOrNull;
    final body = (s['body'] as String?) ?? '';
    Widget badge(IconData i) => Icon(
      i,
      color: Colors.white,
      size: 18,
      shadows: const [Shadow(color: Colors.black54, blurRadius: 4)],
    );
    return GestureDetector(
      onTap: onTap,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (thumb != null)
            NetImage(
              thumb,
              fit: BoxFit.cover,
              decodeWidth: 400,
              error: Container(color: AppColors.line),
            )
          else
            Container(
              padding: const EdgeInsets.all(10),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: videos.isNotEmpty
                      ? const [Color(0xFF2A2D3A), Color(0xFF14161F)]
                      : const [Color(0xFFF08A3C), Color(0xFFC2185B)],
                ),
              ),
              child: videos.isNotEmpty
                  ? const Icon(
                      Icons.play_arrow_rounded,
                      color: Colors.white,
                      size: 40,
                    )
                  : Text(
                      body,
                      maxLines: 5,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                        fontSize: AppText.label,
                      ),
                    ),
            ),
          if (photos.length > 1)
            Positioned(
              top: 6,
              right: 6,
              child: badge(Icons.collections_rounded),
            ),
          if (videos.isNotEmpty && thumb != null)
            Positioned(top: 6, right: 6, child: badge(Icons.play_circle_fill)),
          if (plain)
            Positioned(top: 6, left: 6, child: badge(Icons.repeat_rounded)),
          if (post['hidden'] == true)
            Positioned.fill(
              child: Container(
                color: Colors.black45,
                alignment: Alignment.center,
                child: badge(Icons.visibility_off_outlined),
              ),
            ),
        ],
      ),
    );
  }
}

/// Instagram and Facebook under a member's bio: small chips with the handle, like a profile link.
/// Tapping opens the Instagram or Facebook app when installed.
class SocialButtons extends StatelessWidget {
  const SocialButtons({super.key, this.socials});
  final Map? socials;

  @override
  Widget build(BuildContext context) {
    final ig = socials?['instagram'] as Map?;
    final fb = socials?['facebook'] as Map?;
    if (ig == null && fb == null) return const SizedBox.shrink();
    Widget chip({
      required String label,
      required String url,
      required Widget icon,
      required Gradient gradient,
      required String tooltip,
    }) {
      return Tooltip(
        message: tooltip,
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: gradient,
            borderRadius: BorderRadius.circular(99),
          ),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(99),
              onTap: () => openLink(url),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 10, 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    icon,
                    const SizedBox(width: 4),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 150),
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          fontSize: AppText.label,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          if (ig != null)
            chip(
              label: '@${ig['handle'] ?? t('Instagram')}',
              url: ig['url'] as String,
              icon: const InstagramGlyph(size: 13),
              tooltip: t('Instagram'),
              gradient: const LinearGradient(
                colors: [
                  Color(0xFFF58529),
                  Color(0xFFDD2A7B),
                  Color(0xFF8134AF),
                ],
              ),
            ),
          if (fb != null)
            chip(
              label: (fb['handle'] as String?) ?? t('Facebook'),
              url: fb['url'] as String,
              icon: const Icon(Icons.facebook, color: Colors.white, size: 14),
              tooltip: t('Facebook'),
              gradient: const LinearGradient(
                colors: [Color(0xFF1877F2), Color(0xFF1877F2)],
              ),
            ),
        ],
      ),
    );
  }
}

/// The Instagram logo (rounded square, lens and flash dot), drawn so it matches the real one.
class InstagramGlyph extends StatelessWidget {
  const InstagramGlyph({super.key, this.size = 14, this.color = Colors.white});
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size.square(size), painter: _InstagramPainter(color));
}

class _InstagramPainter extends CustomPainter {
  _InstagramPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = s * 0.1;
    final inset = s * 0.08;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(inset, inset, s - inset * 2, s - inset * 2),
        Radius.circular(s * 0.26),
      ),
      stroke,
    );
    canvas.drawCircle(Offset(s / 2, s / 2), s * 0.2, stroke);
    canvas.drawCircle(
      Offset(s * 0.74, s * 0.26),
      s * 0.065,
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_InstagramPainter old) => old.color != color;
}

/// "with Ravi Kumar and 2 others" under a post: tap to see everyone tagged.
class TaggedPeopleLine extends StatelessWidget {
  const TaggedPeopleLine({
    super.key,
    required this.post,
    required this.session,
    required this.onChanged,
  });
  final Post post;
  final Session session;
  final VoidCallback onChanged;

  List<Map<String, dynamic>> get _people =>
      ((post['people'] as List?) ?? const []).cast<Map<String, dynamic>>();

  Future<void> _sheet(BuildContext context) =>
      showTaggedPeople(context, post, session, onChanged);

  @override
  Widget build(BuildContext context) {
    final people = _people;
    final first = people.first['name'] as String? ?? '';
    final text = people.length == 1
        ? tr('with {name}', {'name': first})
        : tr('with {name} and {n} others', {
            'name': first,
            'n': '${people.length - 1}',
          });
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () => _sheet(context),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: [
            Icon(Icons.person_outline, size: 17, color: AppColors.muted),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: AppColors.ink,
                  fontWeight: FontWeight.w600,
                  fontSize: AppText.small,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Everyone tagged in a post; tap one to open them. On my own tag: remove me.
Future<void> showTaggedPeople(
  BuildContext context,
  Post post,
  Session session,
  VoidCallback onChanged,
) async {
  final people = ((post['people'] as List?) ?? const [])
      .cast<Map<String, dynamic>>();
  final mine = post['my_tag'] == 'approved';
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(
              t('Tagged in this post'),
              style: const TextStyle(
                fontFamily: 'Anek',
                fontSize: AppText.title,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          for (final x in people)
            ListTile(
              leading: Initials(x['name'] as String? ?? '?', size: 38),
              title: Text(x['name'] as String? ?? ''),
              subtitle: x['username'] != null
                  ? Text('@${x['username']}')
                  : null,
              onTap: () {
                Navigator.pop(ctx);
                final id = (x['member_id'] ?? x['username']) as String?;
                if (id != null) openMember(context, session, id);
              },
            ),
          if (mine)
            ListTile(
              leading: Icon(Icons.person_remove_outlined, color: AppColors.bad),
              title: Text(
                t('Remove me from this post'),
                style: TextStyle(color: AppColors.bad),
              ),
              onTap: () async {
                Navigator.pop(ctx);
                try {
                  await session.api.delete('/posts/${post['id']}/tag');
                  final me = session.me?.profile?.memberId;
                  (post['people'] as List).removeWhere(
                    (x) => (x as Map)['member_id'] == me,
                  );
                  post['my_tag'] = null;
                  onChanged();
                } on ApiException catch (e) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(context)
                        .showSnackBar(SnackBar(content: Text(e.message)));
                  }
                }
              },
            ),
        ],
      ),
    ),
  );
}

/// The post author, then the people tagged in it, Instagram style:
/// "Ravi Kumar with Sita Devi and Arjun". Each name opens that person.
class PostAuthorLine extends StatefulWidget {
  const PostAuthorLine({
    super.key,
    required this.post,
    required this.session,
    required this.onAuthor,
    required this.onChanged,
  });
  final Post post;
  final Session session;
  final VoidCallback onAuthor;
  final VoidCallback onChanged;

  @override
  State<PostAuthorLine> createState() => _PostAuthorLineState();
}

class _PostAuthorLineState extends State<PostAuthorLine> {
  final _taps = <TapGestureRecognizer>[];

  TapGestureRecognizer _tap(VoidCallback onTap) {
    final r = TapGestureRecognizer()..onTap = onTap;
    _taps.add(r);
    return r;
  }

  void _clear() {
    for (final r in _taps) {
      r.dispose();
    }
    _taps.clear();
  }

  @override
  void dispose() {
    _clear();
    super.dispose();
  }

  void _person(Map<String, dynamic> x) {
    final me = widget.session.me?.profile?.memberId;
    if (x['member_id'] != null && x['member_id'] == me) {
      showTaggedPeople(context, widget.post, widget.session, widget.onChanged);
      return;
    }
    final id = (x['member_id'] ?? x['username']) as String?;
    if (id != null) openMember(context, widget.session, id);
  }

  @override
  Widget build(BuildContext context) {
    _clear();
    final m = widget.post;
    final people = ((m['people'] as List?) ?? const [])
        .cast<Map<String, dynamic>>();
    final bold = TextStyle(
      fontWeight: FontWeight.w700,
      fontSize: AppText.body,
      color: AppColors.ink,
    );
    final soft = TextStyle(
      fontWeight: FontWeight.w400,
      fontSize: AppText.body,
      color: AppColors.muted,
    );
    String nameOf(Map<String, dynamic> x) =>
        (x['name'] as String?)?.isNotEmpty == true
        ? x['name'] as String
        : (x['username'] != null ? '@${x['username']}' : '');
    TextSpan name(Map<String, dynamic> x) => TextSpan(
      text: nameOf(x),
      style: bold,
      recognizer: _tap(() => _person(x)),
    );
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: m['author']['name'] as String,
            style: bold,
            recognizer: _tap(widget.onAuthor),
          ),
          if (m['author']['verified'] == true)
            const WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: Padding(
                padding: EdgeInsets.only(left: 4),
                child: VerifiedBadge(size: 16),
              ),
            ),
          if (people.isNotEmpty) ...[
            TextSpan(text: ' ${t('with')} ', style: soft),
            name(people.first),
            if (people.length == 2) ...[
              TextSpan(text: ' ${t('and')} ', style: soft),
              name(people[1]),
            ],
            if (people.length > 2) ...[
              TextSpan(text: ' ${t('and')} ', style: soft),
              TextSpan(
                text: tr('{n} others', {'n': '${people.length - 1}'}),
                style: bold,
                recognizer: _tap(
                  () => showTaggedPeople(
                    context,
                    widget.post,
                    widget.session,
                    widget.onChanged,
                  ),
                ),
              ),
            ],
          ],
        ],
      ),
      maxLines: 3,
      overflow: TextOverflow.ellipsis,
    );
  }
}

/// On a post I was tagged in: approve it for my profile, or remove the tag.
class TagRequestBar extends StatefulWidget {
  const TagRequestBar({
    super.key,
    required this.post,
    required this.session,
    required this.onChanged,
  });
  final Post post;
  final Session session;
  final VoidCallback onChanged;

  @override
  State<TagRequestBar> createState() => _TagRequestBarState();
}

class _TagRequestBarState extends State<TagRequestBar> {
  bool _busy = false;

  Future<void> _act(bool approve) async {
    setState(() => _busy = true);
    try {
      final path = '/posts/${widget.post['id']}/tag';
      if (approve) {
        await widget.session.api.post(path);
        final p = widget.session.me?.profile;
        widget.post['my_tag'] = 'approved';
        widget.post['people'] = <dynamic>[
          ...((widget.post['people'] as List?) ?? const []),
          <String, dynamic>{
            'member_id': p?.memberId,
            'username': p?.username,
            'name': p?.fullName ?? t('You'),
          },
        ];
      } else {
        await widget.session.api.delete(path);
        widget.post['my_tag'] = null;
      }
      widget.onChanged();
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 6),
      decoration: BoxDecoration(
        color: AppColors.saffronSoft,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tr('{name} tagged you. Show this post on your profile?', {
              'name': widget.post['author']?['name'] as String? ?? '',
            }),
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          Wrap(
            alignment: WrapAlignment.end,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 4,
            runSpacing: 4,
            children: [
              TextButton(
                style: TextButton.styleFrom(minimumSize: const Size(0, 40)),
                onPressed: _busy ? null : () => _act(false),
                child: Text(t('Remove tag')),
              ),
              FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size(0, 40)),
                onPressed: _busy ? null : () => _act(true),
                child: Text(t('Approve')),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Posts I was tagged in that wait for my approval.
class TagRequestsScreen extends StatelessWidget {
  const TagRequestsScreen({
    super.key,
    required this.session,
    required this.posts,
  });
  final Session session;
  final List<Post> posts;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(t('Tag requests'))),
      body: ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 30),
        itemCount: posts.length,
        separatorBuilder: (_, _) => const SizedBox(height: 12),
        itemBuilder: (_, i) => PostCard(
          key: ValueKey(posts[i]['id']),
          session: session,
          post: posts[i],
        ),
      ),
    );
  }
}

/// Search members and add them to [people] (max 20). Returns when closed.
Future<void> pickPeopleToTag(
  BuildContext context,
  Session session,
  List<Map<String, dynamic>> people,
) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
      child: SizedBox(
        height: MediaQuery.of(ctx).size.height * 0.7,
        child: _PeoplePicker(session: session, people: people),
      ),
    ),
  );
}

class _PeoplePicker extends StatefulWidget {
  const _PeoplePicker({required this.session, required this.people});
  final Session session;
  final List<Map<String, dynamic>> people;

  @override
  State<_PeoplePicker> createState() => _PeoplePickerState();
}

class _PeoplePickerState extends State<_PeoplePicker> {
  final _q = TextEditingController();
  List<Map<String, dynamic>> _rows = [];
  bool _loading = false;
  String? _error;
  int _seq = 0;
  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
    _q.dispose();
    super.dispose();
  }

  void _search(String q) {
    _debounce?.cancel();
    if (q.trim().isEmpty) {
      setState(() => _rows = []);
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 300), () async {
      final seq = ++_seq;
      setState(() {
        _loading = true;
        _error = null;
      });
      try {
        final r = await widget.session.api.get(
          '/people/suggest?q=${Uri.encodeQueryComponent(q.trim())}',
        );
        if (mounted && seq == _seq) {
          setState(() => _rows = (r as List).cast<Map<String, dynamic>>());
        }
      } on ApiException catch (e) {
        if (mounted && seq == _seq) setState(() => _error = e.message);
      } finally {
        if (mounted && seq == _seq) setState(() => _loading = false);
      }
    });
  }

  bool _has(Map x) => widget.people.any((y) => y['username'] == x['username']);

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  t('Tag people'),
                  style: const TextStyle(
                    fontFamily: 'Anek',
                    fontSize: AppText.title,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(t('Done')),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: TextField(
            controller: _q,
            autofocus: true,
            autocorrect: false,
            onChanged: _search,
            decoration: InputDecoration(
              hintText: t('Search by name or username'),
              prefixIcon: const Icon(Icons.search_rounded),
            ),
          ),
        ),
        if (widget.people.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final x in widget.people)
                  InputChip(
                    label: Text('@${x['username']}'),
                    onDeleted: () => setState(() => widget.people.remove(x)),
                  ),
              ],
            ),
          ),
        if (_loading) const LinearProgressIndicator(minHeight: 2),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.all(16),
            child: ErrorBanner(_error!),
          ),
        Expanded(
          child: ListView(
            children: [
              for (final x in _rows)
                ListTile(
                  leading: Initials(
                    x['name'] as String? ?? '?',
                    photoUrl: x['photo_url'] as String?,
                    size: 40,
                  ),
                  title: NameWithBadge(
                    x['name'] as String? ?? '',
                    verified: x['verified'] == true,
                  ),
                  subtitle: Text(
                    [
                      '@${x['username']}',
                      x['place'],
                    ].whereType<String>().join(' · '),
                  ),
                  trailing: Icon(
                    _has(x)
                        ? Icons.check_circle_rounded
                        : Icons.add_circle_outline,
                    color: _has(x) ? AppColors.ok : AppColors.muted,
                  ),
                  onTap: () => setState(() {
                    if (_has(x)) {
                      widget.people.removeWhere(
                        (y) => y['username'] == x['username'],
                      );
                    } else if (widget.people.length < 20) {
                      widget.people.add(x);
                    }
                  }),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The author changes the text of their post (like Instagram and X). Photos and videos stay.
/// Returns the updated post, or null when cancelled.
Future<Map<String, dynamic>?> editPostText(
  BuildContext context,
  Session session,
  Map<String, dynamic> post,
) {
  return showModalBottomSheet<Map<String, dynamic>>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => _EditPostSheet(session: session, post: post),
  );
}

class _EditPostSheet extends StatefulWidget {
  const _EditPostSheet({required this.session, required this.post});
  final Session session;
  final Map<String, dynamic> post;

  @override
  State<_EditPostSheet> createState() => _EditPostSheetState();
}

class _EditPostSheetState extends State<_EditPostSheet> {
  late final _text = TextEditingController(
    text: (widget.post['body'] ?? '') as String,
  );
  bool _busy = false;
  String? _error;

  bool get _needsText =>
      ((widget.post['photo_urls'] as List?)?.isEmpty ?? true) &&
      ((widget.post['videos'] as List?)?.isEmpty ?? true) &&
      widget.post['repost_of'] == null;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final r = await widget.session.api.patch('/posts/${widget.post['id']}', {
        'body': _text.text,
      });
      if (mounted) Navigator.pop(context, (r as Map).cast<String, dynamic>());
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        0,
        16,
        16 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SafeArea(
        child: ValueListenableBuilder<TextEditingValue>(
          valueListenable: _text,
          builder: (context, v, _) {
            final unchanged = v.text == ((widget.post['body'] ?? '') as String);
            final empty = v.text.trim().isEmpty && _needsText;
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  t('Edit text'),
                  style: TextStyle(
                    fontSize: AppText.title,
                    fontWeight: FontWeight.w800,
                    color: AppColors.ink,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  t('Photos and videos stay as they are'),
                  style: TextStyle(
                    color: AppColors.muted,
                    fontSize: AppText.small,
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _text,
                  autofocus: true,
                  minLines: 3,
                  maxLines: 8,
                  maxLength: 5000,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    border: OutlineInputBorder(),
                  ),
                ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      _error!,
                      style: TextStyle(color: AppColors.bad),
                    ),
                  ),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _busy ? null : () => Navigator.pop(context),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 50),
                        ),
                        child: Text(t('Cancel')),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton(
                        onPressed: _busy || unchanged || empty ? null : _save,
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 50),
                        ),
                        child: Text(_busy ? t('Saving…') : t('Save')),
                      ),
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// "Prant Mantri · Telangana" chips under the name on a profile.
class DayitvaChips extends StatelessWidget {
  const DayitvaChips(this.items, {super.key});
  final List items;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 6, bottom: 2),
    child: Wrap(
      alignment: WrapAlignment.start,
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final d in items.cast<Map>())
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 4),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(999),
              gradient: const LinearGradient(
                colors: [Color(0xFFFF8A3D), Color(0xFFE8590C)],
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.account_tree_rounded,
                  size: 13,
                  color: Colors.white,
                ),
                const SizedBox(width: 5),
                Flexible(
                  child: Text(
                    [
                      (appLang.value == 'hi' ? d['title_hi'] : null) ??
                          d['title'],
                      if (d['area'] != null) d['area'],
                    ].join(' · '),
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: AppText.label,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    ),
  );
}

/// Thin line between the numbers on the profile card.
class _StatDivider extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Container(
    width: 1,
    height: 30,
    color: Colors.white.withValues(alpha: 0.25),
  );
}
