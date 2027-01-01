import 'dart:async';

import 'package:flutter/material.dart';

import '../analytics.dart';
import '../api/api_client.dart';
import '../l10n.dart';
import '../state/session.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'conference/conference.dart' show showPersonSheet;
import '../ads.dart';
import 'feed_screen.dart' show MemberProfileScreen, PostCard;
import 'guide/guide_sections.dart';
import 'guide/guide_widgets.dart';
import '../widgets/empty_state.dart';

typedef Json = Map<String, dynamic>;

/// One search for the app: guide places (after the delegate form), volunteers, members,
/// events and community posts – the same results as the website.
class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key, required this.session});
  final Session session;

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> with TrackScreen {
  @override
  String get screenName => 'Search';

  final _q = TextEditingController();
  Timer? _debounce;
  Json? _data;
  bool _busy = false;
  String? _error;
  int _seq = 0;

  /// Recent community posts, shown small (like X's Explore) before you type.
  List<Json>? _explore;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _loadExplore();
  }

  int? _exploreNext;
  bool _exploreBusy = false;
  final _scroll = ScrollController();

  /// First page, then the next 20 each time you near the bottom (like the feed).
  Future<void> _loadExplore({bool more = false}) async {
    if (_exploreBusy || (more && _exploreNext == null)) return;
    _exploreBusy = true;
    try {
      final res = await widget.session.api.getWithMeta(
        more ? '/feed?before=$_exploreNext' : '/feed',
      );
      if (!mounted) return;
      final rows = ((res['data'] as List?) ?? []).cast<Json>().where(
        (p) => p['hidden'] != true && p['repost_of'] == null,
      );
      setState(() {
        final seen = {for (final p in _explore ?? const <Json>[]) p['id']};
        _explore = [
          if (more) ...?_explore,
          for (final p in rows)
            if (!seen.contains(p['id']) || !more) p,
        ];
        _exploreNext = (res['meta'] as Map?)?['next_before'] as int?;
      });
      // Too few tiles to scroll yet: fetch the next page straight away.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            _scroll.hasClients &&
            _scroll.position.maxScrollExtent < 300) {
          _loadExplore(more: true);
        }
      });
    } on ApiException {
      if (mounted && !more) setState(() => _explore = const []);
    } finally {
      _exploreBusy = false;
    }
  }

  void _onScroll() {
    if (_data == null &&
        _scroll.position.pixels > _scroll.position.maxScrollExtent - 600) {
      _loadExplore(more: true);
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _scroll.dispose();
    _q.dispose();
    super.dispose();
  }

  void _changed(String v) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () => _run(v));
  }

  Future<void> _run(String v) async {
    final q = v.trim();
    if (q.length < 2) {
      setState(() {
        _data = null;
        _error = null;
      });
      return;
    }
    final mine = ++_seq;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final d = await widget.session.api.get(
        '/search?q=${Uri.encodeQueryComponent(q)}',
      ) as Json;
      if (!mounted || mine != _seq) return;
      setState(() => _data = d);
      Analytics.event('search');
    } on ApiException catch (e) {
      if (mounted && mine == _seq) setState(() => _error = e.message);
    } finally {
      if (mounted && mine == _seq) setState(() => _busy = false);
    }
  }

  List<Json> _list(String k) => ((_data?[k] as List?) ?? []).cast<Json>();

  @override
  Widget build(BuildContext context) {
    final guide = _list('guide'),
        people = _list('people'),
        members = _list('members');
    final events = _list('events'), posts = _list('posts');
    final total =
        guide.length +
        people.length +
        members.length +
        events.length +
        posts.length;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Padding(
          padding: const EdgeInsets.only(right: 12),
          child: TextField(
            controller: _q,
            textInputAction: TextInputAction.search,
            onChanged: _changed,
            onSubmitted: _run,
            decoration: InputDecoration(
              hintText: t('Search ABVP Connect'),
              prefixIcon: const Icon(Icons.search_rounded, size: 22),
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(vertical: 10),
              filled: true,
              fillColor: AppColors.saffronSoft,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(24),
                borderSide: BorderSide.none,
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(24),
                borderSide: BorderSide.none,
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(24),
                borderSide: const BorderSide(color: AppColors.saffron),
              ),
            ),
          ),
        ),
        actions: [
          if (_q.text.isNotEmpty)
            IconButton(
              tooltip: t('Clear'),
              icon: const Icon(Icons.close_rounded),
              onPressed: () {
                _q.clear();
                _run('');
              },
            ),
        ],
        bottom: _busy
            ? const PreferredSize(
                preferredSize: Size.fromHeight(2),
                child: LinearProgressIndicator(minHeight: 2),
              )
            : null,
      ),
      body: ListView(
        controller: _scroll,
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 40),
        children: [
          if (_error != null) ErrorBanner(_error!),
          if (_data == null && _error == null)
            _Explore(session: widget.session, posts: _explore),
          if (_data != null && total == 0)
            EmptyState(
              top: 24,
              icon: Icons.search_off_rounded,
              title: t('No results for “{q}”', {'q': _q.text.trim()}),
              message: t(
                'Nothing found. Try another word – a name, place or department.',
              ),
              actionLabel: t('Clear search'),
              actionIcon: Icons.close_rounded,
              onAction: () {
                _q.clear();
                setState(() => _data = null);
              },
            ),
          if (guide.isNotEmpty) ...[
            _Head(t('Conference guide')),
            for (final g in guide)
              _Row(
                icon: kindOf(g['kind'] as String).icon,
                gradient: kindOf(g['kind'] as String).gradient,
                title: g['title'] as String,
                sub: [
                  t(g['kind_label'] as String),
                  g['region'],
                  g['subtitle'],
                ].whereType<String>().where((x) => x.isNotEmpty).join(' · '),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => GuideSectionScreen(
                      session: widget.session,
                      event: {'id': g['event_id']},
                      kind: g['kind'] as String,
                      title: t(g['kind_label'] as String),
                      hindi: '',
                    ),
                  ),
                ),
              ),
          ],
          if (people.isNotEmpty) ...[
            _Head(t('Volunteers')),
            for (final p in people)
              _Row(
                icon: Icons.volunteer_activism_rounded,
                title: p['name'] as String,
                verified: p['verified'] == true,
                sub: [
                  p['role'],
                  p['team'],
                  p['ghat'],
                ].whereType<String>().where((x) => x.isNotEmpty).join(' · '),
                onTap: () => showPersonSheet(
                  context,
                  {
                    ...p,
                    'role_label': p['role'],
                    'has_mobile': p['mobile'] != null,
                  },
                  team: p['team'] as String?,
                  session: widget.session,
                ),
              ),
          ],
          if (members.isNotEmpty) ...[
            _Head(t('Members')),
            for (final m in members)
              _Row(
                icon: Icons.person_rounded,
                title: m['name'] as String,
                verified: m['verified'] == true,
                sub: [
                  m['member_id'],
                  m['place'],
                ].whereType<String>().join(' · '),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => MemberProfileScreen(
                      session: widget.session,
                      memberId: m['member_id'] as String,
                    ),
                  ),
                ),
              ),
          ],
          if (events.isNotEmpty) ...[
            _Head(t('Events')),
            for (final e in events)
              _Row(
                icon: Icons.event_rounded,
                title: e['title'] as String,
                sub: e['venue'] as String? ?? '',
              ),
          ],
          if (posts.isNotEmpty) ...[
            _Head(t('Community posts')),
            for (final p in posts)
              _Row(
                icon: Icons.forum_rounded,
                title: p['author'] as String? ?? '',
                verified: p['verified'] == true,
                sub: p['body'] as String? ?? '',
                lines: 3,
              ),
          ],
        ],
      ),
    );
  }
}

class _Head extends StatelessWidget {
  const _Head(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 18, 4, 8),
    child: Text(
      text,
      style: const TextStyle(
        fontSize: AppText.title,
        fontWeight: FontWeight.w800,
      ),
    ),
  );
}

class _Row extends StatelessWidget {
  const _Row({
    required this.icon,
    required this.title,
    required this.sub,
    this.gradient,
    this.verified = false,
    this.onTap,
    this.lines = 1,
  });
  final IconData icon;
  final String title;
  final String sub;
  final Gradient? gradient;
  final bool verified;
  final VoidCallback? onTap;
  final int lines;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  gradient:
                      gradient ??
                      const LinearGradient(
                        colors: [AppColors.saffron, AppColors.saffronDeep],
                      ),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(icon, color: Colors.white, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                        if (verified) ...[
                          const SizedBox(width: 4),
                          const Icon(
                            Icons.verified_rounded,
                            color: Color(0xFF1D9BF0),
                            size: 16,
                          ),
                        ],
                      ],
                    ),
                    if (sub.isNotEmpty)
                      Text(
                        sub,
                        maxLines: lines,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: AppColors.muted,
                          fontSize: AppText.small,
                        ),
                      ),
                  ],
                ),
              ),
              if (onTap != null)
                Icon(Icons.chevron_right_rounded, color: AppColors.muted),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Before typing: recent posts as small tiles, three to a row. Tap one to open it.
class _Explore extends StatelessWidget {
  const _Explore({required this.session, required this.posts});
  final Session session;
  final List<Json>? posts;

  @override
  Widget build(BuildContext context) {
    final list = posts;
    if (list == null) {
      return const Padding(
        padding: EdgeInsets.only(top: 60),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (list.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(top: 60),
        child: Text(
          t('Find guide places, volunteers, members, events and posts.'),
          textAlign: TextAlign.center,
          style: TextStyle(color: AppColors.muted),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Head(t('Explore')),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          padding: EdgeInsets.zero,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3,
            mainAxisSpacing: 4,
            crossAxisSpacing: 4,
          ),
          itemCount: list.length,
          itemBuilder: (context, i) {
            final p = list[i];
            final photos = ((p['thumb_urls'] ?? p['photo_urls']) as List? ?? [])
                .cast<String>();
            final vids = ((p['videos'] as List?) ?? []).cast<Json>();
            final video = vids.isNotEmpty;
            // A cover: the photo, else the video's cover picture (YouTube or made on upload).
            final cover = photos.isNotEmpty
                ? photos.first
                : vids
                      .map((v) => v['thumb_url'] as String?)
                      .whereType<String>()
                      .firstOrNull;
            final body = (p['body'] as String?)?.trim() ?? '';
            return GestureDetector(
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => ExplorePostsScreen(
                    session: session,
                    posts: list,
                    start: i,
                  ),
                ),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (cover != null)
                      Image.network(
                        cover,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) =>
                            Container(color: AppColors.saffronSoft),
                      )
                    else if (video)
                      // An uploaded clip: a dark tile with a play button (no player here,
                      // so phones keep their video decoders for Reels).
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: const BoxDecoration(
                          gradient: LinearGradient(
                            colors: [Color(0xFF2A2D3A), Color(0xFF14161F)],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                        ),
                        child: Stack(
                          children: [
                            Text(
                              body,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: AppText.xs,
                                height: 1.3,
                                color: Colors.white70,
                              ),
                            ),
                            const Align(
                              alignment: Alignment(0, 0.6),
                              child: Icon(
                                Icons.play_circle_fill_rounded,
                                size: 40,
                                color: Colors.white,
                              ),
                            ),
                          ],
                        ),
                      )
                    else
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              AppColors.soft(0xFFFFE3CC),
                              AppColors.soft(0xFFFFF5EC),
                            ],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                        ),
                        child: Text(
                          body,
                          maxLines: 6,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: AppText.xs,
                            height: 1.3,
                            color: AppColors.ink,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    if (photos.length > 1 || (video && cover != null))
                      Positioned(
                        top: 5,
                        right: 5,
                        child: Icon(
                          video
                              ? Icons.play_circle_fill_rounded
                              : Icons.collections_rounded,
                          size: 18,
                          color: Colors.white,
                          shadows: const [
                            Shadow(color: Colors.black54, blurRadius: 4),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}

/// Tap a tile in Explore: that post first, then related ones (same hashtags or the same
/// person), then the rest – all full posts you can scroll through, like Instagram.
class ExplorePostsScreen extends StatelessWidget {
  const ExplorePostsScreen({
    super.key,
    required this.session,
    required this.posts,
    required this.start,
  });
  final Session session;
  final List<Json> posts;
  final int start;

  static Set<String> _tags(Json p) =>
      RegExp(r'#([\p{L}\p{N}_]+)', unicode: true)
          .allMatches((p['body'] as String?) ?? '')
          .map((m) => m.group(1)!.toLowerCase())
          .toSet();

  static String? _who(Json p) => (p['author'] as Map?)?['member_id'] as String?;

  /// The tapped post, then the others ordered by how related they are (keeping feed order).
  static List<Json> ordered(List<Json> posts, int start) {
    if (start < 0 || start >= posts.length) return posts;
    final first = posts[start];
    final tags = _tags(first);
    final who = _who(first);
    int score(Json p) {
      var n = _tags(p).intersection(tags).length * 2;
      if (who != null && _who(p) == who) n += 1;
      return n;
    }

    final rest =
        [
          for (var i = 0; i < posts.length; i++)
            if (i != start) (i, posts[i]),
        ]..sort((a, b) {
          final d = score(b.$2) - score(a.$2);
          return d != 0 ? d : a.$1 - b.$1;
        });
    return [first, for (final r in rest) r.$2];
  }

  @override
  Widget build(BuildContext context) {
    final list = ordered(posts, start);
    return Scaffold(
      appBar: AppBar(title: Text(t('Explore'))),
      body: FutureBuilder<AdConfig>(
        future: Ads.load(session),
        builder: (context, snap) {
          final ads = snap.data ?? AdConfig.off;
          final every = ads.feedEvery < 1 ? 5 : ads.feedEvery;
          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 40),
            itemCount: list.length,
            separatorBuilder: (_, _) => const SizedBox(height: 12),
            itemBuilder: (context, i) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PostCard(
                  key: ValueKey(list[i]['id']),
                  session: session,
                  post: list[i],
                ),
                // An ad after every N posts, as in the Community feed (admin → Ads).
                if (ads.enabled && (i + 1) % every == 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: FeedAdSlot(
                      key: ValueKey('ad-slot-$i'),
                      session: session,
                      config: ads,
                      slot: (i + 1) ~/ every - 1,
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
